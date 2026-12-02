import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:drift/drift.dart';

const captureSourceType = 'android-capture';

final class CaptureInbox {
  const CaptureInbox(this.db);
  final LedgerDatabase db;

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

  Future<List<({CaptureCandidate candidate, bool similar})>> list({
    int limit = 80,
  }) async => [
    for (final row in await db.rows(
      '''
      SELECT c.*,
        CASE WHEN c.minor IS NULL OR c.kind IS NULL THEN 0 ELSE
          EXISTS (
            SELECT 1 FROM capture_candidates p
            WHERE p.fingerprint <> c.fingerprint AND p.state = 'pending' AND
              p.minor = c.minor AND p.kind = c.kind AND
              p.occurred_at BETWEEN c.occurred_at - 120000 AND c.occurred_at + 120000
          ) OR EXISTS (
            SELECT 1 FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id
            WHERE t.deleted_at IS NULL AND t.kind = c.kind AND
              t.occurred_at BETWEEN c.occurred_at - 300000 AND c.occurred_at + 300000 AND
              e.currency_code = 'CNY' AND e.bucket = 'account' AND ABS(e.minor) = c.minor
          ) END AS similar
      FROM capture_candidates c WHERE c.state = 'pending'
      ORDER BY c.captured_at DESC, c.fingerprint LIMIT ?
    ''',
      [limit],
    ))
      (candidate: _read(row), similar: row.read<int>('similar') == 1),
  ];

  Future<void> finish(String key, {required bool confirmed}) async {
    final row = await pending(key);
    if (row == null) throw const LedgerException(LedgerError.staleVersion);
    await db.customStatement(
      '''
      UPDATE capture_candidates
      SET state = ?, kind = NULL, minor = NULL, occurred_at = NULL
      WHERE fingerprint = ?
    ''',
      [confirmed ? 'confirmed' : 'dismissed', key],
    );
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
