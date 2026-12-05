import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/update_manifest.dart';
import '../infrastructure/android_update.dart';
import '../infrastructure/update_download.dart';
import '../infrastructure/update_source.dart';

final androidUpdateProvider = Provider((ref) => const AndroidUpdate());
final appIdentityProvider = FutureProvider(
  (ref) => ref.watch(androidUpdateProvider).identity(),
);
final updateSourceProvider = Provider((ref) => UpdateSource.production);
final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

enum UpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  verifying,
  ready,
  permission,
  installing,
  confirmation,
  failed,
}

class UpdateState {
  const UpdateState(
    this.phase, {
    this.update,
    this.issue,
    this.progress,
    this.auto = true,
    this.wifiDownload = false,
    this.preferred = UpdateOrigin.automatic,
    this.origin = UpdateOrigin.automatic,
  });
  final UpdatePhase phase;
  final UpdateManifest? update;
  final UpdateIssue? issue;
  final DownloadProgress? progress;
  final bool auto;
  final bool wifiDownload;
  final UpdateOrigin preferred;
  final UpdateOrigin origin;

  bool get transferActive =>
      phase == UpdatePhase.downloading || phase == UpdatePhase.verifying;
  bool get installationActive =>
      phase == UpdatePhase.installing || phase == UpdatePhase.confirmation;

  UpdateState withSettings({
    bool? auto,
    bool? wifiDownload,
    UpdateOrigin? preferred,
  }) => UpdateState(
    phase,
    update: update,
    issue: issue,
    progress: progress,
    auto: auto ?? this.auto,
    wifiDownload: wifiDownload ?? this.wifiDownload,
    preferred: preferred ?? this.preferred,
    origin: origin,
  );
}

class UpdateController extends Notifier<UpdateState> {
  late final AndroidUpdate _platform;
  late final UpdateSource _source;
  late final Future<Map<String, Object?>> _prefs;
  Future<void>? _checking;
  Future<void>? _cacheCleanup;
  UpdateDownload? _download;
  File? _apk;
  bool _startupDone = false;
  bool _savingAuto = false;
  bool _savingSkip = false;
  bool _clearing = false;
  UpdateOrigin _origin = UpdateOrigin.automatic;

  @override
  UpdateState build() {
    _platform = ref.read(androidUpdateProvider);
    _source = ref.read(updateSourceProvider);
    _prefs = _load();
    ref.onDispose(() => _download?.cancel());
    return const UpdateState(UpdatePhase.idle);
  }

  Future<Map<String, Object?>> _load() async {
    Map<String, Object?> values;
    try {
      values = await _platform.settings();
    } catch (_) {
      values = {};
    }
    _origin =
        UpdateOrigin.values.asNameMap()[values['sourceOrigin']] ??
        UpdateOrigin.automatic;
    if (ref.mounted) {
      state = state.withSettings(
        auto: values['auto'] != false,
        wifiDownload: values['wifiDownload'] == true,
        preferred:
            UpdateOrigin.values.asNameMap()[values['preferred']] ??
            UpdateOrigin.automatic,
      );
    }
    return values;
  }

  void _set(
    UpdatePhase phase, {
    UpdateManifest? update,
    UpdateIssue? issue,
    DownloadProgress? progress,
  }) {
    if (ref.mounted) {
      state = UpdateState(
        phase,
        update: update,
        issue: issue,
        progress: progress,
        auto: state.auto,
        wifiDownload: state.wifiDownload,
        preferred: state.preferred,
        origin: _origin,
      );
    }
  }

  Future<void> setAuto(bool enabled) async {
    if (_savingAuto) return;
    _savingAuto = true;
    try {
      final prefs = await _prefs;
      await _platform.save({'auto': enabled});
      prefs['auto'] = enabled;
      if (ref.mounted) state = state.withSettings(auto: enabled);
    } finally {
      _savingAuto = false;
    }
  }

  Future<void> setWifiDownload(bool enabled) async {
    final prefs = await _prefs;
    await _platform.save({'wifiDownload': enabled});
    prefs['wifiDownload'] = enabled;
    if (ref.mounted) state = state.withSettings(wifiDownload: enabled);
  }

  Future<void> selectSource(UpdateOrigin preferred) async {
    final prefs = await _prefs;
    await _platform.save({'preferred': preferred.name});
    prefs['preferred'] = preferred.name;
    if (ref.mounted) {
      state = state.withSettings(preferred: preferred);
      await checkManually();
    }
  }

  Future<void> startup() async {
    if (_startupDone) return;
    _startupDone = true;
    await _prefs;
    if (!ref.mounted) return;
    if (!state.auto) {
      try {
        await _prepareDownload();
        if ((await _prefs)['envelope'] case final String envelope) {
          final identity = await ref.read(appIdentityProvider.future);
          final cached = await _source.verify(
            envelope,
            identity.package,
            supportedAbis: identity.supportedAbis,
          );
          await _pruneDownload(cached, identity.build);
        }
      } catch (_) {
        // Local cache maintenance is best effort.
      }
      return;
    }
    await _check(manual: false);
    if (ref.mounted &&
        state.wifiDownload &&
        state.phase == UpdatePhase.available) {
      unawaited(download(automatic: true));
    }
  }

