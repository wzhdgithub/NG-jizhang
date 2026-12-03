import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_settings.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/presentation/cloud_feedback.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CloudConfigurationPage extends ConsumerWidget {
  const CloudConfigurationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(cloudSettingsProvider);
    if (value case AsyncData(:final value)) return _CloudForm(existing: value);
    return LedgerScroll(
      heading: PageHeading(
        title: context.strings.cloudSetup,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerResult(
          value: value,
          retry: () => ref.invalidate(cloudSettingsProvider),
          builder: (_) => const SizedBox.shrink(),
        ),
      ],
    );
  }
}

enum _Request { probe, save, generate, discard }

class _CloudForm extends ConsumerStatefulWidget {
  const _CloudForm({required this.existing});

  final CloudProfile? existing;

  @override
  ConsumerState<_CloudForm> createState() => _CloudFormState();
}

class _CloudFormState extends ConsumerState<_CloudForm> {
  CloudProfile? get _existing => widget.existing;
  late String _address = _existing?.endpoint.toString() ?? nutstoreEndpoint;
  late bool _nutstore = _address == nutstoreEndpoint;
  late String _user = _existing?.user ?? '';
  late String _password = _existing?.appPassword ?? '';
  late String _space = _existing?.space ?? 'ledger';
  late bool _encrypted = _existing?.encrypted ?? true;
  late String _recovery = _existing?.recovery ?? '';
  bool _generated = false;
  int _recoveryRevision = 0;
  bool _validate = false;
  _Request? _request;
  String? _feedback;
  bool _failed = false;
  final _fields = [for (var i = 0; i < 5; i++) GlobalKey()];

  String get _endpoint => _nutstore ? nutstoreEndpoint : _address.trim();
  bool get _busy => _request != null;
  bool get _dirty =>
      _endpoint != (_existing?.endpoint.toString() ?? nutstoreEndpoint) ||
      _user.trim() != (_existing?.user ?? '') ||
      _password != (_existing?.appPassword ?? '') ||
      _space.trim() != (_existing?.space ?? 'ledger') ||
      _encrypted != (_existing?.encrypted ?? true) ||
      (_encrypted && _recovery != (_existing?.recovery ?? ''));

  CloudProfile get _draft => CloudProfile(
    address: _endpoint,
    user: _user.trim(),
    appPassword: _password,
    space: _space.trim(),
    encrypted: _encrypted,
    recovery: _encrypted ? _recovery : null,
    wifiOnly: _existing?.wifiOnly ?? true,
    autoBackup: _existing?.autoBackup ?? false,
    autoSync: _existing?.autoSync ?? false,
    attachments: _existing?.attachments ?? false,
  );

