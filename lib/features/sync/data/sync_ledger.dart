import 'dart:collection';
import 'dart:convert';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/ledger_outbox.dart';
import 'package:accounting/features/ledger/data/ledger_store.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_directory.dart';
import 'package:accounting/features/sync/data/sync_postings.dart';
import 'package:accounting/features/sync/domain/sync_operation.dart';
import 'package:sqlite3/sqlite3.dart' show SqlError, SqliteException;
import 'package:uuid/uuid.dart';

typedef CloudConflict = ({
  String operationId,
  LedgerTransaction incoming,
  LedgerTransaction? current,
});

typedef SyncVersionDetails = ({
  Map<String, String> accounts,
  Map<String, String> categories,
  List<String> tags,
  bool? reimbursement,
});

final class SyncLedger {
  SyncLedger(this.db, this.scope)
    : _outbox = LedgerOutbox(db),
      _store = LedgerStore(db),
      _directory = SyncDirectory(db);

  final LedgerDatabase db;
  final String scope;
  final LedgerOutbox _outbox;
  final LedgerStore _store;
  final SyncDirectory _directory;

  Future<String> device() => _outbox.localDeviceId();

  Future<T> withLease<T>(Future<T> Function() action) async {
    final holder = const Uuid().v4();
    final now = DateTime.now();
    final acquired = await db.transaction(() async {
      await db.customStatement(
        'DELETE FROM sync_leases WHERE scope = ? AND expires_at <= ?',
        [scope, now.millisecondsSinceEpoch],
      );
      if (await db.one('SELECT holder FROM sync_leases WHERE scope = ?', [
            scope,
          ]) !=
          null) {
        return false;
      }
      await db.customStatement('INSERT INTO sync_leases VALUES (?, ?, ?)', [
        scope,
        holder,
        now.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      ]);
      return true;
    });
    if (!acquired) throw const DavFailure(DavProblem.busy);
    try {
      return await action();
    } finally {
      await db.customStatement(
        'DELETE FROM sync_leases WHERE scope = ? AND holder = ?',
        [scope, holder],
      );
    }
  }

  Future<({int ordinal, int cursor})> position(String peer) async {
    final row = await db.one(
      'SELECT ordinal, outbox_cursor FROM sync_state WHERE scope = ? AND peer = ?',
      [scope, peer],
    );
    return (
      ordinal: row?.read<int>('ordinal') ?? 0,
      cursor: row?.read<int>('outbox_cursor') ?? 0,
    );
  }

  Future<void> savePosition(String peer, int ordinal, int cursor) =>
      db.customStatement(
        '''
    INSERT INTO sync_state (scope, peer, ordinal, outbox_cursor) VALUES (?, ?, ?, ?)
    ON CONFLICT(scope, peer) DO UPDATE SET ordinal = excluded.ordinal, outbox_cursor = excluded.outbox_cursor
    ''',
        [scope, peer, ordinal, cursor],
      );

  Future<int> receiveFromPeers(
    String schedule,
    Set<String> peers,
    int limit,
    Future<bool> Function(String peer) receive,
  ) async {
    if (peers.isEmpty) return 0;
    final ordered = peers.toList()..sort();
    final start = (await position(schedule)).ordinal % ordered.length;
    final turns = Queue.of([...ordered.skip(start), ...ordered.take(start)]);
    var received = 0;
    while (turns.isNotEmpty && received < limit) {
      final peer = turns.removeFirst();
      if (await receive(peer)) {
        received++;
        turns.addLast(peer);
        await savePosition(schedule, ordered.indexOf(peer) + 1, 0);
      }
    }
    return received;
  }

  Future<List<SyncOperation>> outgoing() => db.transaction(() async {
    final rows = await db.rows(
      '''
      SELECT o.* FROM sync_outbox o WHERE NOT EXISTS (
        SELECT 1 FROM sync_inbox i WHERE i.scope = ? AND i.operation_id = o.operation_id
      )
      ORDER BY o.sequence LIMIT 50
    ''',
      [scope],
    );
    final operations = <SyncOperation>[];
    var size = 0;
    for (final row in rows) {
      final payload = row.read<String>('payload');
      final directory = await _directory.capture(
        jsonDecode(payload) as Map<String, Object?>,
      );
      size +=
          utf8.encode(payload).length +
          utf8.encode(jsonEncode(directory)).length;
      if (size > 2 * 1024 * 1024) {
        if (operations.isNotEmpty) break;
        throw const FormatException('Oversize ledger operation');
      }
      operations.add(
        SyncOperation.fromJson({
          'id': row.read<String>('operation_id'),
          'device': row.read<String>('device_id'),
          'parent': row.readNullable<String>('parent_version_id'),
          'changed': row.read<int>('created_at'),
          'snapshot': payload,
          'directory': directory,
        }),
      );
    }
    return operations;
  });

