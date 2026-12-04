import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/import_export/application/data_exchange.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DataExchangePage extends ConsumerStatefulWidget {
  const DataExchangePage({super.key});

  @override
  ConsumerState<DataExchangePage> createState() => _DataExchangeState();
}

class _DataExchangeState extends ConsumerState<DataExchangePage> {
  ImportDocument? _document;
  String? _targetBook;
  ImportSheet? _sheet;
  Map<ImportField, int> _columns = {};
  ImportChoice? _choice;
  ImportPreview? _preview;
  final _corrections = <int, Map<ImportField, String>>{};
  final _decisions = <int, ImportDecision>{};
  ImportStrategy _strategy = ImportStrategy.review;
  ImportIssue? _filter;
  bool _normalOnly = false;
  bool _mapping = false;
  bool _createMissing = false;
  bool _busy = false;
  bool _committing = false;
  bool _canceled = false;
  (int, int)? _progress;
  String? _message;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final catalog = _targetBook == null
        ? ledgerCatalogProvider(strings.localeName)
        : catalogForBookProvider(_targetBook!);
    final content = LedgerScroll(
      heading: PageHeading(
        title: strings.transferCsv,
        onBack: _committing ? null : () => ledgerBack(context),
      ),
      footer: _preview == null ? null : _footer(_preview!),
      children: [
        Text(strings.importFormats),
        const SizedBox(height: LedgerSpace.sm),
        LedgerStatus(
          _progress == null
              ? (_busy ? strings.pleaseWait : _message)
              : '${_progress!.$1}/${_progress!.$2}',
        ),
        LedgerSection(
          child: switch (_progress) {
            (final done, final total) when total > 0 => LedgerProgress(
              fraction: done / total,
              label: strings.confirmImport,
              value: '$done/$total',
              track: context.tones.line,
              fill: context.tones.accent,
            ),
            _ => null,
          },
        ),
        LedgerResult(
          value: ref.watch(catalog),
          retry: () => ref.invalidate(catalog),
          builder: (value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerButton(
                label: strings.pickImport,
                primary: true,
                onPressed: _busy ? null : () => _choose(value),
              ),
              const SizedBox(height: LedgerSpace.xs),
              LedgerButton(
                label: strings.importExportFormat,
                onPressed: _busy ? null : () => _export(value),
              ),
              if (_sheet case final sheet?) ...[
                _option(
                  strings.importBook,
                  value.book.name,
                  () => _switchBook(value),
                ),
                SectionHeading(switch (sheet.source) {
                  SheetSource.wechat => strings.sourceWechat,
                  SheetSource.alipay => strings.sourceAlipay,
                  SheetSource.csv => strings.sourceCsv,
                }),
                Text(
                  [
                    _document!.name,
                    strings.importFileStats(
                      sheet.lines.length,
                      _document!.bytes,
                    ),
                  ].whereType<String>().join(' · '),
                ),
                if (_document!.sheets.length > 1)
                  _option(
                    strings.importWorksheet,
                    '${_document!.sheets.indexOf(sheet) + 1}/${_document!.sheets.length}',
                    () => _switchSheet(value),
                  ),
                _option(
                  strings.importMapping,
                  null,
                  () => setState(() => _mapping = !_mapping),
                  expanded: _mapping,
                ),
                LedgerSection(
                  child: _mapping
                      ? Column(
                          children: [
                            for (final field in ImportField.values)
                              _option(
                                _fieldLabel(strings, field),
                                _columns[field] == null
                                    ? strings.mapNone
                                    : sheet.header[_columns[field]!],
                                () => _map(field, sheet),
                              ),
                            ..._defaults(value),
                          ],
                        )
                      : null,
                ),
                if (!sheet.header.contains('accounting_csv_v1') &&
                    sheet.source == SheetSource.csv &&
                    sheet.header.indexed.any(
                      (item) =>
                          item.$2.isNotEmpty &&
                          !_columns.containsValue(item.$1),
                    ))
                  LedgerStatus(strings.importUnmapped),
                LedgerCheckbox(
                  strings.importCreateMissing,
                  value: _createMissing,
                  onChanged: (enabled) {
                    if (!_busy) setState(() => _createMissing = enabled);
                  },
                ),
                LedgerButton(
                  label: strings.previewImport,
                  onPressed: _busy || !_mapped
                      ? null
                      : () => _action(() => _prepare(value)),
                ),
              ],
              LedgerSection(
                child: _preview == null
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _rows(value, _preview!),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
    return PopScope(canPop: !_committing, child: content);
  }

  Widget _option(
    String title,
    String? subtitle,
    VoidCallback action, {
    bool? expanded,
    Key? key,
  }) => LedgerOption(
    key: key,
    title: title,
    subtitle: subtitle,
    glyph: LedgerGlyphs.edit,
    compact: true,
    expanded: expanded,
    onPressed: _busy ? null : action,
  );

  bool get _mapped => [
    ImportField.date,
    ImportField.amount,
    ImportField.kind,
  ].every(_columns.containsKey);

  Future<void> _choose(LedgerCatalog catalog) => _action(() async {
    final document = await chooseImportSheet();
    if (!mounted || document == null) return;
    _document = document;
    await _selectSheet(catalog, document.sheets.first);
  });

  Future<void> _switchBook(LedgerCatalog current) => _action(() async {
    final repo = ref.read(ledgerRepositoryProvider);
    final books = await repo.bookProfiles();
    if (!mounted) return;
    final selected = await selectLedgerOption(
      context,
      context.strings.importBook,
      [for (final profile in books) (profile.book.id, profile.book.name)],
      isSelected: (id) => id == current.book.id,
    );
    if (selected == null || selected == current.book.id || !mounted) return;
    final catalog = await repo.catalogForBook(selected);
    if (!mounted) return;
    setState(() => _targetBook = selected);
    await _selectSheet(catalog, _sheet!);
  });

  Future<void> _switchSheet(LedgerCatalog catalog) async {
    final sheets = _document!.sheets;
    final index = await selectLedgerOption(
      context,
      context.strings.importWorksheet,
      [
        for (final (index, sheet) in sheets.indexed)
          (
            index,
            '${index + 1} · ${context.strings.importValidCount(sheet.lines.length)}',
          ),
      ],
    );
    if (mounted && index != null) {
      await _action(() => _selectSheet(catalog, sheets[index]));
    }
  }

  Future<void> _selectSheet(LedgerCatalog catalog, ImportSheet sheet) async {
    final walletType = switch (sheet.source) {
      SheetSource.wechat => WalletType.wechat,
      SheetSource.alipay => WalletType.alipay,
      SheetSource.csv => WalletType.cash,
    };
    final wallets = _wallets(catalog);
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
        account:
            (wallets.where((item) => item.type == walletType).firstOrNull ??
                    wallets.firstOrNull)
                ?.account
                .id ??
            '',
        expense: fallback(CategoryKind.expense),
        income: fallback(CategoryKind.income),
      );
      _mapping = !_mapped;
      _preview = null;
      _strategy = ImportStrategy.review;
      _createMissing = false;
      _corrections.clear();
      _decisions.clear();
      _resetFilter();
    });
    if (_mapped) await _prepare(catalog);
  }

  void _resetFilter() {
    _page = 0;
    _filter = null;
    _normalOnly = false;
  }

  Future<void> _map(ImportField field, ImportSheet sheet) async {
    final strings = context.strings;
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
      _decisions.clear();
    });
  }

  Iterable<Widget> _defaults(LedgerCatalog catalog) sync* {
    final strings = context.strings;
    final choice = _choice!;
    final categories = _categories(catalog);
    for (final (label, selected, options, apply)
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
            catalog.walletProfiles[choice.account]?.account.name ??
                strings.mapNone,
            _wallets(catalog)
                .map((item) => (item.account.id, item.account.name)),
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
            (id) =>
                (account: choice.account, expense: choice.expense, income: id),
          ),
        ]) {
      yield _option(label, selected, () async {
        final id = await selectLedgerOption(context, label, options);
        if (mounted && id != null) {
          setState(() {
            _choice = apply(id);
            _preview = null;
          });
        }
      });
    }
  }

  List<Widget> _rows(LedgerCatalog catalog, ImportPreview preview) {
    final strings = context.strings;
    final items = {for (final item in preview.candidates) item.line.row: item};
    final rows =
        {...items.keys, ...preview.issues.keys}
            .where(
              (row) => _normalOnly
                  ? preview.issues[row] == null
                  : _filter == null || _filter == preview.issues[row],
            )
            .toList()
          ..sort();
    final pages = (rows.length + 29) ~/ 30;
    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    return [
      SectionHeading(strings.previewImport),
      _option(
        strings.filtersLabel,
        _normalOnly
            ? strings.importNormal
            : _filter == null
            ? strings.importAll
            : _issueLabel(strings, _filter!),
        () async {
          final value = await selectLedgerOption(
            context,
            strings.filtersLabel,
            [
              (-2, strings.importAll),
              (-1, strings.importNormal),
              for (final issue in preview.issues.values.toSet())
                (issue.index, _issueLabel(strings, issue)),
            ],
          );
          if (mounted && value != null) {
            setState(() {
              _normalOnly = value == -1;
              _filter = value < 0 ? null : ImportIssue.values[value];
              _page = 0;
            });
          }
        },
      ),
      if (preview.candidates.any((item) => item.suspected))
        _option(
          strings.importConflictPolicy,
          _strategyLabel(strings, _strategy),
          () async {
            final selected = await _pickStrategy();
            if (mounted && selected != null) {
              setState(() => _strategy = selected);
            }
          },
        ),
      for (final row in rows.skip(page * 30).take(30))
        _option(
          items[row] == null
              ? strings.importRow(row)
              : _summary(catalog, items[row]!),
          [
            if (preview.issues[row] case final issue?)
              _issueLabel(strings, issue),
            if (items[row]?.line.memo case final note? when note.isNotEmpty)
              note,
          ].join(' · '),
          () => _review(catalog, row, items[row]),
          key: ValueKey(row),
        ),
      if (page > 0)
        LedgerButton(
          label: strings.previousPage,
          onPressed: _busy ? null : () => setState(() => _page = page - 1),
        ),
      if (page + 1 < pages)
        LedgerButton(
          label: strings.nextPage,
          onPressed: _busy ? null : () => setState(() => _page = page + 1),
        ),
      if (preview.issues.isNotEmpty)
        LedgerButton(
          label: strings.downloadImportErrors,
          onPressed: _busy ? null : () => _errors(preview),
        ),
    ];
  }

  String _summary(LedgerCatalog catalog, ImportCandidate item) {
    final strings = context.strings;
    final line = item.line;
    return [
      ledgerDate(line.date),
      ledgerKind(strings, line.kind),
      visibleLedgerMoney(
        context,
        line.money.currency,
        BigInt.from(line.money.minor),
        strings.localeName,
      ),
      line.account ?? catalog.walletProfiles[item.account]?.account.name,
      [line.category, line.subcategory].whereType<String>().join(' / '),
    ].whereType<String>().where((value) => value.isNotEmpty).join(' · ');
  }

  Future<ImportStrategy?> _pickStrategy() =>
      selectLedgerOption(context, context.strings.importConflictPolicy, [
        for (final choice in ImportStrategy.values)
          (choice, _strategyLabel(context.strings, choice)),
      ]);

  Widget _footer(ImportPreview preview) {
    final strings = context.strings;
    final ids = preview.candidates.map((item) => item.line.row).toSet();
    var add = 0, overwrite = 0, skip = 0;
    var review = preview.issues.keys.where((row) => !ids.contains(row)).length;
    for (final item in preview.candidates) {
      if (!item.suspected) {
        if (item.missingCatalog && !_createMissing) {
          review++;
        } else {
          add++;
        }
        continue;
      }
      final decision = _decisions[item.line.row];
      switch (decision?.strategy ?? _strategy) {
        case ImportStrategy.keepBoth:
          add++;
        case ImportStrategy.skip:
          skip++;
        case ImportStrategy.review:
          review++;
        case ImportStrategy.overwrite:
          if (decision?.target != null || item.matches.length == 1) {
            overwrite++;
          } else {
            review++;
          }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LedgerStatus(strings.importPlan(add, overwrite, skip, review)),
        LedgerButton(
          label: _committing ? strings.cancel : strings.confirmImport,
          primary: true,
          onPressed: _committing
              ? (_canceled ? null : () => setState(() => _canceled = true))
              : (_busy || add + overwrite == 0
                    ? null
                    : () => _commit(preview, add + overwrite)),
        ),
      ],
    );
  }

  Future<void> _review(
    LedgerCatalog catalog,
    int row,
    ImportCandidate? item,
  ) async {
    final strings = context.strings;
    final sheet = _sheet!;
    final values = sheet.lines.firstWhere((line) => line.row == row).cells;
    final action = await showLedgerDialog<String>(
      context,
      title: strings.importRow(row),
      body: (dialog) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item != null) Text(_summary(catalog, item)),
          if (_preview?.issues[row] case final issue?)
            Text(_issueLabel(strings, issue)),
          for (final old in (item?.matches ?? const <ImportMatch>[]).take(
            12,
          )) ...[
            const LedgerRule(),
            Text(old.deleted ? strings.issueDeleted : strings.importExisting),
            for (final (label, text, changed) in [
              (
                strings.dateColumn,
                ledgerDate(old.date),
                old.date != item?.line.date,
              ),
              (
                strings.amountColumn,
                item == null
                    ? ''
                    : visibleLedgerMoney(
                        context,
                        item.line.money.currency,
                        BigInt.from(old.minor),
                        strings.localeName,
                      ),
                old.minor != item?.line.money.minor,
              ),
              (
                strings.accountColumn,
                old.account,
                old.account != item?.line.account,
              ),
              (
                strings.categoryColumn,
                old.category,
                old.category != (item?.line.subcategory ?? item?.line.category),
              ),
              (strings.memoColumn, old.memo, old.memo != item?.line.memo),
            ])
              Text(
                '$label · $text',
                style: LedgerType.body(
                  changed ? dialog.tones.accent : dialog.tones.muted,
                ),
              ),
          ],
          for (final (index, name) in sheet.header.indexed)
            if (index < values.length && values[index].isNotEmpty)
              DetailValue(name, values[index], monetary: true),
          if (item?.suspected == true)
            LedgerButton(
              label: strings.importConflictPolicy,
              primary: true,
              onPressed: () => Navigator.of(dialog).pop('strategy'),
            ),
          LedgerButton(
            label: strings.editEntry,
            onPressed: () => Navigator.of(dialog).pop('edit'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'strategy' && item != null) {
      final strategy = await _pickStrategy();
      if (!mounted || strategy == null) return;
      String? target;
      if (strategy == ImportStrategy.overwrite && item.matches.length != 1) {
        target = await selectLedgerOption(context, strings.importOverwrite, [
          for (final old in item.matches)
            (
              old.id,
              '${ledgerDate(old.date)} · ${old.account} · ${old.memo} · ${old.id.substring(0, 8)}',
            ),
        ]);
        if (!mounted || target == null) return;
      }
      setState(() => _decisions[row] = (strategy: strategy, target: target));
    } else if (action == 'edit') {
      final edited = {...?_corrections[row]};
      final done = await showLedgerDialog<bool>(
        context,
        title: strings.importRow(row),
        body: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.importCorrectHint),
            StatefulBuilder(
              builder: (dialog, update) => LedgerOption(
                title: strings.dateColumn,
                subtitle: edited[ImportField.date],
                compact: true,
                glyph: LedgerGlyphs.calendar,
                onPressed: () async {
                  final picked = await pickLedgerDateTime(
                    dialog,
                    item?.line.date.toLocal() ?? DateTime.now(),
                  );
                  if (dialog.mounted && picked != null) {
                    update(
                      () => edited[ImportField.date] = picked
                          .toUtc()
                          .toIso8601String(),
                    );
                  }
                },
              ),
            ),
            for (final field in ImportField.values.where(
              (field) =>
                  field != ImportField.id && field != ImportField.original,
            ))
              LedgerTextField(
                label: _fieldLabel(strings, field),
                initial:
                    edited[field] ??
                    switch (_columns[field]) {
                      final int column when column < values.length =>
                        values[column],
                      _ => '',
                    },
                onChanged: (value) => edited[field] = value,
              ),
            StatefulBuilder(
              builder: (dialog, update) => LedgerOption(
                title: strings.importOriginal,
                subtitle:
                    (edited[ImportField.original] ?? item?.line.originalId) ==
                        null
                    ? strings.mapNone
                    : strings.importExisting,
                glyph: LedgerGlyphs.book,
                compact: true,
                onPressed: () async {
                  final repo = ref.read(ledgerRepositoryProvider);
                  final entries = await repo.list(catalog.book.id, limit: 100);
                  if (!dialog.mounted) return;
                  final selected = await selectLedgerOption(
                    dialog,
                    strings.importOriginal,
                    [
                      ('', strings.mapNone),
                      for (final entry in entries.where(
                        (item) => item.kind == TransactionKind.expense,
                      ))
                        (
                          entry.cursor.id,
                          [
                            ledgerDate(entry.cursor.occurredAt),
                            entry.memo,
                          ].whereType<String>().join(' · '),
                        ),
                    ],
                  );
                  if (dialog.mounted && selected != null) {
                    update(() => edited[ImportField.original] = selected);
                  }
                },
              ),
            ),
            LedgerButton(
              label: strings.previewImport,
              primary: true,
              onPressed: () => Navigator.of(dialog).pop(true),
            ),
          ],
        ),
      );
      if (!mounted || done != true) return;
      _corrections[row] = edited;
      _decisions.remove(row);
      await _action(() => _prepare(catalog));
    }
  }

  Future<void> _prepare(LedgerCatalog catalog) async {
    final preview = await prepareExchange(
      ref.read(ledgerRepositoryProvider),
      catalog.book.id,
      catalog.book.currency,
      _sheet!,
      {..._columns},
      _choice!,
      corrections: _corrections,
    );
    if (mounted) {
      setState(() {
        _preview = preview;
        _resetFilter();
      });
    }
  }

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
    setState(() {
      _committing = true;
      _canceled = false;
    });
    try {
      final result = await ref
          .read(ledgerRepositoryProvider)
          .commitImport(
            preview,
            strategy: _strategy,
            decisions: _decisions,
            createMissing: _createMissing,
            canceled: () => _canceled || !mounted,
            progress: (done, total) {
              if (mounted) setState(() => _progress = (done, total));
            },
          );
      if (!mounted) return;
      ref.read(ledgerRevisionProvider.notifier).changed();
      final ids = preview.candidates.map((item) => item.line.row).toSet();
      final remaining = {
        for (final issue in preview.issues.entries)
          if (!ids.contains(issue.key)) issue.key: issue.value,
        for (final row in result.failures.keys) row: ImportIssue.missing,
        for (final item in preview.candidates)
          if (item.suspected &&
              (_decisions[item.line.row]?.strategy ?? _strategy) ==
                  ImportStrategy.review)
            item.line.row: preview.issues[item.line.row]!,
      };
      setState(() {
        _preview = remaining.isEmpty
            ? null
            : (
                bookId: preview.bookId,
                choice: preview.choice,
                candidates: preview.candidates
                    .where((item) => remaining.containsKey(item.line.row))
                    .toList(),
                issues: remaining,
              );
        _message = strings.importPlan(
          result.imported,
          result.overwritten,
          result.duplicates,
          remaining.length,
        );
      });
    } on ImportCanceled {
      if (mounted) setState(() => _message = strings.importCanceled);
    } finally {
      if (mounted) {
        setState(() {
          _committing = false;
          _progress = null;
        });
      }
    }
  });

  Future<void> _errors(ImportPreview preview) => _action(() async {
    final strings = context.strings;
    final directory = await ref.read(privateDataDirectoryProvider.future);
    final saved = await saveCsvFile(directory, [
      [strings.importReportRow, strings.importReportReason],
      for (final item in preview.issues.entries)
        [item.key.toString(), _issueLabel(strings, item.value)],
    ], 'accounting-import-issues.csv');
    if (saved && mounted) setState(() => _message = strings.fileSaved);
  }, savingFile: true);

  Future<void> _export(LedgerCatalog catalog) => _action(() async {
    final strings = context.strings;
    final repo = ref.read(ledgerRepositoryProvider);
    final books = await repo.bookProfiles();
    if (!mounted) return;
    var source = catalog;
    DateRange? range;
    String? account;
    String? category;
    TransactionKind? kind;
    final xlsx = await showLedgerDialog<bool>(
      context,
      title: strings.importExportFormat,
      body: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          Widget filter(String title, String subtitle, VoidCallback choose) =>
              LedgerOption(
                title: title,
                subtitle: subtitle,
                glyph: LedgerGlyphs.book,
                compact: true,
                onPressed: choose,
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.exportPlainHint),
              filter(strings.importBook, source.book.name, () async {
                final id = await selectLedgerOption(
                  dialog,
                  strings.importBook,
                  books.map((profile) => (profile.book.id, profile.book.name)),
                );
                if (id == null || !dialog.mounted) return;
                final value = await repo.catalogForBook(id);
                if (dialog.mounted) {
                  update(() {
                    source = value;
                    account = null;
                    category = null;
                  });
                }
              }),
              filter(
                strings.customRange,
                range == null
                    ? strings.importAny
                    : '${ledgerDate(range!.start)} · ${ledgerDate(range!.end.subtract(const Duration(milliseconds: 1)))}',
                () async {
                  final value = await pickLedgerRange(dialog, initial: range);
                  if (dialog.mounted && value != null) {
                    update(() => range = value);
                  }
                },
              ),
              if (range != null)
                LedgerButton(
                  label: strings.importAny,
                  onPressed: () => update(() => range = null),
                ),
              filter(
                strings.accountColumn,
                source.walletProfiles[account]?.account.name ??
                    strings.importAny,
                () async {
                  final selected = await selectLedgerOption(
                    dialog,
                    strings.accountColumn,
                    [
                      ('', strings.importAny),
                      for (final item in source.walletProfiles.values)
                        (item.account.id, item.account.name),
                    ],
                  );
                  if (dialog.mounted && selected != null) {
                    update(() => account = selected.isEmpty ? null : selected);
                  }
                },
              ),
              filter(
                strings.categoryColumn,
                source.categories[category]?.name ?? strings.importAny,
                () async {
                  final selected = await selectLedgerOption(
                    dialog,
                    strings.categoryColumn,
                    [
                      ('', strings.importAny),
                      for (final item in source.categories.values)
                        (item.id, item.name),
                    ],
                  );
                  if (dialog.mounted && selected != null) {
                    update(() => category = selected.isEmpty ? null : selected);
                  }
                },
              ),
              filter(
                strings.kindColumn,
                kind == null ? strings.importAny : ledgerKind(strings, kind!),
                () async {
                  final selected = await selectLedgerOption(
                    dialog,
                    strings.kindColumn,
                    [
                      (-1, strings.importAny),
                      for (final item in TransactionKind.values)
                        (item.index, ledgerKind(strings, item)),
                    ],
                  );
                  if (dialog.mounted && selected != null) {
                    update(
                      () => kind = selected < 0
                          ? null
                          : TransactionKind.values[selected],
                    );
                  }
                },
              ),
              Wrap(
                spacing: LedgerSpace.sm,
                children: [
                  LedgerButton(
                    label: 'CSV',
                    onPressed: () => Navigator.of(dialog).pop(false),
                  ),
                  LedgerButton(
                    label: 'XLSX',
                    primary: true,
                    onPressed: () => Navigator.of(dialog).pop(true),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (xlsx == null || !mounted) return;
    final directory = await ref.read(privateDataDirectoryProvider.future);
    final rows = await repo.csvExportRows(
      source.book.id,
      from: range?.start,
      until: range?.end,
      account: account,
      category: category,
      kind: kind,
    );
    final saved = xlsx
        ? await saveXlsxFile(directory, rows, 'accounting.xlsx')
        : await saveCsvFile(directory, rows, 'accounting.csv');
    if (saved && mounted) setState(() => _message = strings.fileSaved);
  }, savingFile: true);

  Future<void> _action(
    Future<void> Function() action, {
    bool savingFile = false,
  }) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (problem) {
      if (mounted) {
        setState(
          () => _message = switch (problem) {
            PlatformException(code: 'document_limit') => strings.importTooLarge,
            PlatformException(code: 'encoding_unavailable') =>
              strings.importEncoding,
            FormatException(message: 'Encrypted workbook') =>
              strings.importEncrypted,
            FormatException(
              message: 'Workbook too large' ||
                  'Too many worksheets' ||
                  'Too many rows' ||
                  'Too many columns',
            ) =>
              strings.importTooLarge,
            FormatException(
              message: 'Unsupported legacy workbook version' ||
                  'Unsupported bill format',
            ) =>
              strings.importUnsupported,
            _ => savingFile ? strings.fileSaveFailure : strings.importFailure,
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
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
      ImportField.subcategory => strings.importSubcategory,
      ImportField.tags => strings.importTags,
      ImportField.book => strings.importBook,
      ImportField.destination => strings.importDestination,
      ImportField.original => strings.importOriginal,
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
      ImportIssue.deleted => strings.issueDeleted,
      ImportIssue.suspected => strings.issueSuspected,
    };

String _strategyLabel(AppLocalizations strings, ImportStrategy strategy) =>
    switch (strategy) {
      ImportStrategy.review => strings.importReview,
      ImportStrategy.overwrite => strings.importOverwrite,
      ImportStrategy.skip => strings.importSkip,
      ImportStrategy.keepBoth => strings.importKeepBoth,
    };
