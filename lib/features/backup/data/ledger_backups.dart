import 'dart:io';
import 'dart:isolate';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/database/ledger_schema.dart';
import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

typedef LocalBackup = ({
  File file,
  String kind,
  DateTime createdAt,
  bool encrypted,
});

final class LedgerBackups {
  LedgerBackups(this.directory, this.database);
  final Directory directory;
  final LedgerDatabase database;
  static const _uuid = Uuid();
  static final _name = RegExp(r'^(manual|auto|safety)-(\d+)-[0-9a-f-]+\.afb$');
  static const _tables = [
    'currencies',
    'books',
    'accounts',
    'categories',
    'transactions',
    'transaction_entries',
    'transaction_splits',
    'sync_devices',
    'sync_outbox',
    'transaction_sources',
    'entry_drafts',
    'active_book',
    'tags',
    'transaction_tags',
    'budgets',
    'entry_templates',
    'recurring_rules',
    'reimbursement_claims',
    'attachments',
    'sync_assets',
    'sync_asset_tombstones',
    'sync_inbox',
    'sync_asset_waiting',
  ];

  File get _live => File.fromUri(directory.uri.resolve('ledger.sqlite'));
  Directory get _history => Directory.fromUri(directory.uri.resolve('backups'));

  Future<List<LocalBackup>> history() async {
    if (!await _history.exists()) return [];
    final records = <LocalBackup>[];
    await for (final file in _history.list(followLinks: false)) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      final match = _name.firstMatch(name);
      if (match == null) continue;
      bool encrypted;
      try {
        encrypted = await encryptedBackup(file);
      } catch (_) {
        // An unreadable history item remains visible for manual deletion.
        encrypted = false;
      }
      records.add((
        file: file,
        kind: match[1]!,
        createdAt: DateTime.fromMillisecondsSinceEpoch(int.parse(match[2]!)),
        encrypted: encrypted,
      ));
    }
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return records;
  }

  Future<File> create({String? password, String kind = 'manual'}) async {
    if (kind != 'manual' && kind != 'auto' && kind != 'safety') {
      throw ArgumentError('Invalid backup kind');
    }
    final working = await directory.createTemp('snapshot-');
    try {
      final staged = File.fromUri(working.uri.resolve('payload.afb'));
      await createPortable(staged, password: password);
      await _history.create(recursive: true);
      final name =
          '$kind-${DateTime.now().millisecondsSinceEpoch}-${_uuid.v4()}.afb';
      return await staged.rename(File.fromUri(_history.uri.resolve(name)).path);
    } finally {
      await working.delete(recursive: true);
    }
  }

  Future<void> createPortable(File output, {String? password}) async {
    await database.rows('PRAGMA user_version');
    final working = await directory.createTemp('portable-');
    try {
      final snapshot = File.fromUri(working.uri.resolve('snapshot.sqlite'));
      await _snapshot(_live, snapshot);
      await packBackup(snapshot, output, password: password);
    } finally {
      await working.delete(recursive: true);
    }
  }

  Future<void> delete(LocalBackup record) async {
    if (record.file.parent.absolute.path != _history.absolute.path ||
        !_name.hasMatch(record.file.uri.pathSegments.last)) {
      throw ArgumentError('Invalid history path');
    }
    await record.file.delete();
  }

  Future<void> restore(File source, {String? password}) async {
    final working = await directory.createTemp('restore-');
    try {
      final staging = File.fromUri(working.uri.resolve('incoming.sqlite'));
      await unpackBackup(source, staging, password: password);
      await _verifyStructure(staging);
      final check = LedgerDatabase.open(staging);
      try {
        if ((await DriftLedgerRepository(check).checkIntegrity()).isNotEmpty) {
          throw const FormatException('Backup ledger integrity checks failed');
        }
      } finally {
        await check.close();
      }
      final schema = 'restore_${_uuid.v4().replaceAll('-', '')}';
      await database
          .transaction(() async {
            // The writer lock excludes foreground edits and remote worker writes.
            // A separate WAL reader snapshots the old committed state.
            await create(kind: 'safety');
            await database.customStatement('ATTACH DATABASE ? AS $schema', [
              staging.path,
            ]);
            await _replaceContents(schema);
          })
          .whenComplete(() async {
            final attached = await database.rows('PRAGMA database_list');
            if (attached.any((row) => row.read<String>('name') == schema)) {
              await database.customStatement('DETACH DATABASE $schema');
            }
          });
    } finally {
      await working.delete(recursive: true);
    }
  }

  Future<void> clear() => database.transaction(() async {
    await create(kind: 'safety');
    await _replaceContents(null);
    await database.customStatement('DELETE FROM capture_candidates');
    await database.customStatement('DELETE FROM receipt_images');
    await database.customStatement('DELETE FROM receipt_corrections');
  });

  Future<void> _replaceContents(String? source) async {
    final currentDevice = await DriftLedgerRepository(database).outbox
        .localDeviceId();
    await database.customStatement('PRAGMA defer_foreign_keys = ON');
    await database.customStatement(
      'DELETE FROM sync_leases WHERE expires_at <= ?',
      [DateTime.now().millisecondsSinceEpoch],
    );
    if ((await database.rows('SELECT scope FROM sync_leases LIMIT 1'))
        .isNotEmpty) {
      throw StateError('Cloud sync is in progress');
    }
    await database.customStatement('DELETE FROM sync_state');
    for (final table in _tables.reversed) {
      await database.customStatement('DELETE FROM $table');
    }
    await database.customStatement(
      "DELETE FROM sqlite_sequence WHERE name IN ('sync_outbox', 'sync_assets')",
    );
    if (source != null) {
      for (final table in _tables) {
        await database.customStatement(
          'INSERT INTO $table SELECT * FROM $source.$table ORDER BY rowid',
        );
      }
      await database.customStatement(
        "DELETE FROM sqlite_sequence WHERE name IN ('sync_outbox', 'sync_assets')",
      );
      await database.customStatement('''
        INSERT INTO sqlite_sequence(name, seq)
        SELECT name, seq FROM $source.sqlite_sequence WHERE name IN ('sync_outbox', 'sync_assets')
      ''');
      await database.customStatement(
        'UPDATE sync_devices SET local_slot = NULL WHERE local_slot = 1',
      );
    }
    await database.customStatement(
      '''
      INSERT INTO sync_devices (id, local_slot) VALUES (?, 1)
      ON CONFLICT(id) DO UPDATE SET local_slot = 1
    ''',
      [currentDevice],
    );
    if ((await DriftLedgerRepository(database).checkIntegrity()).isNotEmpty) {
      throw const FormatException('Restored ledger integrity checks failed');
    }
  }

  Future<int?> nextAutomatic() async {
    final latest = (await history())
        .where((item) => item.kind == 'auto')
        .firstOrNull;
    return latest?.createdAt
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
  }

  Future<bool> runAutomatic(String? password) async {
    final due = await nextAutomatic();
    if (due != null && due > DateTime.now().millisecondsSinceEpoch) {
      return false;
    }
    await create(password: password, kind: 'auto');
    final outdated = (await history())
        .where((item) => item.kind == 'auto')
        .skip(7);
    for (final item in outdated) {
      await delete(item);
    }
    return true;
  }
}

