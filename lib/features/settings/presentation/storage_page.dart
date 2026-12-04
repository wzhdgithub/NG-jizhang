import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/updates/application/update_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  bool _clearing = false;
  String? _message;

  Future<void> _clear() async {
    final strings = context.strings;
    setState(() {
      _clearing = true;
      _message = null;
    });
    var message = strings.storageError;
    try {
      final cleared = await ref
          .read(updateControllerProvider.notifier)
          .clearCache();
      message = cleared ? strings.storageCleared : strings.storageBusy;
    } on Exception {
      // Refresh even if the filesystem could remove only some of the files.
    } finally {
      if (mounted) {
        ref.invalidate(appStorageStatsProvider);
        setState(() {
          _clearing = false;
          _message = message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final stats = ref.watch(appStorageStatsProvider);
    final update = ref.watch(updateControllerProvider);
    final format = NumberFormat(
      '0.##',
      Localizations.localeOf(context).toString(),
    );
    Widget row(String key, String label, Map<String, int> data) => Padding(
      padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: LedgerSpace.xs),
          Text('${format.format(data[key]! / (1024 * 1024))} MiB'),
        ],
      ),
    );
    return LedgerScroll(
      heading: PageHeading(
        title: strings.storageTitle,
        onBack: () => ledgerBack(context),
      ),
      children: stats.when(
        loading: () => [LedgerStatus(strings.pleaseWait)],
        error: (error, stack) => [
          LedgerStatus(strings.storageError),
          LedgerButton(
            label: strings.retry,
            onPressed: () => ref.invalidate(appStorageStatsProvider),
          ),
        ],
        data: (data) => [
          LedgerSettingsGroup(strings.storageTitle, [
            row('installed', strings.storageInstalled, data),
            row('data', strings.storageAppData, data),
            row('cache', strings.storageSystemCache, data),
          ]),
          LedgerSettingsGroup(strings.storageBreakdown, [
            row('database', strings.storageDatabase, data),
            row('backups', strings.storageBackups, data),
            row('temporary', strings.storageWork, data),
            row('updates', strings.storageUpdates, data),
          ]),
          Text(
            strings.storageClearHelp,
            style: LedgerType.body(context.tones.muted),
          ),
          const SizedBox(height: LedgerSpace.sm),
          LedgerButton(
            label: strings.storageClear,
            onPressed:
                _clearing ||
                    data['updates'] == 0 ||
                    update.transferActive ||
                    update.installationActive ||
                    update.phase == UpdatePhase.permission ||
                    update.phase == UpdatePhase.checking
                ? null
                : _clear,
          ),
          LedgerStatus(_message),
        ],
      ),
    );
  }
}
