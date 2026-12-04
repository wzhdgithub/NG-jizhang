import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final cloudSettingsProvider =
    AsyncNotifierProvider<CloudSettings, CloudProfile?>(CloudSettings.new);

final cloudProbeProvider =
    Provider<Future<DavCapabilities> Function(CloudProfile)>(
      (ref) =>
          (profile) => ref
              .read(cloudTasksProvider)(profile)
              .then((tasks) => tasks.connect((dav) => dav.probe())),
    );

final cloudTasksProvider = Provider<Future<CloudTasks> Function(CloudProfile)>(
  (ref) =>
      (profile) async => CloudTasks(
        profile,
        ref.read(ledgerDatabaseProvider),
        await ref.read(privateDataDirectoryProvider.future),
        securityChannel,
      ),
);

final cloudRunsProvider =
    FutureProvider.autoDispose<({List<CloudRun> runs, bool syncing})>((
      ref,
    ) async {
      ref.watch(extensionRevisionProvider);
      final tasks = ref.watch(cloudTasksProvider);
      final profile = await ref.watch(cloudSettingsProvider.future);
      if (profile == null) return (runs: const <CloudRun>[], syncing: false);
      if (profile.autoSync || profile.autoBackup) {
        final refresh = Timer(const Duration(seconds: 3), ref.invalidateSelf);
        ref.onDispose(refresh.cancel);
      }
      final current = await tasks(profile);
      return (
        runs: await current.log(),
        syncing: await current.hasActiveSync(),
      );
    });

final cloudCheckProvider =
    NotifierProvider<
      CloudConnectionCheck,
      ({CloudProfile profile, DavProblem? failure, DateTime at})?
    >(CloudConnectionCheck.new);

class CloudConnectionCheck
    extends
        Notifier<({CloudProfile profile, DavProblem? failure, DateTime at})?> {
  @override
  ({CloudProfile profile, DavProblem? failure, DateTime at})? build() => null;

  void record(CloudProfile profile, {DavProblem? failure}) {
    state = (profile: profile, failure: failure, at: DateTime.now());
  }

  void clear() => state = null;
}

class CloudSettings extends AsyncNotifier<CloudProfile?> {
  bool _saving = false;

  @override
  Future<CloudProfile?> build() => loadCloudProfile(securityChannel);

  Future<void> save(CloudProfile? profile) async {
    if (_saving) throw const DavFailure(DavProblem.busy);
    _saving = true;
    try {
      await writeCloudProfile(securityChannel, profile);
      if (!ref.mounted) return;
      if (profile == null) ref.read(cloudCheckProvider.notifier).clear();
      state = AsyncData(profile);
      await ref.read(extensionActionsProvider).runRecurring();
    } finally {
      _saving = false;
    }
  }
}