  Future<void> acceptPacket(
    String peer,
    int ordinal,
    List<SyncOperation> operations, {
    bool own = false,
  }) => db.transaction(() async {
    final pos = await position(peer);
    if (ordinal < pos.ordinal) return;
    if (ordinal != pos.ordinal) {
      throw const FormatException('Invalid sync order');
    }
    for (final item in operations) {
      // Decode every item before allowing the packet cursor to advance.
      item.toTransaction();
      final text = jsonEncode(item.wire);
      final prior = await db.one(
        'SELECT payload FROM sync_inbox WHERE scope = ? AND operation_id = ?',
        [scope, item.id],
      );
      if (prior != null) {
        final existing = SyncOperation.fromJson(
          jsonDecode(prior.read<String>('payload')) as Map<String, Object?>,
        );
        if (!existing.sameIdentity(item)) {
          throw const FormatException('Modified immutable operation');
        }
      } else {
        await db.customStatement(
          '''
          INSERT INTO sync_inbox (scope, operation_id, version_id, transaction_id, payload, status)
          VALUES (?, ?, ?, ?, ?, 'waiting')
        ''',
          [scope, item.id, item.version, item.transactionId, text],
        );
      }
    }
    await savePosition(peer, ordinal + 1, pos.cursor);
    if (own) await _acknowledgeUpload(ordinal, operations);
    await _drain();
  });

  Future<void> _acknowledgeUpload(
    int ordinal,
    List<SyncOperation> operations,
  ) => db.transaction(() async {
    final state = await position('write');
    if (ordinal < state.ordinal) return;
    if (ordinal != state.ordinal) {
      throw const FormatException('Invalid upload cursor');
    }
    for (final item in operations) {
      final row = await db.one(
        'SELECT payload FROM sync_outbox WHERE operation_id = ?',
        [item.id],
      );
      // A restored backup may predate this publication. Replay it from the
      // inbox without advancing past new, unsent local operations.
      if (row == null) continue;
      if (row.read<String>('payload') != item.snapshotText) {
        throw const DavFailure(DavProblem.damaged);
      }
      await _outbox.markSent(item.id, DateTime.now());
    }
    await savePosition('write', ordinal + 1, 0);
  });

  Future<void> _drain() async {
    // Repeat causal passes only when dependencies have changed. Incoming work is persisted.
    var progressed = true;
    while (progressed) {
      progressed = false;
      final pending = await db.rows(
        "SELECT payload FROM sync_inbox WHERE scope = ? AND status = 'waiting' ORDER BY rowid",
        [scope],
      );
      for (final row in pending) {
        final operation = SyncOperation.fromJson(
          jsonDecode(row.read<String>('payload')) as Map<String, Object?>,
        );
        final status = await _apply(operation);
        if (status != 'waiting') {
          await _status(operation.id, status);
          progressed = true;
        }
      }
    }
  }

  Future<void> _status(String id, String status) => db.customStatement(
    'UPDATE sync_inbox SET status = ? WHERE scope = ? AND operation_id = ?',
    [status, scope, id],
  );

  Future<bool> _known(String transactionId, String version) async =>
      await db.one(
        '''
        SELECT 1 AS present WHERE EXISTS (
          SELECT 1 FROM sync_outbox WHERE transaction_id = ? AND version_id = ?
        ) OR EXISTS (
          SELECT 1 FROM sync_inbox WHERE scope = ? AND transaction_id = ? AND version_id = ?
          AND status IN ('conflict', 'resolved', 'applied')
        )
      ''',
        [transactionId, version, scope, transactionId, version],
      ) !=
      null;

