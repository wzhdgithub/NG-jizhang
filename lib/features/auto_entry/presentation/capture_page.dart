import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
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
  bool _busy = false;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final native = ref.watch(androidFeatureStateProvider).value;
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.captureTitle,
          onBack: () => ledgerBack(context),
        ),
        Text(strings.captureHelp),
        const SizedBox(height: LedgerSpace.sm),
        if (native?.shareBusy == true) Text(strings.captureSharePreparing),
        if (native?.shareFailed == true) Text(strings.captureShareFailed),
        if (native?.shared == true) ...[
          LedgerButton(
            label: strings.captureShared,
            primary: true,
            onPressed: _busy ? null : () => _scan(shared: true),
          ),
          const SizedBox(height: LedgerSpace.xs),
          LedgerButton(
            label: strings.captureRemoveShared,
            onPressed: _busy ? null : _removeShared,
          ),
          const SizedBox(height: LedgerSpace.xs),
        ],
        LedgerButton(
          label: strings.capturePick,
          primary: native?.shared != true,
          onPressed: _busy ? null : () => _scan(shared: false),
        ),
        if (_busy || _message != null)
          Padding(
            padding: const EdgeInsets.only(top: LedgerSpace.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(_busy ? strings.captureReading : _message!),
            ),
          ),
        SectionHeading(strings.capturePending),
        LedgerResult(
          value: ref.watch(pendingCaptureProvider),
          retry: () => ref.invalidate(pendingCaptureProvider),
          builder: (pending) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (pending.isEmpty) Text(strings.captureNone),
              for (final row in pending) ...[
                LedgerOption(
                  title: _description(context, row.candidate),
                  glyph: LedgerGlyphs.book,
                  subtitle: [
                    ledgerDate(
                      row.candidate.occurredAt ?? row.candidate.capturedAt,
                    ),
                    if (row.similar) strings.captureSimilar,
                  ].join('\n'),
                  onPressed: _busy ? null : () => _open(row.candidate),
                ),
                const LedgerRule(),
              ],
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

  Future<void> _open(CaptureCandidate item) async {
    final strings = context.strings;
    final action = await selectLedgerOption(
      context,
      _description(context, item),
      [(true, strings.captureConfirm), (false, strings.captureDiscard)],
    );
    if (!mounted || action == null) return;
    if (action) {
      await _review(item);
    } else if (await confirmLedgerAction(
          context,
          strings.captureDiscardPrompt,
          strings.captureDiscard,
        ) &&
        mounted) {
      try {
        await ref.read(androidFeaturesProvider).dismiss(item.fingerprint);
      } catch (_) {
        if (mounted) setState(() => _message = strings.androidActionFailed);
      }
    }
  }

  Future<void> _review(CaptureCandidate item) async {
    await context.push('/capture/review/${item.fingerprint}');
    if (mounted) ref.invalidate(pendingCaptureProvider);
  }

  Future<void> _scan({required bool shared}) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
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
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && item != null) await _review(item);
  }

  Future<void> _removeShared() async {
    final failure = context.strings.androidActionFailed;
    try {
      await androidFeatureChannel.invokeMethod<void>('dropShared');
      if (mounted) ref.invalidate(androidFeatureStateProvider);
    } catch (_) {
      if (mounted) setState(() => _message = failure);
    }
  }
}