  List<String?> get _errors {
    final strings = context.strings;
    return [
      if (!CloudProfile.validAddress(_endpoint))
        strings.cloudAddressError
      else
        null,
      if (!CloudProfile.validUser(_user.trim()))
        strings.cloudUserError
      else
        null,
      if (!CloudProfile.validPassword(_password))
        strings.cloudPasswordError
      else
        null,
      if (!CloudProfile.validSpace(_space.trim()))
        strings.cloudSpaceError
      else
        null,
      if (_encrypted && !CloudProfile.validRecovery(_recovery))
        strings.cloudRecoveryError
      else
        null,
    ];
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _feedback = null;
    _failed = false;
  });

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final message = switch (_request) {
      _Request.probe => strings.cloudTesting,
      _Request.save => strings.cloudSaving,
      _ => _feedback,
    };
    final errors = _validate
        ? _errors
        : const <String?>[null, null, null, null, null];
    return PopScope<bool>(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: LedgerScroll(
        heading: PageHeading(
          title: strings.cloudSetup,
          compact: true,
          onBack: _back,
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LedgerStatus(
              message,
              style: LedgerType.label(
                _failed ? context.tones.warm : context.tones.ink,
              ),
            ),
            LedgerButton(
              label: strings.cloudSave,
              primary: true,
              onPressed: _busy ? null : () => _submit(_Request.save),
            ),
          ],
        ),
        children: [
          SectionHeading(strings.cloudServerSection),
          LedgerOption(
            title: strings.cloudProvider,
            subtitle: _nutstore ? '坚果云' : strings.cloudCustom,
            glyph: LedgerGlyphs.cloud,
            onPressed: _busy ? null : _chooseProvider,
          ),
          const LedgerRule(),
          const SizedBox(height: LedgerSpace.sm),
          LedgerSection(
            child: _nutstore
                ? Padding(
                    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
                    child: Text(
                      nutstoreEndpoint,
                      style: LedgerType.label(context.tones.muted),
                    ),
                  )
                : _field(
                    0,
                    'cloud-address',
                    strings.cloudAddress,
                    _address,
                    (value) => _address = value,
                    errors,
                    keyboard: TextInputType.url,
                  ),
          ),
          _field(
            1,
            'cloud-user',
            strings.cloudUser,
            _user,
            (value) => _user = value,
            errors,
          ),
          _field(
            2,
            'cloud-app-password',
            strings.cloudAppPassword,
            _password,
            (value) => _password = value,
            errors,
            password: true,
          ),
          LedgerButton(
            label: strings.cloudProbe,
            onPressed: _busy ? null : () => _submit(_Request.probe),
          ),
          SectionHeading(strings.cloudSecuritySection),
          LedgerSwitch(
            strings.cloudEncrypt,
            value: _encrypted,
            onChanged: _busy
                ? null
                : (next) => _change(() => _encrypted = next),
          ),
          LedgerSection(
            child: _encrypted
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: LedgerSpace.xs,
                    children: [
                      _field(
                        4,
                        'cloud-recovery',
                        strings.recoveryPassword,
                        _recovery,
                        (value) {
                          _recovery = value;
                          _generated = false;
                        },
                        errors,
                        password: true,
                      ),
                      Text(
                        strings.cloudRecoveryHint,
                        style: LedgerType.label(context.tones.muted),
                      ),
                      LedgerButton(
                        label: strings.generateRecoveryKey,
                        onPressed: _busy ? null : _generate,
                      ),
                      LedgerSection(
                        child: _generated
                            ? LedgerButton(
                                label: strings.copyRecoveryKey,
                                onPressed: _busy ? null : _copy,
                              )
                            : null,
                      ),
                    ],
                  )
                : Text(
                    strings.cloudPlain,
                    style: LedgerType.label(context.tones.warm),
                  ),
          ),
          SectionHeading(strings.cloudAdvancedSection),
          _field(
            3,
            'cloud-space',
            strings.cloudSpace,
            _space,
            (value) => _space = value,
            errors,
          ),
          Text(
            strings.cloudSpaceHint,
            style: LedgerType.label(context.tones.muted),
          ),
        ],
      ),
    );
  }

  Widget _field(
    int index,
    String key,
    String label,
    String value,
    ValueChanged<String> update,
    List<String?> errors, {
    bool password = false,
    TextInputType keyboard = TextInputType.text,
  }) => Padding(
    key: _fields[index],
    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
    child: KeyedSubtree(
      key: ValueKey(key),
      child: LedgerTextField(
        key: index == 4 ? ValueKey(_recoveryRevision) : null,
        label: label,
        initial: value,
        keyboard: keyboard,
        inputAction: index < 2 ? TextInputAction.next : TextInputAction.done,
        enabled: !_busy,
        autocorrect: false,
        password: password,
        passwordVisibility: password,
        error: errors[index],
        onChanged: (next) => _change(() => update(next)),
      ),
    ),
  );

  Future<void> _chooseProvider() async {
    if (_busy) return;
    final strings = context.strings;
    final choice = await selectLedgerOption(context, strings.cloudProvider, [
      (true, '坚果云'),
      (false, strings.cloudCustom),
    ], isSelected: (value) => value == _nutstore);
    if (choice != null && mounted) _change(() => _nutstore = choice);
  }

  Future<void> _submit(_Request request) async {
    if (_busy) return;
    final strings = context.strings;
    final errors = _errors;
    final invalid = errors.indexWhere((error) => error != null);
    if (invalid >= 0) {
      setState(() {
        _validate = true;
        _feedback = errors[invalid];
        _failed = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_fields[invalid].currentContext case final field?) {
          Scrollable.ensureVisible(
            field,
            alignment: .15,
            duration: LedgerMotion.duration(field, LedgerMotion.standard),
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _request = request;
      _feedback = null;
      _failed = false;
    });
    try {
      if (request == _Request.probe) {
        final probe = _draft;
        try {
          final result = await ref.read(cloudProbeProvider)(probe);
          if (!mounted) return;
          _recordProbe(probe);
          _feedback = cloudCapabilities(strings, result);
        } catch (error) {
          if (!mounted) return;
          final problem = problemFor(error);
          _recordProbe(probe, failure: problem);
          _feedback = cloudProblem(strings, problem);
          _failed = true;
        }
        return;
      }
      final profile = _draft;
      final existing = _existing;
      final prompt =
          !profile.encrypted &&
              (existing == null ||
                  existing.encrypted ||
                  existing.scope != profile.scope)
          ? strings.cloudPlain
          : existing?.recovery != null && profile.recovery != existing!.recovery
          ? strings.cloudRecoveryChange
          : null;
      if (prompt != null &&
          !await confirmLedgerAction(
            context,
            prompt,
            strings.cloudSave,
            danger: true,
          )) {
        return;
      }
      if (!mounted) return;
      await ref.read(cloudSettingsProvider.notifier).save(profile);
      if (mounted) {
        LedgerMotion.haptic(context, confirm: true);
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      _feedback = strings.cloudSaveFailed;
      _failed = true;
    } finally {
      if (mounted) setState(() => _request = null);
    }
  }

  void _recordProbe(CloudProfile profile, {DavProblem? failure}) {
    ref.read(cloudCheckProvider.notifier).record(profile, failure: failure);
  }

  Future<void> _generate() async {
    if (_busy) return;
    final strings = context.strings;
    FocusScope.of(context).unfocus();
    setState(() => _request = _Request.generate);
    final confirmed =
        _recovery.isEmpty ||
        await confirmLedgerAction(
          context,
          strings.cloudKeyReplace,
          strings.generateRecoveryKey,
          danger: true,
        );
    if (!mounted) return;
    setState(() {
      _request = null;
      if (!confirmed) return;
      _recovery = recoveryKey();
      _generated = true;
      _recoveryRevision++;
      _feedback = strings.cloudKeyReady;
      _failed = false;
    });
  }

  Future<void> _copy() async {
    if (_busy || !_generated) return;
    final strings = context.strings;
    try {
      await securityChannel.invokeMethod<void>('copyRecovery', {
        'secret': _recovery,
      });
      if (mounted) {
        setState(() {
          _feedback = strings.cloudKeyCopied;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _feedback = strings.loadFailure;
          _failed = true;
        });
      }
    }
  }

  Future<void> _back() async {
    if (_busy) return;
    if (!_dirty) {
      ledgerBack(context);
      return;
    }
    final strings = context.strings;
    FocusScope.of(context).unfocus();
    setState(() => _request = _Request.discard);
    final discard = await confirmLedgerAction(
      context,
      strings.cloudDiscardPrompt,
      strings.cloudDiscard,
      danger: true,
    );
    if (!mounted) return;
    setState(() => _request = null);
    if (discard) ledgerBack(context);
  }
}
