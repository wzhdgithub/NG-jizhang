import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class AndroidFeaturesPage extends ConsumerStatefulWidget {
  const AndroidFeaturesPage({super.key});

  @override
  ConsumerState<AndroidFeaturesPage> createState() =>
      _AndroidFeaturesPageState();
}

class _AndroidFeaturesPageState extends ConsumerState<AndroidFeaturesPage> {
  bool _busy = false;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.androidServices,
          onBack: () => ledgerBack(context),
        ),
        LedgerStatus(_busy ? strings.pleaseWait : _message),
        LedgerResult(
          value: ref.watch(androidFeatureStateProvider),
          retry: () => ref.invalidate(androidFeatureStateProvider),
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeading(strings.capturePending),
              CheckAction(
                strings.paymentCapture,
                selected: state.paymentEnabled,
                onChanged: (value) {
                  if (!_busy) _act(() => _payment(value));
                },
              ),
              const SizedBox(height: LedgerSpace.xs),
              Text(
                state.paymentAccess
                    ? strings.paymentAccessOn
                    : strings.paymentAccessOff,
              ),
              const SizedBox(height: LedgerSpace.xs),
              LedgerButton(
                label: strings.paymentAccess,
                onPressed: _busy
                    ? null
                    : () => _act(() => _open('openNotificationAccess')),
              ),
              const SizedBox(height: LedgerSpace.xs),
              LedgerButton(
                label: strings.captureTitle,
                onPressed: () => context.push('/capture'),
              ),
              SectionHeading(strings.remindersTitle),
              CheckAction(
                strings.dailyReminder,
                selected: state.daily >= 0,
                onChanged: (enabled) {
                  if (!_busy) {
                    _act(() => enabled ? _daily(20 * 60) : _setDaily(-1));
                  }
                },
              ),
              LedgerSection(
                child: state.daily < 0
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: LedgerSpace.xs),
                        child: LedgerButton(
                          label: _labelTime(strings.dailyTime, state.daily),
                          onPressed: _busy
                              ? null
                              : () => _act(() => _daily(state.daily)),
                        ),
                      ),
              ),
              const SizedBox(height: LedgerSpace.sm),
              Text(
                strings.reminderHelp,
                style: LedgerType.label(context.tones.muted),
              ),
              LedgerSection(
                child: state.notices
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: LedgerSpace.xs),
                          Text(strings.reminderNotificationsOff),
                          LedgerButton(
                            label: strings.openAppNotices,
                            onPressed: _busy
                                ? null
                                : () =>
                                      _act(() => _open('openAppNotifications')),
                          ),
                        ],
                      ),
              ),
              SectionHeading(strings.desktopTitle),
              LedgerButton(
                label: strings.pinWidget,
                onPressed: _busy ? null : () => _act(_pin),
              ),
              const SizedBox(height: LedgerSpace.xs),
              Text(strings.shortcutHelp),
            ],
          ),
        ),
      ],
    );
  }

  String _labelTime(String label, int time) =>
      '$label · ${(time ~/ 60).toString().padLeft(2, '0')}:${(time % 60).toString().padLeft(2, '0')}';

  Future<void> _payment(bool enabled) async {
    final strings = context.strings;
    if (enabled &&
        (!await confirmLedgerAction(
              context,
              strings.paymentCaptureConsent,
              strings.apply,
            ) ||
            !mounted)) {
      return;
    }
    await androidFeatureChannel.invokeMethod<Object?>('paymentConsent', {
      'enabled': enabled,
    });
    if (!mounted) return;
    ref.invalidate(androidFeatureStateProvider);
    if (enabled) {
      final state = await ref.read(androidFeatureStateProvider.future);
      if (mounted && !state.paymentAccess) {
        await _open('openNotificationAccess');
      }
      if (mounted && state.paymentAccess) {
        await ref.read(androidFeaturesProvider).receive();
      }
    }
  }

  Future<void> _daily(int initial) async {
    final strings = context.strings;
    final time = await pickLedgerClockTime(
      context,
      initial,
      title: strings.dailyTime,
    );
    if (!mounted || time == null) return;
    await recurringChannel.invokeMethod<void>('requestNotifications');
    if (mounted) await _setDaily(time);
  }

  Future<void> _setDaily(int minute) async {
    await androidFeatureChannel.invokeMethod<Object?>('setDaily', {
      'minute': minute,
    });
    if (mounted) ref.invalidate(androidFeatureStateProvider);
  }

  Future<void> _open(String name) async {
    if (await androidFeatureChannel.invokeMethod<bool>(name) != true) {
      throw StateError('System settings unavailable');
    }
  }

  Future<void> _pin() async {
    final strings = context.strings;
    final requested =
        await androidFeatureChannel.invokeMethod<bool>('pinWidget') == true;
    if (mounted) {
      setState(
        () => _message = requested
            ? strings.pinRequested
            : strings.pinUnsupported,
      );
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    final failure = context.strings.androidActionFailed;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