Future<void> _snapshot(File source, File output) => Isolate.run(() {
  final live = sqlite3.open(source.path, mode: OpenMode.readOnly);
  try {
    live.execute('PRAGMA busy_timeout = 5000');
    live.execute('VACUUM INTO ?', [output.path]);
  } finally {
    live.close();
  }
  // Unconfirmed capture data and review drafts live only on their source device.
  final archive = sqlite3.open(output.path);
  try {
    final version =
        archive.select('PRAGMA user_version').single['user_version'] as int;
    if (version >= 8) {
      archive.execute('PRAGMA secure_delete = ON');
      archive.execute('DELETE FROM capture_candidates');
      archive.execute("DELETE FROM entry_drafts WHERE scope LIKE 'capture:%'");
      if (version >= 9) {
        if (version >= 10) archive.execute('DROP TABLE receipt_corrections');
        // OCR data is device-local. Keep the portable schema readable by v8.
        archive.execute('DROP TABLE capture_candidates');
        archive.execute('DROP TABLE receipt_images');
        for (final statement in ledgerSchemaV8) {
          archive.execute(statement);
        }
        archive.execute('PRAGMA user_version = 8');
      }
    }
  } finally {
    archive.close();
  }
});

Future<void> _verifyStructure(File file) => Isolate.run(() {
  final actual = sqlite3.open(file.path, mode: OpenMode.readOnly);
  final baseline = sqlite3.openInMemory();
  try {
    actual.execute('PRAGMA trusted_schema = OFF');
    final version =
        actual.select('PRAGMA user_version').single['user_version'] as int;
    const versions = [
      ledgerSchemaV1,
      ledgerSchemaV2,
      ledgerSchemaV3,
      ledgerSchemaV4,
      ledgerSchemaV5,
      ledgerSchemaV6,
      ledgerSchemaV7,
      ledgerSchemaV8,
      ledgerSchemaV9,
      ledgerSchemaV10,
    ];
    if (version < 1 || version > versions.length) {
      throw const FormatException('Unsupported database version');
    }
    for (final migration in versions.take(version)) {
      for (final statement in migration) {
        baseline.execute(statement);
      }
    }
    const query =
        "SELECT type, name, sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name";
    final expected = baseline.select(query);
    final received = actual.select(query);
    if (expected.length != received.length ||
        expected.indexed.any((pair) {
          final (i, row) = pair;
          return [
            'type',
            'name',
            'sql',
          ].any((key) => row[key] != received[i][key]);
        })) {
      throw const FormatException('Unexpected database structure');
    }
  } finally {
    actual.close();
    baseline.close();
  }
});
