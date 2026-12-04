import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:drift/drift.dart';
import 'package:crypto/crypto.dart';

import 'dart:convert';

typedef CaptureHints = ({
  String? merchant,
  String? account,
  String? target,
  String? clock,
  String? note,
});

const captureSourceType = 'android-capture';

final class CaptureInbox {
  const CaptureInbox(this.db);
  final LedgerDatabase db;

  Future<void> stageReceipts(
    List<ReceiptMatch> matches, {
    String? imageKey,
    Uint8List? image,
  }) => db.transaction(() async {
    await stage(matches.map((item) => item.candidate), consent: false);
    final keep =
        image != null &&
        image.isNotEmpty &&
        image.length <= 4194304 &&
        imageKey != null &&
        captureFingerprint.hasMatch(imageKey);
    if (keep) {
      await db.customStatement(
        'INSERT OR IGNORE INTO receipt_images VALUES (?, ?, ?)',
        [imageKey, image, DateTime.now().millisecondsSinceEpoch],
      );
    }
    for (final receipt in matches) {
      await db.customStatement(
        '''
        UPDATE capture_candidates SET kind = ?, minor = ?, occurred_at = ?, merchant = ?, account_hint = ?, payment_channel = ?,
          external_order = ?, payment_status = ?, uncertain = ?, image_key = COALESCE(?, image_key),
          clock_hint = ?, target_hint = ?, note_hint = ?
        WHERE fingerprint = ? AND state = 'pending' AND source = 'ocr'
        ''',
        [
          receipt.candidate.kind?.name,
          receipt.candidate.minor,
          receipt.candidate.occurredAt?.millisecondsSinceEpoch,
          receipt.merchant,
          receipt.account,
          receipt.channel,
          receipt.order,
          receipt.status,
          receipt.uncertain ? 1 : 0,
          keep ? imageKey : null,
          receipt.clock,
          receipt.targetAccount,
          receipt.note,
          receipt.candidate.fingerprint,
        ],
      );
    }
    if (keep) {
      await _cleanImages();
      await db.customStatement("""
            DELETE FROM receipt_images WHERE fingerprint IN (
              SELECT fingerprint FROM (
                SELECT fingerprint, SUM(length(data)) OVER (
                  ORDER BY added_at DESC, fingerprint
                ) AS running_size FROM receipt_images
              ) WHERE running_size > 25165824
            )
          """);
    }
  });

  Future<void> _cleanImages() => db.customStatement(
    'DELETE FROM receipt_images WHERE NOT EXISTS '
    '(SELECT 1 FROM capture_candidates WHERE image_key = receipt_images.fingerprint)',
  );

  Future<Uint8List?> receiptImage(String key) async => (await db.one(
    """
        SELECT i.data FROM receipt_images i JOIN capture_candidates c ON i.fingerprint = c.image_key
        WHERE c.fingerprint = ? AND c.state = 'pending'
      """,
    [key],
  ))?.read<Uint8List>('data');

  Future<CaptureHints?> hints(String key) async {
    final row = await db.one(
      "SELECT merchant, account_hint, target_hint, clock_hint, note_hint FROM capture_candidates WHERE fingerprint = ? AND state = 'pending'",
      [key],
    );
    return row == null
        ? null
        : (
            merchant: row.readNullable<String>('merchant'),
            account: row.readNullable<String>('account_hint'),
            target: row.readNullable<String>('target_hint'),
            clock: row.readNullable<String>('clock_hint'),
            note: row.readNullable<String>('note_hint'),
          );
  }

  static String _merchantKey(String merchant) => sha256
      .convert(
        utf8.encode(merchant.toLowerCase().replaceAll(RegExp(r'\s+'), '')),
      )
      .toString();

  Future<({String? categoryId, String? accountId})?> correction(
    String book,
    String? merchant,
    TransactionKind? kind,
    String? accountHint,
  ) async {
    if (merchant == null || kind == null) return null;
    final row = await db.one(
      'SELECT category_id, account_id, account_hint_key FROM receipt_corrections WHERE book_id = ? AND merchant_key = ? AND kind = ?',
      [book, _merchantKey(merchant), kind.name],
    );
    return row == null
        ? null
        : (
            categoryId: row.readNullable<String>('category_id'),
            accountId:
                row.readNullable<String>('account_hint_key') ==
                    (accountHint == null ? null : _merchantKey(accountHint))
                ? row.readNullable<String>('account_id')
                : null,
          );
  }

  Future<void> remember(
    String book,
    String merchant,
    CashFlow draft,
    String? accountHint,
  ) => db.customStatement(
    '''
    INSERT INTO receipt_corrections (book_id, merchant_key, kind, category_id, account_id, account_hint_key)
    VALUES (?, ?, ?, ?, ?, ?)
    ON CONFLICT (book_id, merchant_key, kind) DO UPDATE SET
      category_id = excluded.category_id, account_id = excluded.account_id,
      account_hint_key = excluded.account_hint_key
    ''',
    [
      book,
      _merchantKey(merchant),
      draft.kind.name,
      draft.allocations.singleOrNull?.categoryId,
      draft.account.accountId,
      accountHint == null ? null : _merchantKey(accountHint),
    ],
  );

