import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:flutter/widgets.dart';

Future<CloudProfile?> editCloudProfile(
  BuildContext context,
  CloudProfile? existing,
) async {
  final strings = context.strings;
  var address = existing?.endpoint.toString() ?? nutstoreEndpoint;
  var nutstore = address == nutstoreEndpoint;
  var user = existing?.user ?? '';
  var password = existing?.appPassword ?? '';
  var name = existing?.space ?? 'ledger';
  var encrypted = existing?.encrypted ?? true;
  var recovery = existing?.recovery ?? '';
  var wifi = existing?.wifiOnly ?? true;
  var autoSync = existing?.autoSync ?? false;
  var autoBackup = existing?.autoBackup ?? false;
  var attachments = existing?.attachments ?? false;
  String? generated;
  CloudProfile? changed;
  final saved = await showManagementForm(
    context,
    strings.cloudSetup,
    (dialog, redraw) => [
      LedgerButton(
        label:
            '${strings.cloudProvider} · ${nutstore ? '坚果云' : strings.cloudCustom}',
        onPressed: () async {
          final choice = await selectLedgerOption(
            dialog,
            strings.cloudProvider,
            [(true, '坚果云'), (false, strings.cloudCustom)],
          );
          if (choice != null && dialog.mounted) {
            redraw(() => nutstore = choice);
          }
        },
      ),
      LedgerSection(
        key: const ValueKey('cloud-address'),
        child: nutstore
            ? null
            : LedgerTextField(
                label: strings.cloudAddress,
                initial: address,
                keyboard: TextInputType.url,
                autocorrect: false,
                onChanged: (value) => address = value,
              ),
      ),
      LedgerTextField(
        key: const ValueKey('cloud-user'),
        label: strings.cloudUser,
        initial: user,
        autocorrect: false,
        onChanged: (value) => user = value,
      ),
      LedgerTextField(
        key: const ValueKey('cloud-app-password'),
        label: strings.cloudAppPassword,
        initial: password,
        password: true,
        onChanged: (value) => password = value,
      ),
      LedgerTextField(
        key: const ValueKey('cloud-space'),
        label: strings.cloudSpace,
        initial: name,
        autocorrect: false,
        onChanged: (value) => name = value,
      ),
      Text(
        strings.cloudSpaceHint,
        style: LedgerType.label(context.tones.muted),
      ),
      CheckAction(
        strings.cloudEncrypt,
        selected: encrypted,
        onChanged: (value) => redraw(() => encrypted = value),
      ),
      LedgerSection(
        key: const ValueKey('cloud-encryption'),
        child: encrypted
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: LedgerSpace.sm,
                children: [
                  LedgerTextField(
                    key: ValueKey(generated ?? 'cloud-recovery'),
                    label: strings.recoveryPassword,
                    initial: recovery,
                    password: true,
                    onChanged: (value) => recovery = value,
                  ),
                  LedgerButton(
                    label: strings.generateRecoveryKey,
                    onPressed: () => redraw(() {
                      generated = recoveryKey();
                      recovery = generated!;
                    }),
                  ),
                  if (generated case final value?) ...[
                    SelectableLedgerKey(value),
                    LedgerButton(
                      label: strings.copyRecoveryKey,
                      onPressed: () => securityChannel.invokeMethod<void>(
                        'copyRecovery',
                        {'secret': value},
                      ),
                    ),
                  ],
                ],
              )
            : Text(
                strings.cloudPlain,
                style: LedgerType.label(context.tones.warm),
              ),
      ),
      CheckAction(
        strings.cloudWifi,
        selected: wifi,
        onChanged: (value) => redraw(() => wifi = value),
      ),
      CheckAction(
        strings.cloudAutoBackup,
        selected: autoBackup,
        onChanged: (value) => redraw(() => autoBackup = value),
      ),
      CheckAction(
        strings.cloudAutoSync,
        selected: autoSync,
        onChanged: (value) => redraw(() => autoSync = value),
      ),
      CheckAction(
        strings.cloudAttach,
        selected: attachments,
        onChanged: (value) => redraw(() => attachments = value),
      ),
    ],
    () async {
      try {
        changed = CloudProfile(
          address: nutstore ? nutstoreEndpoint : address,
          user: user.trim(),
          appPassword: password,
          space: name.trim(),
          encrypted: encrypted,
          recovery: encrypted ? recovery : null,
          wifiOnly: wifi,
          autoBackup: autoBackup,
          autoSync: autoSync,
          attachments: attachments,
        );
      } on FormatException {
        throw PrivacyInput(strings.cloudInvalid);
      }
    },
  );
  if (!saved || !context.mounted) return null;
  if (changed?.encrypted == false &&
      (existing == null ||
          existing.encrypted ||
          existing.scope != changed!.scope) &&
      !await confirmLedgerAction(context, strings.cloudPlain, strings.apply)) {
    return null;
  }
  return changed;
}

class SelectableLedgerKey extends StatelessWidget {
  const SelectableLedgerKey(this.value, {super.key});
  final String value;

  @override
  Widget build(BuildContext context) =>
      Text(value, style: LedgerType.body(context.tones.ink));
}
