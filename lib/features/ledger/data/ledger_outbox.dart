import 'dart:convert';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:uuid/uuid.dart';

typedef OutboxOperation = ({
  int sequence,
  String id,
  String deviceId,
  String transactionId,
  String version,
  String? parentVersion,
  String kind,
  DateTime createdAt,
  String payload,
});

/// The network layer will consume these immutable, transaction-scoped payloads.
final class LedgerOutbox {
  const LedgerOutbox(this._db);

  final LedgerDatabase _db;

  Future<String> localDeviceId() => _db.transaction(_ensureDevice);

  Future<String> _ensureDevice() async {
    final saved = await _db.one(
      'SELECT id FROM sync_devices WHERE local_slot = 1',
    );
    if (saved != null) return saved.read<String>('id');
    final id = const Uuid().v4();
    await _db.customStatement(
      'INSERT INTO sync_devices (id, local_slot) VALUES (?, 1)',
      [id],
    );
    return id;
  }

  Future<void> enqueue({
    required LedgerTransaction entry,
    required Book book,
    required String? previousVersion,
    required DateTime changedAt,
    List<LedgerTag> tags = const [],
    List<String> mergeParents = const [],
  }) async {
    final device = await _ensureDevice();
    await _db.customStatement(
      '''
      INSERT INTO sync_outbox (
        operation_id, device_id, transaction_id, version_id, parent_version_id, kind, created_at, payload
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        const Uuid().v4(),
        device,
        entry.id,
        entry.version,
        previousVersion,
        entry.deletedAt == null ? 'upsert' : 'delete',
        changedAt.millisecondsSinceEpoch,
        _snapshot(
          entry,
          book,
          tags,
          reimbursement: _db.schemaVersion >= 6
              ? await _db.one(
                      'SELECT transaction_id FROM reimbursement_claims WHERE transaction_id = ?',
                      [entry.id],
                    ) !=
                    null
              : null,
          mergeParents: mergeParents,
        ),
      ],
    );
  }

  Future<List<OutboxOperation>> pending({int limit = 100}) async {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    return (await _db.rows(
          'SELECT * FROM sync_outbox WHERE sent_at IS NULL ORDER BY sequence LIMIT ?',
          [limit],
        ))
        .map(
          (row) => (
            sequence: row.read<int>('sequence'),
            id: row.read<String>('operation_id'),
            deviceId: row.read<String>('device_id'),
            transactionId: row.read<String>('transaction_id'),
            version: row.read<String>('version_id'),
            parentVersion: row.readNullable<String>('parent_version_id'),
            kind: row.read<String>('kind'),
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              row.read<int>('created_at'),
              isUtc: true,
            ),
            payload: row.read<String>('payload'),
          ),
        )
        .toList();
  }

  /// Repeating an acknowledgement preserves the original completion timestamp.
  Future<void> markSent(String operationId, DateTime sentAt) =>
      _db.customStatement(
        '''
    UPDATE sync_outbox SET sent_at = ? WHERE operation_id = ? AND sent_at IS NULL
    ''',
        [sentAt.millisecondsSinceEpoch, operationId],
      );

  static String _snapshot(
    LedgerTransaction entry,
    Book book,
    List<LedgerTag> tags, {
    required bool? reimbursement,
    required List<String> mergeParents,
  }) => jsonEncode({
    'schema': 1,
    'reimbursement': ?reimbursement,
    if (mergeParents.isNotEmpty) 'mergeParents': mergeParents,
    'tags': [
      for (final tag in tags) {'id': tag.id, 'name': tag.name},
    ],
    'id': entry.id,
    'bookId': entry.bookId,
    'version': entry.version,
    'baseCurrency': _currency(book.currency),
    'kind': entry.plan.kind.name,
    'occurredAt': entry.occurredAt.millisecondsSinceEpoch,
    'deletedAt': entry.deletedAt?.millisecondsSinceEpoch,
    'memo': entry.memo,
    'originalId': entry.plan.originalId,
    if (entry.source case final source?)
      'source': {'type': source.type, 'key': source.key},
    'entries': [
      for (final item in entry.plan.postings)
        {
          'bucket': item.bucket.name,
          'accountId': item.accountId,
          'currency': _currency(item.currency),
          'minor': item.minor.toString(),
          'bookMinor': item.bookMinor.toString(),
          if (item.rate case final rate?)
            'rate': {
              'numerator': rate.numerator.toString(),
              'denominator': rate.denominator.toString(),
            },
        },
    ],
    'splits': [
      for (final item in entry.plan.allocations)
        {
          'categoryId': item.categoryId,
          'minor': item.minor.toString(),
          'bookMinor': item.bookMinor.toString(),
        },
    ],
  });

  static Map<String, Object> _currency(Currency currency) => {
    'code': currency.code,
    'scale': currency.scale,
  };
}
