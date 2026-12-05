import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class CapturePage extends ConsumerStatefulWidget {
  const CapturePage({super.key, this.book});

  final String? book;

  @override
  ConsumerState<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends ConsumerState<CapturePage> {
  static const _pageSize = 30;
  bool _busy = false;
  bool _scanning = false;
  bool _cancelScan = false;
  bool _showManual = false;
  ({int done, int total})? _progress;
  int _limit = _pageSize;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final native = ref.watch(androidFeatureStateProvider).value;
    final provider = pendingCaptureProvider(_limit + 1);
    final pending = ref.watch(provider);
    final previous =
        pending.isLoading && !pending.hasValue && _limit > _pageSize
        ? ref.watch(pendingCaptureProvider(_limit - _pageSize + 1)).value
        : null;
    return LedgerScroll(
      heading: PageHeading(
        title: strings.captureTitle,
        onBack: () => ledgerBack(context),
      ),
      children: [
        Text(strings.captureHelp),
        const SizedBox(height: LedgerSpace.sm),
        LedgerStatus(
          native?.shareBusy == true
              ? strings.captureSharePreparing
              : native?.shareFailed == true
              ? strings.captureShareFailed
              : null,
        ),
        LedgerSection(
          child: native?.shared == true
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LedgerButton(
                      label: strings.captureShared,
                      primary: true,
                      onPressed: _busy || native!.shareBusy
                          ? null
                          : () => _scan(shared: true),
                    ),
                    const SizedBox(height: LedgerSpace.xs),
                    LedgerButton(
                      label: strings.captureRemoveShared,
                      danger: true,
                      onPressed: _busy ? null : _removeShared,
                    ),
                    const SizedBox(height: LedgerSpace.xs),
                  ],
                )
              : null,
        ),
        LedgerButton(
          label: strings.capturePick,
          primary: native?.shared != true,
          onPressed: _busy ? null : () => _scan(shared: false),
        ),
        LedgerStatus(
          _scanning
              ? '${strings.captureReading}${_progress == null ? '' : ' ${_progress!.done}/${_progress!.total}'}'
              : _message,
        ),
        LedgerSection(
          child: switch (_progress) {
            (:final done, :final total) when _scanning && total > 0 =>
              LedgerProgress(
                fraction: done / total,
                label: strings.captureReading,
                value: '$done/$total',
                track: context.tones.line,
                fill: context.tones.accent,
              ),
            _ => null,
          },
        ),
        if (_scanning && _progress != null)
          LedgerButton(
            label: strings.cancel,
            onPressed: _cancelScan
                ? null
                : () {
                    setState(() => _cancelScan = true);
                  },
          ),
        if (_showManual && !_scanning)
          LedgerButton(
            label: strings.captureManual,
            onPressed: () => context.push('/entry'),
          ),
        SectionHeading(strings.capturePending),
        LedgerResult(
          value: previous == null ? pending : AsyncData(previous),
          retry: () => ref.invalidate(provider),
          builder: (pending) {
            final ready = [
              for (final row in pending.take(_limit))
                if (row.candidate.source == CaptureSource.ocr &&
                    !row.similar &&
                    !row.uncertain &&
                    row.account != null &&
                    row.candidate.occurredAt != null &&
                    (row.candidate.kind == TransactionKind.expense ||
                        row.candidate.kind == TransactionKind.income) &&
                    row.candidate.minor != null)
                  row.candidate,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LedgerStatus(pending.isEmpty ? strings.captureNone : null),
                if (ready.length > 1)
                  LedgerButton(
                    label: strings.captureBatch,
                    onPressed: _busy ? null : () => _confirmBatch(ready),
                  ),
                for (final row in pending.take(_limit)) ...[
                  Row(
                    key: ValueKey(row.candidate.fingerprint),
                    children: [
                      Expanded(
                        child: LedgerOption(
                          title: [
                            row.merchant,
                            _description(context, row.candidate),
                          ].whereType<String>().join(' · '),
                          glyph: LedgerGlyphs.book,
                          subtitle: [
                            if (row.candidate.occurredAt case final date?)
                              ledgerDate(date)
                            else
                              [
                                strings.captureDateUnknown,
                                ?row.clock,
                              ].join(' · '),
                            ?row.account,
                            ?row.target,
                            if (row.uncertain) strings.captureNeedsReview,
                            if (row.similar) strings.captureSimilar,
                          ].join('\n'),
                          onPressed: _busy
                              ? null
                              : () => _review(row.candidate),
                        ),
                      ),
                      if (row.hasImage && !_busy)
                        LedgerIconButton(
                          glyph: LedgerGlyphs.book,
                          label: strings.captureImage,
                          onPressed: () =>
                              _viewImage(row.candidate.fingerprint),
                        ),
                      if (_busy)
                        const SizedBox.square(
                          dimension: LedgerSpace.controlHeight,
                        )
                      else
                        LedgerIconButton(
                          glyph: LedgerGlyphs.delete,
                          label: strings.captureDiscard,
                          onPressed: () => _discard(row.candidate),
                        ),
                    ],
                  ),
                  const LedgerRule(),
                ],
                if (previous != null || pending.length > _limit)
                  LedgerButton(
                    label: strings.nextPage,
                    onPressed: _busy || previous != null
                        ? null
                        : () => setState(() => _limit += _pageSize),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String _description(BuildContext context, CaptureCandidate item) {
    final strings = context.strings;
    final source = switch (item.source) {
      CaptureSource.ocr => strings.captureOcr,
      CaptureSource.wechat => strings.captureWechat,
      CaptureSource.alipay => strings.captureAlipay,
    };
    final amount = item.minor == null
        ? strings.captureUnknown
        : visibleLedgerMoney(
            context,
            captureCurrency,
            BigInt.from(item.minor!),
            strings.localeName,
          );
    return [
      source,
      if (item.kind case final kind?) ledgerKind(strings, kind),
      amount,
    ].join(' · ');
  }

  Future<void> _discard(CaptureCandidate item) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() => _busy = true);
    try {
      if (await confirmLedgerAction(
            context,
            strings.captureDiscardPrompt,
            strings.captureDiscard,
          ) &&
          mounted) {
        await ref.read(androidFeaturesProvider).dismiss(item.fingerprint);
      }
    } catch (_) {
      if (mounted) setState(() => _message = strings.androidActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmBatch(List<CaptureCandidate> rows) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() => _busy = true);
    try {
      final catalog = await ref.read(
        widget.book == null
            ? ledgerCatalogProvider(strings.localeName).future
            : catalogForBookProvider(widget.book!).future,
      );
      if (!mounted) return;
      final accounts = catalog.walletProfiles.values
          .where(
            (item) =>
                !item.archived && item.account.currency == captureCurrency,
          )
          .toList();
      if (accounts.isEmpty) {
        setState(() => _message = strings.issueMissing);
        return;
      }
      final account = await selectLedgerOption(context, strings.accountColumn, [
        for (final item in accounts) (item.account.id, item.account.name),
      ]);
      if (!mounted || account == null) return;
      final categories = <TransactionKind, String>{};
      final labels = <String>[];
      for (final kind in rows.map((row) => row.kind!).toSet()) {
        final flow = kind == TransactionKind.income
            ? CategoryKind.income
            : CategoryKind.expense;
        final choices = [
          for (final item in catalog.categoryProfiles.values)
            if (!item.archived &&
                !item.hidden &&
                item.category.kind == flow &&
                catalog.categoryProfiles[item.parentId]?.archived != true)
              (
                item.category.id,
                [
                  catalog.categories[item.parentId]?.name,
                  item.category.name,
                ].whereType<String>().join(' / '),
              ),
        ];
        if (choices.isEmpty) {
          setState(() => _message = strings.issueMissing);
          return;
        }
        final selected = await selectLedgerOption(
          context,
          ledgerKind(strings, kind),
          choices,
        );
        if (!mounted || selected == null) return;
        categories[kind] = selected;
        labels.add(choices.firstWhere((item) => item.$1 == selected).$2);
      }
      final wallet = accounts
          .firstWhere((item) => item.account.id == account)
          .account
          .name;
      if (!await confirmLedgerAction(
            context,
            '${strings.importValidCount(rows.length)}\n$wallet · ${labels.join(' / ')}',
            strings.captureBatch,
          ) ||
          !mounted) {
        return;
      }
      await ref
          .read(androidFeaturesProvider)
          .confirmBatch(
            book: catalog.book.id,
            account: account,
            categories: categories,
            rows: rows,
          );
      if (mounted) ref.read(ledgerRevisionProvider.notifier).changed();
    } on LedgerException {
      if (mounted) setState(() => _message = strings.androidActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewImage(String key) async {
    final image = await ref.read(captureInboxProvider).receiptImage(key);
    if (!mounted || image == null) return;
    await showLedgerDialog<void>(
      context,
      title: context.strings.captureImage,
      scrollBody: false,
      body: (dialog) => SizedBox(
        height: MediaQuery.sizeOf(dialog).height * 0.65,
        child: InteractiveViewer(maxScale: 5, child: Image.memory(image)),
      ),
    );
  }

  Future<void> _review(CaptureCandidate item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      var path = Uri(
        path: '/capture/review/${item.fingerprint}',
        queryParameters: {'book': ?widget.book},
      ).toString();
      if (item.kind == TransactionKind.refund) {
        final strings = context.strings;
        final catalog = await ref.read(
          widget.book == null
              ? ledgerCatalogProvider(strings.localeName).future
              : catalogForBookProvider(widget.book!).future,
        );
        if (!mounted) return;
        final rows = await ref
            .read(ledgerRepositoryProvider)
            .list(catalog.book.id, limit: 200);
        if (!mounted) return;
        final expenses = [
          for (final row in rows)
            if (row.kind == TransactionKind.expense &&
                row.amount?.currency == captureCurrency)
              (
                row.cursor.id,
                [
                  ledgerDate(row.cursor.occurredAt),
                  ?row.memo,
                  row.amount!.toDecimal(),
                ].join(' · '),
              ),
        ];
        if (expenses.isEmpty) {
          setState(() => _message = strings.entryMissing);
          return;
        }
        final original = await selectLedgerOption(
          context,
          strings.refundOriginal,
          expenses,
        );
        if (!mounted || original == null) return;
        path = Uri(
          path: path,
          queryParameters: {'original': original},
        ).toString();
      }
      await context.push(path);
    } finally {
      if (mounted) {
        ref.invalidate(pendingCaptureProvider(_limit + 1));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _scan({required bool shared}) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
      _scanning = true;
      _cancelScan = false;
      _progress = null;
      _showManual = false;
      _message = null;
    });
    CaptureCandidate? item;
    try {
      final result = await ref
          .read(androidFeaturesProvider)
          .scan(
            shared: shared,
            canceled: () => _cancelScan || !mounted,
            progress: (done, total) {
              if (mounted) {
                setState(() => _progress = (done: done, total: total));
              }
            },
          );
      if (result?.items.length == 1 && !_cancelScan) {
        item = result!.items.single;
      }
      if (mounted && result != null) {
        setState(() {
          _showManual = result.failed > 0;
          _message = result.failed > 0
              ? strings.captureFailed
              : result.duplicates > 0 && result.items.isEmpty
              ? strings.captureAlready
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = strings.captureFailed;
          _showManual = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _scanning = false;
        });
      }
    }
    if (mounted && item != null) await _review(item);
  }

  Future<void> _removeShared() async {
    if (_busy) return;
    final failure = context.strings.androidActionFailed;
    setState(() => _busy = true);
    try {
      await androidFeatureChannel.invokeMethod<void>('dropShared');
      if (mounted) ref.invalidate(androidFeatureStateProvider);
    } catch (_) {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