  Future<void> stage(
    Iterable<CaptureCandidate> items, {
    required bool consent,
  }) => db.transaction(() async {
    for (final item in items) {
      if (!consent && item.source != CaptureSource.ocr) continue;
      if (!captureFingerprint.hasMatch(item.fingerprint)) {
        throw const FormatException('Invalid capture identifier');
      }
      await db.customStatement(
        '''
            INSERT INTO capture_candidates
              (fingerprint, source, kind, minor, occurred_at, captured_at)
            SELECT ?, ?, ?, ?, ?, ?
            WHERE NOT EXISTS (
              SELECT 1 FROM transaction_sources WHERE source_type = ? AND source_key = ?
            )
            ON CONFLICT(fingerprint) DO NOTHING
          ''',
        [
          item.fingerprint,
          item.source.name,
          item.kind?.name,
          item.minor,
          item.occurredAt?.millisecondsSinceEpoch,
          item.capturedAt.millisecondsSinceEpoch,
          captureSourceType,
          item.fingerprint,
        ],
      );
    }
  });

  Future<int> pendingCount() async {
    final row = await db.one(
      "SELECT COUNT(*) AS pending FROM capture_candidates WHERE state = 'pending'",
      const [],
    );
    return row!.read<int>('pending');
  }

  Future<CaptureCandidate?> pending(String key) async {
    final row = await db.one(
      "SELECT * FROM capture_candidates WHERE fingerprint = ? AND state = 'pending'",
      [key],
    );
    return row == null ? null : _read(row);
  }

  Future<
    List<
      ({
        CaptureCandidate candidate,
        bool similar,
        String? merchant,
        String? account,
        String? target,
        String? clock,
        bool uncertain,
        bool hasImage,
      })
    >
  >
  list({int limit = 80}) async => [
    for (final row in await db.rows(
      '''
      SELECT c.*,
        CASE WHEN c.minor IS NULL OR c.kind IS NULL THEN 0 ELSE
          EXISTS (
            SELECT 1 FROM capture_candidates p
            WHERE p.fingerprint <> c.fingerprint AND p.state = 'pending' AND
              p.minor = c.minor AND p.kind = c.kind AND (
                (p.external_order IS NOT NULL AND p.external_order = c.external_order AND
                 p.payment_channel IS NOT NULL AND p.payment_channel = c.payment_channel)
                OR p.occurred_at BETWEEN c.occurred_at - 120000 AND c.occurred_at + 120000
                OR ((p.occurred_at IS NULL OR c.occurred_at IS NULL)
                    AND p.merchant IS NOT NULL AND p.merchant = c.merchant
                    AND ((p.payment_channel IS NOT NULL AND p.payment_channel = c.payment_channel)
                      OR (p.account_hint IS NOT NULL AND p.account_hint = c.account_hint)))
              )
          ) OR EXISTS (
            SELECT 1 FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id
            WHERE t.deleted_at IS NULL AND t.kind = c.kind AND
              (t.occurred_at BETWEEN c.occurred_at - 300000 AND c.occurred_at + 300000 OR
                (c.occurred_at IS NULL AND c.merchant IS NOT NULL AND t.memo = c.merchant AND
                 t.occurred_at BETWEEN c.captured_at - 604800000 AND c.captured_at)) AND
              e.currency_code = 'CNY' AND e.bucket = 'account' AND ABS(e.minor) = c.minor
          ) END AS similar
      FROM capture_candidates c WHERE c.state = 'pending'
      ORDER BY c.captured_at DESC, c.fingerprint LIMIT ?
    ''',
      [limit],
    ))
      (
        candidate: _read(row),
        similar: row.read<int>('similar') == 1,
        merchant: row.readNullable<String>('merchant'),
        account: row.readNullable<String>('account_hint'),
        target: row.readNullable<String>('target_hint'),
        clock: row.readNullable<String>('clock_hint'),
        uncertain: row.read<int>('uncertain') == 1,
        hasImage: row.readNullable<String>('image_key') != null,
      ),
  ];

  Future<void> finish(String key, {required bool confirmed}) async {
    final row = await pending(key);
    if (row == null) throw const LedgerException(LedgerError.staleVersion);
    await db.customStatement(
      '''
      UPDATE capture_candidates
      SET state = ?, kind = NULL, minor = NULL, occurred_at = NULL,
        merchant = NULL, account_hint = NULL, payment_channel = NULL,
        external_order = NULL, payment_status = NULL, uncertain = 0, image_key = NULL,
        clock_hint = NULL, target_hint = NULL, note_hint = NULL
      WHERE fingerprint = ?
    ''',
      [confirmed ? 'confirmed' : 'dismissed', key],
    );
    await _cleanImages();
  }

  Future<void> dismiss(String key) => db.transaction(() async {
    await finish(key, confirmed: false);
    await db.customStatement("DELETE FROM entry_drafts WHERE scope = ?", [
      'capture:$key',
    ]);
  });

  static CaptureCandidate _read(QueryRow row) {
    final kind = row.readNullable<String>('kind');
    final time = row.readNullable<int>('occurred_at');
    return (
      fingerprint: row.read<String>('fingerprint'),
      source: CaptureSource.values.byName(row.read<String>('source')),
      kind: kind == null ? null : TransactionKind.values.byName(kind),
      minor: row.readNullable<int>('minor'),
      occurredAt: time == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(time),
      capturedAt: DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('captured_at'),
      ),
    );
  }
}