  Future<void> _prepareDownload() async {
    if (_download == null) {
      final directory = await _platform.directory();
      _download ??= UpdateDownload(
        directory,
        _platform.freeBytes,
        transport: _source.transport,
      );
    }
    await (_cacheCleanup ??= _cleanCache(_download!));
  }

  Future<void> _cleanCache(UpdateDownload download) async {
    try {
      await download.clean();
    } on FileSystemException {
      // Cleanup failure does not prevent a network check.
    }
  }

  Future<bool> clearCache() async {
    if (_clearing ||
        _checking != null ||
        state.transferActive ||
        state.installationActive ||
        state.phase == UpdatePhase.permission) {
      return false;
    }
    _clearing = true;
    try {
      await _prepareDownload();
      _apk = null;
      if (state.phase == UpdatePhase.ready) {
        _set(UpdatePhase.available, update: state.update);
      }
      await _download!.clean(discard: true);
      return true;
    } finally {
      _clearing = false;
    }
  }

  Future<void> checkManually() async {
    final inFlight = _checking;
    if (inFlight != null) {
      await inFlight;
      // A manual check during an initial automatic check uses its live result,
      // but refreshes if that automatic check only read the cached result.
      if (!_usedCache) return;
    }
    if (ref.mounted &&
        !state.transferActive &&
        !state.installationActive &&
        state.phase != UpdatePhase.permission) {
      await _check(manual: true);
    }
  }

  bool _usedCache = false;

  Future<void> _check({required bool manual}) {
    if (_clearing) return Future.value();
    if (_checking case final pending?) return pending;
    return _checking = _runCheck(manual).whenComplete(() => _checking = null);
  }

