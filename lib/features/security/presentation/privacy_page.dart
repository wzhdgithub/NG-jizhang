import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PrivacyPage extends ConsumerWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final current = ref.watch(privacyControllerProvider).value;
    final policy = ref.read(privacyControllerProvider.notifier);
    return LedgerScroll(
      heading: PageHeading(
        title: strings.privacyCenter,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        Text(strings.privacyStorage),
        if (current != null) ...[
          const SizedBox(height: LedgerSpace.md),
          LedgerSwitch(
            strings.hideAmounts,
            value: current.hidden,
            onChanged: (hidden) =>
                _changePrivacy(context, policy, hidden: hidden),
          ),
          const SizedBox(height: LedgerSpace.xs),
          LedgerSwitch(
            strings.secureScreens,
            value: current.secure,
            onChanged: (secure) =>
                _changePrivacy(context, policy, secure: secure),
          ),
          const SizedBox(height: LedgerSpace.md),
          LedgerButton(
            label: current.enabled
                ? strings.changePassword
                : strings.enablePassword,
            onPressed: () => _password(context, policy, current, remove: false),
          ),
          LedgerSection(
            child: current.enabled
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: LedgerSpace.xs),
                      LedgerButton(
                        label: strings.removePassword,
                        danger: true,
                        onPressed: () =>
                            _password(context, policy, current, remove: true),
                      ),
                      const SizedBox(height: LedgerSpace.md),
                      LedgerSwitch(
                        strings.fingerprint,
                        value: current.biometric,
                        onChanged:
                            current.biometricAvailable || current.biometric
                            ? (enabled) =>
                                  _biometric(context, policy, current, enabled)
                            : null,
                      ),
                      if (!current.biometricAvailable)
                        Text(strings.biometricUnavailable),
                      const SizedBox(height: LedgerSpace.md),
                      LedgerButton(
                        label: strings.lockNow,
                        primary: true,
                        onPressed: policy.lock,
                      ),
                    ],
                  )
                : null,
          ),
        ],
      ],
    );
  }

  Future<void> _password(
    BuildContext context,
    PrivacyController policy,
    PrivacyState state, {
    required bool remove,
  }) async {
    final strings = context.strings;
    var current = '';
    var next = '';
    var confirmation = '';
    await showManagementForm(
      context,
      remove
          ? strings.removePassword
          : state.enabled
          ? strings.changePassword
          : strings.enablePassword,
      (_, _) => [
        if (state.enabled)
          LedgerTextField(
            label: strings.currentPassword,
            initial: '',
            password: true,
            onChanged: (value) => current = value,
          ),
        if (!remove) ...[
          Text(strings.passwordLength),
          LedgerTextField(
            label: strings.newPassword,
            initial: '',
            password: true,
            onChanged: (value) => next = value,
          ),
          LedgerTextField(
            label: strings.confirmPassword,
            initial: '',
            password: true,
            onChanged: (value) => confirmation = value,
          ),
        ],
      ],
      () async {
        if (!remove && next != confirmation) {
          throw PrivacyInput(strings.passwordMismatch);
        }
        if (!remove && (next.length < 6 || next.length > 128)) {
          throw PrivacyInput(strings.passwordLength);
        }
        await policy.setPassword(current, remove ? null : next);
      },
    );
  }

  Future<void> _biometric(
    BuildContext context,
    PrivacyController policy,
    PrivacyState state,
    bool enabled,
  ) async {
    final strings = context.strings;
    if (enabled && !state.biometricAvailable) return;
    var current = '';
    await showManagementForm(
      context,
      strings.biometricChange,
      (_, _) => [
        LedgerTextField(
          label: strings.currentPassword,
          initial: '',
          password: true,
          onChanged: (value) => current = value,
        ),
      ],
      () => policy.setBiometric(current, enabled),
    );
  }
}

class QuickAmountPrivacy extends ConsumerWidget {
  const QuickAmountPrivacy({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(nativePrivacyProvider)) return const SizedBox.shrink();
    final privacy = ref.watch(privacyControllerProvider).value;
    if (privacy == null) return const SizedBox.shrink();
    final strings = context.strings;
    final policy = ref.read(privacyControllerProvider.notifier);
    return LedgerIconButton(
      glyph: privacy.hidden ? LedgerGlyphs.hide : LedgerGlyphs.eye,
      label: privacy.hidden ? strings.showAmounts : strings.hideAmounts,
      onPressed: () => _changePrivacy(context, policy, hidden: !privacy.hidden),
    );
  }
}

Future<void> _changePrivacy(
  BuildContext context,
  PrivacyController policy, {
  bool? hidden,
  bool? secure,
}) async {
  try {
    await policy.configure(hidden: hidden, secure: secure);
  } catch (_) {
    if (!context.mounted) return;
    await showLedgerDialog<void>(
      context,
      title: context.strings.loadFailure,
      body: (dialog) => LedgerButton(
        label: context.strings.close,
        onPressed: () => Navigator.of(dialog).pop(),
      ),
    );
  }
}
