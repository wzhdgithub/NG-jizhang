import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/sync/domain/sync_operation.dart';

typedef _Layout = ({String table, List<String> fields});

const _books = (
  table: 'books',
  fields: ['id', 'name', 'currency_code', 'purpose', 'symbol', 'tint'],
);
const _accounts = (
  table: 'accounts',
  fields: [
    'id',
    'book_id',
    'name',
    'currency_code',
    'kind',
    'wallet_type',
    'archived',
    'limit_minor',
    'statement_day',
    'payment_day',
    'reminder',
    'valuation_rate',
  ],
);
const _categories = (
  table: 'categories',
  fields: [
    'id',
    'book_id',
    'name',
    'kind',
    'parent_id',
    'merged_id',
    'position',
    'hidden',
    'archived',
    'symbol',
    'tint',
  ],
);
const _tags = (table: 'tags', fields: ['id', 'book_id', 'name', 'archived']);

final class SyncDirectory {
  const SyncDirectory(this.db);

  final LedgerDatabase db;

  Future<Map<String, Object?>> capture(Map<String, Object?> snapshot) async {
    final bookId = syncUuid(snapshot['bookId']);
    final accountIds = syncRows(snapshot['entries'])
        .map((item) => item['accountId'])
        .whereType<String>()
        .toSet();
    final accountRows = [
      for (final id in accountIds) await _read(_accounts, id),
    ];
    final categoryIds = syncRows(snapshot['splits'])
        .map((item) => syncUuid(item['categoryId']))
        .toSet();
    final categories = <Map<String, Object?>>[];
    final processed = <String>{};
    while (categoryIds.isNotEmpty) {
      final id = categoryIds.first;
      categoryIds.remove(id);
      if (!processed.add(id)) continue;
      final row = await _read(_categories, id);
      categories.add(row);
      for (final field in ['parent_id', 'merged_id']) {
        if (row[field] case final String related) categoryIds.add(related);
      }
    }
    final id = syncUuid(snapshot['id']);
    return {
      'book': await _read(_books, bookId),
      'accounts': accountRows,
      'categories': categories,
      'tags': [
        for (final tag in syncRows(snapshot['tags'] ?? []))
          (await db.one(
                'SELECT ${_tags.fields.join(', ')} FROM tags WHERE id = ?',
                [syncUuid(tag['id'])],
              ))?.data ??
              {
                'id': tag['id'],
                'name': tag['name'],
                'book_id': bookId,
                'archived': 0,
              },
      ],
      'intent': (await db.one(
        'SELECT intent FROM transaction_sources WHERE transaction_id = ?',
        [id],
      ))?.read<String>('intent'),
      if (snapshot['reimbursement'] == null)
        'legacyClaim':
            await db.one(
              'SELECT transaction_id FROM reimbursement_claims WHERE transaction_id = ?',
              [id],
            ) !=
            null,
    };
  }

  Future<void> install(SyncOperation operation, LedgerTransaction entry) async {
    final metadata = operation.directory;
    final book = metadata['book'] as Map<String, Object?>;
    final base = syncCurrency(operation.snapshot['baseCurrency']);
    if (book['id'] != entry.bookId || book['currency_code'] != base.code) {
      throw const FormatException('Book identity mismatch');
    }
    await _register(base);
    for (final currency
        in entry.plan.postings.map((item) => item.currency).toSet()) {
      await _register(currency);
    }
    final accountRows = syncRows(metadata['accounts']);
    final accountIds = entry.plan.postings
        .map((row) => row.accountId)
        .nonNulls
        .toSet();
    if (accountRows.length != accountIds.length ||
        !accountRows.every((row) => accountIds.contains(row['id'])) ||
        accountRows.map((row) => row['id']).toSet().length !=
            accountIds.length) {
      throw const FormatException('Account references mismatch');
    }
    final bookPurpose = BookPurpose.values.byName(book['purpose'] as String);
    LedgerSymbol.values.byName(book['symbol'] as String);
    LedgerTint.values.byName(book['tint'] as String);
    await _insert(_books, {...book, 'purpose': bookPurpose.name});
    for (final row in accountRows) {
      _sameBook(row, entry.bookId);
      final kind = AccountKind.values.byName(row['kind'] as String);
      final type = WalletType.values.byName(row['wallet_type'] as String);
      if (type.side != kind) {
        throw const FormatException('Account type mismatch');
      }
      await _insert(_accounts, row);
    }
    final categories = syncRows(metadata['categories']);
    if (categories.length > 500) {
      throw const FormatException('Too many categories');
    }
    for (final row in categories) {
      _sameBook(row, entry.bookId);
      CategoryKind.values.byName(row['kind'] as String);
      LedgerSymbol.values.byName(row['symbol'] as String);
      LedgerTint.values.byName(row['tint'] as String);
      await _insert(_categories, row);
    }
    final tags = syncRows(metadata['tags']);
    if (tags.length > 200 ||
        tags
            .map((row) => row['id'])
            .toSet()
            .difference(operation.tags.toSet())
            .isNotEmpty ||
        tags.length != operation.tags.toSet().length) {
      throw const FormatException('Tag references mismatch');
    }
    for (final row in tags) {
      _sameBook(row, entry.bookId);
      await _insert(_tags, row);
    }
  }

  void _sameBook(Map<String, Object?> row, String bookId) {
    if (!isSyncUuid(row['id'] as String) || row['book_id'] != bookId) {
      throw const FormatException('Directory scope mismatch');
    }
  }

  Future<void> _register(Currency currency) async {
    await db.customStatement(
      'INSERT INTO currencies (code, scale) VALUES (?, ?) ON CONFLICT(code) DO NOTHING',
      [currency.code, currency.scale],
    );
    final existing = await db.one(
      'SELECT scale FROM currencies WHERE code = ?',
      [currency.code],
    );
    if (existing?.read<int>('scale') != currency.scale) {
      throw const LedgerException(LedgerError.currencyScaleMismatch);
    }
  }

  Future<Map<String, Object?>> _read(_Layout layout, String id) async =>
      (await db.one(
        'SELECT ${layout.fields.join(', ')} FROM ${layout.table} WHERE id = ?',
        [id],
      ))?.data ??
      (throw const FormatException('Missing directory record'));

  Future<void> _insert(_Layout layout, Map<String, Object?> row) =>
      db.customStatement(
        'INSERT INTO ${layout.table} (${layout.fields.join(', ')}) '
        'VALUES (${List.filled(layout.fields.length, '?').join(', ')}) '
        'ON CONFLICT(id) DO NOTHING',
        [for (final field in layout.fields) row[field]],
      );
}
