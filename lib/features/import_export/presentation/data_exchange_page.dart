import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/import_export/application/data_exchange.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DataExchangePage extends ConsumerStatefulWidget {
  const DataExchangePage({super.key});

  @override
  ConsumerState<DataExchangePage> createState() => _DataExchangeState();
}

class _DataExchangeState extends ConsumerState<DataExchangePage> {
  ImportSheet? _sheet;
  Map<ImportField, int> _columns = {};
  ImportChoice? _choice;
  ImportPreview? _preview;
  bool _includeSuspected = false;
  bool _busy = false;
  String? _message;
  int _limit = 30;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final catalog = ledgerCatalogProvider(strings.localeName);
    return LedgerScroll(
      heading: PageHeading(
        title: strings.transferCsv,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        Text(strings.importFormats),
        const SizedBox(height: LedgerSpace.sm),
        LedgerStatus(
          _busy ? strings.pleaseWait : _message,
          style: LedgerType.body(context.tones.accent),
        ),
        LedgerResult(
          value: ref.watch(catalog),
          retry: () => ref.invalidate(catalog),
          builder: (catalog) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerButton(
                label: strings.pickImport,
                primary: true,
                onPressed: _busy ? null : () => _choose(catalog),
              ),
              const SizedBox(height: LedgerSpace.xs),
              LedgerButton(
                label: strings.exportCsv,
                onPressed: _busy ? null : () => _export(catalog),
              ),
              LedgerSection(
                child: switch (_sheet) {
                  final sheet? => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeading(switch (sheet.source) {
                        SheetSource.wechat => strings.sourceWechat,
                        SheetSource.alipay => strings.sourceAlipay,
                        SheetSource.csv => strings.sourceCsv,
                      }),
                      if (_choice case final choice?)
                        ..._settings(context, catalog, sheet, choice),
                      LedgerButton(
                        label: strings.previewImport,
                        onPressed: _busy || _choice == null
                            ? null
                            : () => _prepare(catalog, sheet),
                      ),
                    ],
                  ),
                  null => null,
                },
              ),
              LedgerSection(
                child: switch (_preview) {
                  final preview? when preview.bookId == catalog.book.id =>
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _previewRows(context, catalog, preview),
                    ),
                  _ => null,
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _settings(
    BuildContext context,
    LedgerCatalog catalog,
    ImportSheet sheet,
    ImportChoice choice,
  ) {
    final strings = context.strings;
    final wallets = _wallets(catalog);
    final categories = _categories(catalog);
    return [
      if (sheet.source == SheetSource.csv)
        for (final field in ImportField.values)
          Padding(
            padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
            child: LedgerButton(
              label:
                  '${_fieldLabel(strings, field)} · ${_columns[field] == null ? strings.mapNone : sheet.header[_columns[field]!]}',
              onPressed: _busy
                  ? null
                  : () async {
                      final column = await selectLedgerOption(
                        context,
                        _fieldLabel(strings, field),
                        [
                          (-1, strings.mapNone),
                          for (final (index, name) in sheet.header.indexed)
                            (index, '${index + 1} · $name'),
                        ],
                      );
                      if (!mounted || column == null) return;
                      setState(() {
                        if (column < 0) {
                          _columns.remove(field);
                        } else {
                          _columns[field] = column;
                        }
                        _preview = null;
                      });
                    },
            ),
          ),
      for (final (label, selected, options, change)
          in <
            (
              String,
              String,
              Iterable<(String, String)>,
              ImportChoice Function(String),
            )
          >[
            (
              strings.defaultWallet,
              catalog.accounts
                      .where((wallet) => wallet.id == choice.account)
                      .firstOrNull
                      ?.name ??
                  strings.mapNone,
              wallets.map((wallet) => (wallet.account.id, wallet.account.name)),
              (id) =>
                  (account: id, expense: choice.expense, income: choice.income),
            ),
            (
              strings.defaultExpense,
              catalog.categories[choice.expense]?.name ?? strings.mapNone,
              categories
                  .where((item) => item.category.kind == CategoryKind.expense)
                  .map((item) => (item.category.id, item.category.name)),
              (id) =>
                  (account: choice.account, expense: id, income: choice.income),
            ),
            (
              strings.defaultIncome,
              catalog.categories[choice.income]?.name ?? strings.mapNone,
              categories
                  .where((item) => item.category.kind == CategoryKind.income)
                  .map((item) => (item.category.id, item.category.name)),
              (id) => (
                account: choice.account,
                expense: choice.expense,
                income: id,
              ),
            ),
          ])
        Padding(
          padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
          child: LedgerButton(
            label: '$label · $selected',
            onPressed: _busy || options.isEmpty
                ? null
                : () async {
                    final value = await selectLedgerOption(
                      context,
                      label,
                      options,
                    );
                    if (mounted && value != null) {
                      setState(() {
                        _choice = change(value);
                        _preview = null;
                      });
                    }
                  },
          ),
        ),
    ];
  }

  List<Widget> _previewRows(
    BuildContext context,
    LedgerCatalog catalog,
    ImportPreview preview,
  ) {
    final strings = context.strings;
    final valid = preview.candidates
        .where((item) => !item.suspected || _includeSuspected)
        .length;
    return [
      SectionHeading(strings.previewImport),
      Text(
        '${strings.importValidCount(valid)} · ${strings.importIssueCount(preview.issues.length)}',
      ),
      if (preview.candidates.any((item) => item.suspected))
        LedgerCheckbox(
          strings.includeSuspect,
          value: _includeSuspected,
          onChanged: (include) {
            if (!_busy) setState(() => _includeSuspected = include);
          },
        ),
      for (final item in preview.candidates.take(_limit))
        DetailValue(
          strings.importRow(item.line.row),
          '${ledgerDate(item.line.date)} · ${ledgerKind(strings, item.line.kind)} · '
          '${visibleLedgerMoney(context, item.line.money.currency, BigInt.from(item.line.money.minor), strings.localeName)}'
          ' · ${catalog.walletProfiles[item.account]?.account.name ?? ''}'
          ' · ${catalog.categories[item.category]?.name ?? ''}'
          '${item.line.memo.isEmpty ? '' : ' · ${item.line.memo}'}',
          monetary: true,
        ),
      for (final issue in preview.issues.entries.take(_limit))
        DetailValue(
          strings.importRow(issue.key),
          _issueLabel(strings, issue.value),
        ),
      if (_limit < preview.candidates.length || _limit < preview.issues.length)
        LedgerButton(
          label: strings.nextPage,
          onPressed: () => setState(() => _limit += 30),
        ),
      if (preview.issues.isNotEmpty)
        LedgerButton(
          label: strings.downloadImportErrors,
          onPressed: _busy ? null : () => _errors(preview),
        ),
      if (preview.candidates.isNotEmpty) ...[
        const SizedBox(height: LedgerSpace.sm),
        LedgerButton(
          label: strings.confirmImport,
          primary: true,
          onPressed: _busy || valid == 0 ? null : () => _commit(preview, valid),
        ),
      ],
    ];
  }

  List<WalletProfile> _wallets(LedgerCatalog catalog) => catalog
      .walletProfiles
      .values
      .where(
        (item) =>
            !item.archived && item.account.currency == catalog.book.currency,
      )
      .toList();

  List<CategoryProfile> _categories(LedgerCatalog catalog) =>
      catalog.categoryProfiles.values.where((item) {
        final parent = catalog.categoryProfiles[item.parentId];
        return !item.archived &&
            !item.hidden &&
            parent?.archived != true &&
            parent?.hidden != true;
      }).toList();

  Future<void> _choose(LedgerCatalog catalog) => _action(() async {
    final sheet = await chooseImportSheet();
    if (sheet == null || !mounted) return;
    final preferred = switch (sheet.source) {
      SheetSource.wechat => WalletType.wechat,
      SheetSource.alipay => WalletType.alipay,
      SheetSource.csv => WalletType.cash,
    };
    final wallets = _wallets(catalog);
    final wallet =
        wallets.where((item) => item.type == preferred).firstOrNull ??
        wallets.firstOrNull;
    final categories = _categories(catalog);
    String fallback(CategoryKind kind) =>
        categories
            .where((item) => item.category.kind == kind)
            .firstOrNull
            ?.category
            .id ??
        '';
    setState(() {
      _sheet = sheet;
      _columns = suggestedMapping(sheet);
      _choice = (
        account: wallet?.account.id ?? '',
        expense: fallback(CategoryKind.expense),
        income: fallback(CategoryKind.income),
      );
      _preview = null;
      _includeSuspected = false;
      _limit = 30;
    });
  });

  Future<void> _prepare(LedgerCatalog catalog, ImportSheet sheet) =>
      _action(() async {
        final preview = await prepareExchange(
          ref.read(ledgerRepositoryProvider),
          catalog.book.id,
          catalog.book.currency,
          sheet,
          {..._columns},
          _choice!,
        );
        if (mounted) {
          setState(() {
            _preview = preview;
            _limit = 30;
          });
        }
      });

  Future<void> _commit(ImportPreview preview, int count) => _action(() async {
    final strings = context.strings;
    if (!await confirmLedgerAction(
          context,
          strings.importValidCount(count),
          strings.confirmImport,
        ) ||
        !mounted) {
      return;
    }
    final result = await ref
        .read(ledgerRepositoryProvider)
        .commitImport(preview, includeSuspected: _includeSuspected);
    if (!mounted) return;
    ref.read(ledgerRevisionProvider.notifier).changed();
    setState(() {
      _message = strings.importDone(result.imported);
      _sheet = null;
      _choice = null;
      _columns = {};
      _preview = preview.issues.isEmpty
          ? null
          : (bookId: preview.bookId, candidates: [], issues: preview.issues);
    });
  });

  Future<void> _errors(ImportPreview preview) => _action(() async {
    final strings = context.strings;
    final directory = await ref.read(privateDataDirectoryProvider.future);
    final saved = await saveCsvFile(directory, [
      ['row', 'reason'],
      for (final item in preview.issues.entries)
        [item.key.toString(), _issueLabel(strings, item.value)],
    ], 'accounting-import-issues.csv');
    if (saved && mounted) setState(() => _message = strings.fileSaved);
  }, savingFile: true);

  Future<void> _export(LedgerCatalog catalog) => _action(() async {
    final strings = context.strings;
    if (!await confirmLedgerAction(
          context,
          strings.exportPlainHint,
          strings.exportCsv,
        ) ||
        !mounted) {
      return;
    }
    final repo = ref.read(ledgerRepositoryProvider);
    final directory = await ref.read(privateDataDirectoryProvider.future);
    final saved = await saveCsvFile(
      directory,
      await repo.csvExportRows(catalog.book.id),
      'accounting.csv',
    );
    if (saved && mounted) setState(() => _message = strings.fileSaved);
  }, savingFile: true);

  Future<void> _action(
    Future<void> Function() operation, {
    bool savingFile = false,
  }) async {
    if (_busy) return;
    final strings = context.strings;
    final error = savingFile ? strings.fileSaveFailure : strings.importFailure;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await operation();
    } catch (_) {
      if (mounted) setState(() => _message = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

String _fieldLabel(AppLocalizations strings, ImportField field) =>
    switch (field) {
      ImportField.date => strings.dateColumn,
      ImportField.amount => strings.amountColumn,
      ImportField.kind => strings.kindColumn,
      ImportField.memo => strings.memoColumn,
      ImportField.id => strings.idColumn,
      ImportField.account => strings.accountColumn,
      ImportField.category => strings.categoryColumn,
      ImportField.currency => strings.currencyColumn,
    };

String _issueLabel(AppLocalizations strings, ImportIssue issue) =>
    switch (issue) {
      ImportIssue.missing => strings.issueMissing,
      ImportIssue.invalidDate => strings.issueDate,
      ImportIssue.invalidAmount => strings.issueAmount,
      ImportIssue.unsupportedKind => strings.issueKind,
      ImportIssue.otherCurrency => strings.issueCurrency,
      ImportIssue.paymentStatus => strings.issuePayment,
      ImportIssue.duplicate => strings.issueDuplicate,
      ImportIssue.suspected => strings.issueSuspected,
    };