  Future<void> _runCheck(bool manual) async {
    _usedCache = false;
    final previousApk = _apk;
    final previousManifest = state.update;
    _set(UpdatePhase.checking);
    try {
      final prefs = await _prefs;
      final identity = await ref.read(appIdentityProvider.future);
      await _prepareDownload();

      UpdateManifest? cached;
      if (prefs['envelope'] case final String envelope) {
        try {
          cached = await _source.verify(
            envelope,
            identity.package,
            supportedAbis: identity.supportedAbis,
          );
        } on UpdateException {
          // Expired trust configuration or a bad cache is refreshed from HTTPS.
        }
      }
      if (cached != null && cached.versionCode <= identity.build) {
        await _pruneDownload(cached, identity.build);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final lastAttempt = prefs['lastAttempt'] as int?;
      final recent =
          lastAttempt != null &&
          now >= lastAttempt &&
          now - lastAttempt < const Duration(hours: 12).inMilliseconds;
      UpdateManifest? manifest;
      if (!manual && recent) {
        _usedCache = true;
        if (prefs['lastSuccess'] != true) {
          _set(UpdatePhase.idle);
          return;
        }
        manifest = cached;
      }
      if (manifest == null) {
        _usedCache = false;
        await _saveCache(prefs, {'lastAttempt': now, 'lastSuccess': false});
        final result = await _source.fetch(
          identity.package,
          previous: cached,
          supportedAbis: identity.supportedAbis,
          preferred: state.preferred,
        );
        manifest = result.manifest;
        _origin = UpdateOrigin.of(result.endpoint);
        await _saveCache(prefs, {
          'envelope': result.envelope,
          'sourceOrigin': _origin.name,
          'lastSuccess': true,
        });
      }
      _apk = null;
      await _pruneDownload(manifest, identity.build);
      if (manifest.versionCode <= identity.build) {
        _set(UpdatePhase.current);
      } else if (manifest.minimumSdk > identity.sdk) {
        _set(UpdatePhase.failed, issue: UpdateIssue.incompatible);
      } else if (!manual &&
          ((prefs['skipped'] == manifest.versionCode &&
                  !manifest.requiresUpdate(identity.build)) ||
              (prefs['snoozedCode'] == manifest.versionCode &&
                  (prefs['snoozedUntil'] as int? ?? 0) > now))) {
        _set(UpdatePhase.idle);
      } else {
        final ready =
            previousManifest?.sha256 == manifest.sha256 &&
            previousApk != null &&
            await previousApk.exists();
        _apk = ready ? previousApk : null;
        _set(
          ready ? UpdatePhase.ready : UpdatePhase.available,
          update: manifest,
        );
      }
    } on UpdateException catch (error) {
      _set(UpdatePhase.failed, issue: error.issue, update: previousManifest);
    } catch (_) {
      _set(
        UpdatePhase.failed,
        issue: UpdateIssue.unavailable,
        update: previousManifest,
      );
    }
  }

  Future<void> _pruneDownload(
    UpdateManifest manifest,
    int installedBuild,
  ) async {
    try {
      await _download!.clean(
        keep: manifest.sha256,
        discard: manifest.versionCode <= installedBuild,
      );
    } on FileSystemException {
      // Local cache maintenance must not prevent checking for updates.
    }
  }

  Future<void> _saveCache(
    Map<String, Object?> prefs,
    Map<String, Object?> values,
  ) async {
    prefs.addAll(values);
    try {
      await _platform.save(values);
    } catch (_) {
      // Cache persistence is optional for a manual check.
    }
  }

  Future<void> skip(UpdateManifest update) async {
    if (_savingSkip ||
        state.phase != UpdatePhase.available ||
        state.update != update) {
      return;
    }
    _savingSkip = true;
    try {
      final identity = await ref.read(appIdentityProvider.future);
      if (update.requiresUpdate(identity.build)) return;
      final prefs = await _prefs;
      await _platform.save({'skipped': update.versionCode});
      prefs['skipped'] = update.versionCode;
      if (state.update == update && state.phase == UpdatePhase.available) {
        _set(UpdatePhase.idle);
      }
    } finally {
      _savingSkip = false;
    }
  }

  Future<void> later(UpdateManifest update) async {
    final prefs = await _prefs;
    final values = {
      'snoozedCode': update.versionCode,
      'snoozedUntil': DateTime.now()
          .add(const Duration(hours: 12))
          .millisecondsSinceEpoch,
    };
    await _platform.save(values);
    prefs.addAll(values);
  }

  Future<void> download({bool automatic = false}) async {
    final update = state.update;
    final download = _download;
    if (_clearing ||
        update == null ||
        download == null ||
        (state.phase != UpdatePhase.available &&
            state.phase != UpdatePhase.failed)) {
      return;
    }
    if (automatic) {
      try {
        if (!await _platform.isWifi() ||
            !ref.mounted ||
            state.phase != UpdatePhase.available ||
            state.update != update) {
          return;
        }
      } catch (_) {
        return;
      }
    }
    _apk = null;
    _set(UpdatePhase.downloading, update: update);
    try {
      _apk = await download.run(
        update,
        permitted: automatic ? _platform.isWifi : null,
        preferred: state.preferred,
        onSource: (url) {
          _origin = UpdateOrigin.of(url);
          _set(UpdatePhase.downloading, update: update);
        },
        progress: (value) =>
            _set(UpdatePhase.downloading, update: update, progress: value),
        verifying: () => _set(UpdatePhase.verifying, update: update),
        verifyPackage: (file) => _platform.verify(file, update),
      );
      _set(UpdatePhase.ready, update: update);
    } on UpdateException catch (error) {
      _set(UpdatePhase.failed, update: update, issue: error.issue);
    } catch (_) {
      _set(UpdatePhase.failed, update: update, issue: UpdateIssue.unavailable);
    }
  }

  void cancelDownload() {
    if (state.transferActive) _download?.cancel();
  }

  Future<void> install() async {
    final file = _apk;
    final update = state.update;
    if (_clearing ||
        update == null ||
        file == null ||
        state.transferActive ||
        state.installationActive ||
        state.phase == UpdatePhase.permission) {
      return;
    }
    _set(UpdatePhase.installing, update: update);
    try {
      if (!await _platform.canInstall()) {
        _set(UpdatePhase.permission, update: update);
        return;
      }
      await _platform.install(file, update);
    } on UpdateException catch (error) {
      if (error.issue == UpdateIssue.integrity ||
          error.issue == UpdateIssue.storage) {
        _apk = null;
      }
      _set(UpdatePhase.failed, update: update, issue: error.issue);
    } catch (_) {
      _set(UpdatePhase.failed, update: update, issue: UpdateIssue.installer);
    }
  }

  bool get hasApk => _apk != null;
  bool _askingPermission = false;

  Future<void> requestPermission() async {
    final update = state.update;
    if (state.phase != UpdatePhase.permission || _askingPermission) return;
    _askingPermission = true;
    try {
      final allowed = await _platform.requestPermission();
      _set(
        allowed ? UpdatePhase.ready : UpdatePhase.failed,
        update: update,
        issue: allowed ? null : UpdateIssue.permission,
      );
    } catch (_) {
      _set(UpdatePhase.failed, update: update, issue: UpdateIssue.permission);
    } finally {
      _askingPermission = false;
    }
  }

  void installationChanged(String status) {
    if (!state.installationActive) return;
    final update = state.update;
    switch (status) {
      case 'confirmation':
        _set(UpdatePhase.confirmation, update: update);
      case 'installing':
        _set(UpdatePhase.installing, update: update);
      case 'success':
        _apk = null;
        _set(UpdatePhase.current);
      default:
        _set(
          UpdatePhase.failed,
          update: update,
          issue:
              UpdateIssue.values.asNameMap()[status] ?? UpdateIssue.installer,
        );
    }
  }

  Future<void> confirmInstall() async {
    if (state.phase != UpdatePhase.confirmation) return;
    _set(UpdatePhase.installing, update: state.update);
    try {
      await _platform.confirm();
    } catch (_) {
      installationChanged('installer');
    }
  }

  Future<void> cancelInstall() async {
    if (state.phase != UpdatePhase.confirmation) return;
    _set(UpdatePhase.installing, update: state.update);
    try {
      await _platform.abandon();
      installationChanged('cancelled');
    } catch (_) {
      installationChanged('installer');
    }
  }
}
