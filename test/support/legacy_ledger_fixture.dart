import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:drift/native.dart';

class LegacyLedgerDatabase extends LedgerDatabase {
  LegacyLedgerDatabase(File file) : super(NativeDatabase(file));

  @override
  int get schemaVersion => 1;
}

Future<void> writeLegacyLedger(LegacyLedgerDatabase db) =>
    db.transaction(() async {
      await db.customStatement("INSERT INTO currencies VALUES ('CNY', 2)");
      await db.customStatement(
        "INSERT INTO books VALUES ('v1-book', 'Synthetic v1 ledger', 'CNY')",
      );
      await db.customStatement(
        "INSERT INTO accounts VALUES ('v1-cash', 'v1-book', 'Synthetic v1 wallet', 'CNY', 'asset')",
      );
      await db.customStatement(
        "INSERT INTO categories VALUES ('v1-category', 'v1-book', 'Synthetic v1 category', 'expense')",
      );
      await db.customStatement('''
    INSERT INTO transactions (id, book_id, version_id, kind, occurred_at, memo)
    VALUES ('v1-bill', 'v1-book', 'v1-revision', 'expense', 1795752000000, 'Synthetic v1 record')
    ''');
      await db.customStatement('''
    INSERT INTO transaction_entries VALUES
      ('v1-bill', 'v1-book', 0, 'account', 'v1-cash', 'CNY', -125, -125, '1', '1'),
      ('v1-bill', 'v1-book', 1, 'expense', NULL, 'CNY', 125, 125, NULL, NULL)
    ''');
      await db.customStatement(
        "INSERT INTO transaction_splits VALUES ('v1-bill', 'v1-book', 'v1-category', 125, 125)",
      );
      await db.customStatement(
        "INSERT INTO sync_devices VALUES ('v1-device', 1)",
      );
      await db.customStatement('''
    INSERT INTO sync_outbox (operation_id, device_id, transaction_id, version_id, kind, created_at, payload)
    VALUES ('v1-operation', 'v1-device', 'v1-bill', 'v1-revision', 'upsert', 1795752000000, '{"schema":1}')
    ''');
    });
