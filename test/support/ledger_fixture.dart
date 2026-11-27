import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

final class LedgerFixture {
  const LedgerFixture(
    this.repo,
    this.book,
    this.cash,
    this.card,
    this.food,
    this.travel,
    this.salary,
  );

  final DriftLedgerRepository repo;
  final Book book;
  final Account cash;
  final Account card;
  final Category food;
  final Category travel;
  final Category salary;

  static final cny = Currency('CNY', 2);
  static final at = DateTime.utc(2026, 11, 27, 12);

  static Future<LedgerFixture> create(LedgerDatabase database) async {
    final repo = DriftLedgerRepository(database, clock: () => at);
    final book = await repo.createBook('Synthetic QA ledger', cny);
    final cash = await repo.createAccount(
      bookId: book.id,
      name: 'QA cash',
      currency: cny,
      kind: AccountKind.asset,
    );
    final card = await repo.createAccount(
      bookId: book.id,
      name: 'QA card',
      currency: cny,
      kind: AccountKind.liability,
    );
    final food = await repo.createCategory(
      bookId: book.id,
      name: 'QA food',
      kind: CategoryKind.expense,
    );
    final travel = await repo.createCategory(
      bookId: book.id,
      name: 'QA travel',
      kind: CategoryKind.expense,
    );
    final salary = await repo.createCategory(
      bookId: book.id,
      name: 'QA salary',
      kind: CategoryKind.income,
    );
    return LedgerFixture(repo, book, cash, card, food, travel, salary);
  }

  static AccountAmount amount(
    Account account,
    int minor, {
    ExchangeRate? rate,
  }) => AccountAmount(account.id, Money(account.currency, minor), rate: rate);

  static Allocation split(Category category, int minor) =>
      (categoryId: category.id, minor: minor);

  CashFlow expense(int minor, {Account? account}) =>
      CashFlow.expense(amount(account ?? cash, minor), [split(food, minor)]);

  Future<LedgerTransaction> post(
    LedgerDraft draft, {
    SourceReference? source,
    DateTime? occurredAt,
  }) => repo.post(
    bookId: book.id,
    draft: draft,
    occurredAt: occurredAt ?? at,
    source: source,
  );
}
