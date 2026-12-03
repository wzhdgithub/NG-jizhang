import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class CapturePage extends ConsumerStatefulWidget {
  const CapturePage({super.key});

  @override
  ConsumerState<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends ConsumerState<CapturePage> {
  static const _pageSize = 30;
  bool _busy = false;
  bool _scanning = false;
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
      children: [
        PageHeading(
          title: strings.captureTitle,
          onBack: () => ledgerBack(context),
        ),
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
        LedgerStatus(_scanning ? strings.captureReading : _message),
        SectionHeading(strings.capturePending),
        LedgerResult(
          value: previous == null ? pending : AsyncData(previous),
          retry: () => ref.invalidate(provider),
          builder: (pending) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerStatus(pending.isEmpty ? strings.captureNone : null),
              for (final row in pending.take(_limit)) ...[
                Row(
                  key: ValueKey(row.candidate.fingerprint),
                  children: [
                    Expanded(
                      child: LedgerOption(
                        title: _description(context, row.candidate),
                        glyph: LedgerGlyphs.book,
                        subtitle: [
                          ledgerDate(
                            row.candidate.occurredAt ??
                                row.candidate.capturedAt,
                          ),
                          if (row.similar) strings.captureSimilar,
                        ].join('\n'),
                        onPressed: _busy ? null : () => _review(row.candidate),
                      ),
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
          ),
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

  Future<void> _review(CaptureCandidate item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await context.push('/capture/review/${item.fingerprint}');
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
      _message = null;
    });
    CaptureCandidate? item;
    try {
      final result = await ref
          .read(androidFeaturesProvider)
          .scan(shared: shared);
      item = result?.item;
      if (mounted && result != null && item == null) {
        setState(() => _message = strings.captureAlready);
      }
    } catch (_) {
      if (mounted) setState(() => _message = strings.captureFailed);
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