  Future<String> _apply(SyncOperation operation) async {
    final known = await db.one(
      'SELECT operation_id, payload, device_id FROM sync_outbox WHERE version_id = ?',
      [operation.version],
    );
    if (known != null) {
      if (known.read<String>('operation_id') != operation.id ||
          known.read<String>('payload') != operation.snapshotText ||
          known.read<String>('device_id') != operation.device) {
        throw const FormatException('Conflicting operation identity');
      }
      return 'applied';
    }
    for (final parent in operation.parents) {
      if (!await _known(operation.transactionId, parent)) return 'waiting';
    }
    final entry = operation.toTransaction();
    final current = await _store.read(entry.id);
    if (current == null &&
        entry.plan.originalId != null &&
        await _store.read(entry.plan.originalId!) == null) {
      return 'waiting';
    }
    if (current != null && !operation.parents.contains(current.version)) {
      return 'conflict';
    }
    if (current == null && operation.parent != null) return 'waiting';

    try {
      await db.transaction(() async {
        await _write(operation, entry, current);
        await db.customStatement(
          'INSERT INTO sync_devices (id) VALUES (?) ON CONFLICT(id) DO NOTHING',
          [operation.device],
        );
        await db.customStatement(
          '''
          INSERT INTO sync_outbox (operation_id, device_id, transaction_id, version_id,
            parent_version_id, kind, created_at, payload, sent_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
          [
            operation.id,
            operation.device,
            entry.id,
            entry.version,
            operation.parent,
            operation.deleted ? 'delete' : 'upsert',
            operation.changed.millisecondsSinceEpoch,
            operation.snapshotText,
            DateTime.now().millisecondsSinceEpoch,
          ],
        );
        await _closeParents(operation.parents);
      });
      return 'applied';
    } on LedgerException {
      return 'conflict';
    } on SqliteException catch (error) {
      if (error.resultCode != SqlError.SQLITE_CONSTRAINT) rethrow;
      return 'conflict';
    }
  }

  Future<void> _write(
    SyncOperation operation,
    LedgerTransaction entry,
    LedgerTransaction? current,
  ) async {
    // Parent categories in the bundle may occur after their children.
    await db.customStatement('PRAGMA defer_foreign_keys = ON');
    await _directory.install(operation, entry);
    await validateSyncPostings(_store, entry, current);
    await db.customStatement(
      '''
      INSERT INTO transactions (id, book_id, version_id, kind, occurred_at, memo, original_id, deleted_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET version_id = excluded.version_id, occurred_at = excluded.occurred_at,
        memo = excluded.memo, deleted_at = excluded.deleted_at
    ''',
      [
        entry.id,
        entry.bookId,
        entry.version,
        entry.plan.kind.name,
        entry.occurredAt.millisecondsSinceEpoch,
        entry.memo,
        entry.plan.originalId,
        entry.deletedAt?.millisecondsSinceEpoch,
      ],
    );
    for (final table in [
      'transaction_entries',
      'transaction_splits',
      'transaction_tags',
    ]) {
      await db.customStatement('DELETE FROM $table WHERE transaction_id = ?', [
        entry.id,
      ]);
    }
    await _store.writeEntries(entry);
    final source = entry.source;
    if (current == null && source != null) {
      await db.customStatement(
        '''
        INSERT INTO transaction_sources (book_id, source_type, source_key, transaction_id, intent)
        VALUES (?, ?, ?, ?, ?)
      ''',
        [
          entry.bookId,
          source.type,
          source.key,
          entry.id,
          operation.directory['intent'] as String,
        ],
      );
    }
    for (final tag in operation.tags) {
      await db.customStatement(
        '''
        INSERT INTO transaction_tags (book_id, transaction_id, tag_id) VALUES (?, ?, ?)
      ''',
        [entry.bookId, entry.id, tag],
      );
    }
    final claim =
        (operation.snapshot['reimbursement'] ??
                operation.directory['legacyClaim'])
            as bool?;
    if (entry.plan.kind == TransactionKind.expense && claim != null) {
      if (claim) {
        await db.customStatement(
          'INSERT OR IGNORE INTO reimbursement_claims VALUES (?)',
          [entry.id],
        );
      } else {
        if (await db.one(
              '''
          SELECT t.id FROM transactions t JOIN transaction_sources s ON t.id = s.transaction_id
          WHERE t.original_id = ? AND s.source_type = 'reimbursement' LIMIT 1
        ''',
              [entry.id],
            ) !=
            null) {
          throw const LedgerException(LedgerError.linkedTransaction);
        }
        await db.customStatement(
          'DELETE FROM reimbursement_claims WHERE transaction_id = ?',
          [entry.id],
        );
      }
    }
    if ((await db.rows('PRAGMA foreign_key_check')).isNotEmpty) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
  }

  Future<void> _closeParents(List<String> parents) async {
    for (final parent in parents) {
      await db.customStatement(
        '''
        UPDATE sync_inbox SET status = 'resolved'
        WHERE scope = ? AND version_id = ? AND status = 'conflict'
      ''',
        [scope, parent],
      );
    }
  }

  Future<List<CloudConflict>> conflicts() async => [
    for (final row in await db.rows(
      "SELECT payload FROM sync_inbox WHERE scope = ? AND status = 'conflict' ORDER BY rowid",
      [scope],
    ))
      await _conflict(row.read<String>('payload')),
  ];

  Future<CloudConflict> _conflict(String payload) async {
    final parsed = SyncOperation.fromJson(
      jsonDecode(payload) as Map<String, Object?>,
    );
    return (
      operationId: parsed.id,
      incoming: parsed.toTransaction(),
      current: await _store.read(parsed.transactionId),
    );
  }

  Future<({SyncVersionDetails? current, SyncVersionDetails incoming})> compare(
    CloudConflict conflict,
  ) => db.transaction(() async {
    final row = await db.one(
      "SELECT payload FROM sync_inbox WHERE scope = ? AND operation_id = ? AND status = 'conflict'",
      [scope, conflict.operationId],
    );
    if (row == null) throw const LedgerException(LedgerError.staleVersion);
    final incoming = SyncOperation.fromJson(
      jsonDecode(row.read<String>('payload')) as Map<String, Object?>,
    );
    final version = conflict.current?.version;
    final current = version == null
        ? null
        : await db.one('SELECT payload FROM sync_outbox WHERE version_id = ?', [
            version,
          ]);
    final snapshot = current == null
        ? null
        : jsonDecode(current.read<String>('payload')) as Map<String, Object?>;
    return (
      current: snapshot == null
          ? null
          : _details(snapshot, await _directory.capture(snapshot)),
      incoming: _details(incoming.snapshot, incoming.directory),
    );
  });

  SyncVersionDetails _details(
    Map<String, Object?> snapshot,
    Map<String, Object?> directory,
  ) {
    Map<String, String> names(Object? values) => {
      for (final row in syncRows(values ?? []))
        if (row['id'] case final String id)
          if (row['name'] case final String name) id: name,
    };
    final rows = syncRows(directory['categories'] ?? []);
    final categories = names(rows);
    return (
      accounts: names(directory['accounts']),
      categories: {
        for (final row in rows)
          if (row['id'] case final String id)
            if (categories[id] case final String name)
              id: [
                if (categories[row['parent_id']] case final String parent)
                  parent,
                name,
              ].join(' / '),
      },
      tags: names(snapshot['tags']).values.toList(),
      reimbursement:
          (snapshot['reimbursement'] ?? directory['legacyClaim']) as bool?,
    );
  }

  Future<int> waiting() async => (await db.one(
    "SELECT count(*) AS count FROM sync_inbox WHERE scope = ? AND status = 'waiting'",
    [scope],
  ))!.read<int>('count');

  Future<void> resolve(
    String id, {
    required String expectedVersion,
    required bool useIncoming,
  }) => db.transaction(() async {
    final row = await db.one(
      "SELECT payload FROM sync_inbox WHERE scope = ? AND operation_id = ? AND status = 'conflict'",
      [scope, id],
    );
    if (row == null) throw const LedgerException(LedgerError.staleVersion);
    final operation = SyncOperation.fromJson(
      jsonDecode(row.read<String>('payload')) as Map<String, Object?>,
    );
    final current = await _store.read(operation.transactionId);
    if (current == null || current.version != expectedVersion) {
      throw const LedgerException(LedgerError.staleVersion);
    }
    final version = const Uuid().v4();
    final chosen = useIncoming ? operation.toTransaction() : current;
    final desired = (
      id: chosen.id,
      bookId: chosen.bookId,
      version: version,
      occurredAt: chosen.occurredAt,
      memo: chosen.memo,
      source: chosen.source,
      deletedAt: chosen.deletedAt,
      plan: chosen.plan,
    );
    if (useIncoming) {
      await _write(operation, desired, current);
    } else {
      await db.customStatement(
        'UPDATE transactions SET version_id = ? WHERE id = ?',
        [version, current.id],
      );
    }
    final book = (await _store.book(chosen.bookId))!;
    final tags = <LedgerTag>[
      for (final row in await db.rows(
        '''
            SELECT t.* FROM transaction_tags a JOIN tags t ON t.id = a.tag_id WHERE a.transaction_id = ?
          ''',
        [chosen.id],
      ))
        (
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          bookId: book.id,
          archived: row.read<int>('archived') == 1,
        ),
    ];
    await _outbox.enqueue(
      entry: desired,
      book: book,
      previousVersion: current.version,
      changedAt: DateTime.now(),
      tags: tags,
      mergeParents: [operation.version],
    );
    await _status(id, 'resolved');
    await _drain();
  });
}
