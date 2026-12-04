import 'dart:io';

import 'package:accounting/core/database/ledger_schema.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show SqlError;

class LedgerDatabase extends GeneratedDatabase {
  LedgerDatabase(super.executor);

  LedgerDatabase.lazyFile(Future<File> Function() file)
    : super(LazyDatabase(() async => _fileExecutor(await file())));

  static LedgerDatabase open(File file) => LedgerDatabase(_fileExecutor(file));

  static QueryExecutor _fileExecutor(
    File file,
  ) => NativeDatabase.createInBackground(
    file,
    setup: (database) {
      database.execute('PRAGMA foreign_keys = ON');

      // Switching a fresh database to WAL can return SQLITE_BUSY without
      // invoking the busy handler. Retry only this mode change on the worker.
      final deadline = Stopwatch()..start();
      while (true) {
        try {
          final mode = database
              .select('PRAGMA journal_mode = WAL')
              .single['journal_mode'];
          if (mode != 'wal') throw StateError('SQLite did not enable WAL');
          break;
        } on SqliteException catch (error) {
          if (error.resultCode != SqlError.SQLITE_BUSY ||
              deadline.elapsed >= const Duration(seconds: 5)) {
            rethrow;
          }
          sleep(const Duration(milliseconds: 25));
        }
      }
      database.execute('PRAGMA busy_timeout = 5000');
    },
  );

  @override
  int get schemaVersion => 10;

  // The versioned SQLite schema is defined in ledger_schema.dart.
  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _migrate(0, schemaVersion),
    onUpgrade: (_, from, to) => _migrate(from, to),
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA busy_timeout = 5000');
      // Keep the reusable WAL small after SQLite checkpoints a transaction.
      await customStatement('PRAGMA journal_size_limit = 4194304');
    },
  );

  Future<void> _migrate(int from, int to) {
    if (from < 0 || to > schemaVersion || from >= to) {
      throw StateError('Unsupported ledger schema version');
    }
    return transaction(() async {
      final installed = (await one('PRAGMA user_version'))!
          .read<int>('user_version');
      if (installed == to) return;
      if (installed < from || installed > to) {
        throw StateError('Ledger schema version changed before migration');
      }
      if (installed < 1 && to >= 1) {
        for (final statement in ledgerSchemaV1) {
          await customStatement(statement);
        }
      }
      if (installed < 2 && to >= 2) {
        for (final statement in ledgerSchemaV2) {
          await customStatement(statement);
        }
      }
      if (installed < 3 && to >= 3) {
        for (final statement in ledgerSchemaV3) {
          await customStatement(statement);
        }
      }
      if (installed < 4 && to >= 4) {
        for (final statement in ledgerSchemaV4) {
          await customStatement(statement);
        }
      }
      if (installed < 5 && to >= 5) {
        for (final statement in ledgerSchemaV5) {
          await customStatement(statement);
        }
      }
      if (installed < 6 && to >= 6) {
        for (final statement in ledgerSchemaV6) {
          await customStatement(statement);
        }
      }
      if (installed < 7 && to >= 7) {
        for (final statement in ledgerSchemaV7) {
          await customStatement(statement);
        }
      }
      if (installed < 8 && to >= 8) {
        for (final statement in ledgerSchemaV8) {
          await customStatement(statement);
        }
      }
      if (installed < 9 && to >= 9) {
        for (final statement in ledgerSchemaV9) {
          await customStatement(statement);
        }
      }
      if (installed < 10 && to >= 10) {
        for (final statement in ledgerSchemaV10) {
          await customStatement(statement);
        }
      }
      // The schema version and the DDL commit together.
      await customStatement('PRAGMA user_version = $to');
    });
  }

  Future<List<QueryRow>> rows(String sql, [List<Object> args = const []]) =>
      customSelect(
        sql,
        variables: [
          for (final arg in args)
            switch (arg) {
              int() => Variable<int>(arg),
              String() => Variable<String>(arg),
              _ => throw ArgumentError('Unsupported SQLite bind argument'),
            },
        ],
      ).get();

  Future<QueryRow?> one(String sql, [List<Object> args = const []]) async =>
      (await rows(sql, args)).singleOrNull;
}
