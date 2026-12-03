import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PrivacyGate extends ConsumerStatefulWidget {
  const PrivacyGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PrivacyGate> createState() => _PrivacyGateState();
}

class _PrivacyGateState extends ConsumerState<PrivacyGate>
    with WidgetsBindingObserver {
  var _background = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ref.read(privacyControllerProvider.notifier).lock();
      if (!_background) setState(() => _background = true);
    } else if (state == AppLifecycleState.resumed && _background) {
      setState(() => _background = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final privacy = ref.watch(privacyControllerProvider);
    final current = privacy.value;
    final covered = _background || current == null || current.locked;
    return Stack(
      children: [
        Positioned.fill(
          child: Offstage(
            offstage: covered,
            child: TickerMode(
              enabled: !covered,
              child: ExcludeFocus(
                excluding: covered,
                child: AmountPrivacy(
                  hidden: current?.hidden ?? false,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
        if (covered)
          Positioned.fill(
            child: ColoredBox(
              color: context.tones.background,
              child: _background
                  ? const SizedBox.expand()
                  : current == null
                  ? Center(
                      child: privacy.hasError
                          ? LedgerButton(
                              label: context.strings.retry,
                              onPressed: () =>
                                  ref.invalidate(privacyControllerProvider),
                            )
                          : Text(context.strings.pleaseWait),
                    )
                  : Overlay.wrap(
                      child: _UnlockScreen(
                        biometric:
                            current.biometric && current.biometricAvailable,
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

class _UnlockScreen extends ConsumerStatefulWidget {
  const _UnlockScreen({required this.biometric});
  final bool biometric;

  @override
  ConsumerState<_UnlockScreen> createState() => _UnlockState();
}

class _UnlockState extends ConsumerState<_UnlockScreen> {
  var _value = '';
  var _busy = false;
  String? _error;

  Future<void> _attempt({required bool biometric}) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final controller = ref.read(privacyControllerProvider.notifier);
      if (biometric) {
        final ok = await controller.biometric(
          strings.fingerprint,
          strings.cancel,
        );
        if (mounted && !ok) {
          setState(() => _error = strings.biometricUnavailable);
        }
      } else {
        final answer = await controller.unlock(_value);
        if (mounted && answer != 1) {
          setState(
            () => _error = answer < 0
                ? strings.retryPasswordLater
                : strings.wrongPassword,
          );
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = strings.loadFailure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(LedgerSpace.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 370),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeading(title: strings.lockTitle, prominent: true),
                  LedgerTextField(
                    label: strings.appPassword,
                    initial: '',
                    password: true,
                    onChanged: (value) => _value = value,
                    onSubmitted: (_) => _attempt(biometric: false),
                  ),
                  LedgerStatus(
                    _busy ? strings.pleaseWait : _error,
                    style: LedgerType.label(context.tones.warm),
                  ),
                  const SizedBox(height: LedgerSpace.md),
                  LedgerButton(
                    label: strings.unlock,
                    primary: true,
                    onPressed: _busy ? null : () => _attempt(biometric: false),
                  ),
                  if (widget.biometric) ...[
                    const SizedBox(height: LedgerSpace.xs),
                    LedgerButton(
                      label: strings.fingerprint,
                      onPressed: _busy ? null : () => _attempt(biometric: true),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
