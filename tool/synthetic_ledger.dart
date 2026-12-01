import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';

const syntheticLedgerCount = 100000;
const syntheticLedgerName = '合成性能账本';

Future<Map<String, Object>> seedSyntheticLedger(LedgerDatabase db) async {
  final repo = DriftLedgerRepository(db);
  final seed = defaultCatalog('zh');
  await db.transaction(() async {
    final catalog = await repo.openCatalog(
      seed,
      initialWalletTypes: defaultWalletTypes,
    );
    if (catalog.book.name == syntheticLedgerName) return;
    if ((await db.one('SELECT COUNT(*) AS n FROM transactions'))!
            .read<int>('n') !=
        0) {
      throw StateError('Expected an empty benchmark ledger');
    }
    final book = await repo.createBook(syntheticLedgerName, seed.currency);
    await repo.seedBook(book, seed, defaultWalletTypes);
    final bench = await repo.catalogForBook(book.id);
    final account = bench.accounts.first;
    final category = bench.categories.values.firstWhere(
      (category) => category.kind.name == 'expense',
    );
    final device = await repo.outbox.localDeviceId();
    final end = DateTime.now().millisecondsSinceEpoch - 60000;
    await db.customStatement(
      '''
      WITH RECURSIVE sample(n) AS (
        VALUES (1) UNION ALL SELECT n + 1 FROM sample WHERE n < ?
      )
      INSERT INTO transactions (id, book_id, version_id, kind, occurred_at, memo)
      SELECT printf('bench-%06d', n), ?, printf('bench-version-%06d', n),
        'expense', ? - n * 900000, printf('合成样本 %06d', n)
      FROM sample
    ''',
      [syntheticLedgerCount, book.id, end],
    );
    for (final (ordinal, bucket, sign) in [
      (0, 'account', -1),
      (1, 'expense', 1),
    ]) {
      await db.customStatement(
        '''
        INSERT INTO transaction_entries
          (transaction_id, book_id, ordinal, bucket, account_id, currency_code,
            minor, book_minor, rate_numerator, rate_denominator)
        SELECT id, book_id, ?, ?, ?, 'CNY', ?, ?, ?, ?
        FROM transactions WHERE book_id = ?
      ''',
        [
          ordinal,
          bucket,
          ordinal == 0 ? account.id : null,
          sign * 2980,
          sign * 2980,
          ordinal == 0 ? '1' : null,
          ordinal == 0 ? '1' : null,
          book.id,
        ],
      );
    }
    await db.customStatement(
      '''
      INSERT INTO transaction_splits (transaction_id, book_id, category_id, minor, book_minor)
      SELECT id, book_id, ?, 2980, 2980 FROM transactions WHERE book_id = ?
    ''',
      [category.id, book.id],
    );
    // These rows are benchmark fixtures in a package without a WebDAV profile.
    await db.customStatement(
      '''
      INSERT INTO sync_outbox (operation_id, device_id, transaction_id, version_id,
        kind, created_at, payload, sent_at)
      SELECT 'op-' || id, ?, id, version_id, 'upsert', occurred_at, '{}', occurred_at
      FROM transactions WHERE book_id = ?
    ''',
      [device, book.id],
    );
    await repo.activateBook(book.id);
  });
  final count = (await db.one('SELECT COUNT(*) AS n FROM transactions'))!
      .read<int>('n');
  if (count != syntheticLedgerCount ||
      (await repo.checkIntegrity()).isNotEmpty) {
    throw StateError('Benchmark ledger validation failed');
  }
  return {'count': count, 'ledger': syntheticLedgerName};
}
