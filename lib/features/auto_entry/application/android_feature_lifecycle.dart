import 'dart:async';

import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AndroidFeatureLifecycle extends ConsumerStatefulWidget {
  const AndroidFeatureLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AndroidFeatureLifecycle> createState() =>
      _AndroidFeatureLifecycleState();
}

class _AndroidFeatureLifecycleState
    extends ConsumerState<AndroidFeatureLifecycle>
    with WidgetsBindingObserver {
  bool _reading = false;
  bool _again = false;
  String? _pendingLaunch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    androidFeatureChannel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted) {
        ref.invalidate(androidFeatureStateProvider);
        await _refresh();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_refresh());
        unawaited(_credit());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(androidFeatureStateProvider);
      unawaited(_refresh());
      unawaited(_credit());
    }
  }

  bool get _ready =>
      mounted &&
      (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) &&
      ref.read(privacyControllerProvider).value?.locked == false;

  Future<void> _refresh() async {
    if (!_ready) return;
    if (_reading) {
      _again = true;
      return;
    }
    _reading = true;
    try {
      do {
        _again = false;
        final deferred = _pendingLaunch;
        _pendingLaunch ??= await androidFeatureChannel.invokeMethod<String>(
          'takeLaunch',
        );
        if (!_ready) break;
        final action = _pendingLaunch;
        _pendingLaunch = null;
        if (action != null) {
          // Native targets are an explicit enum. System input cannot set routes or amounts.
          final router = ref.read(appRouterProvider);
          final path = router.state.matchedLocation;
          switch (action) {
            case 'entry':
              if (path != '/entry') unawaited(router.push('/entry'));
            case 'capture':
              if (!path.startsWith('/capture')) {
                unawaited(router.push('/capture'));
              }
            case 'assets':
              router.go('/assets');
          }
        }
        if (deferred != null) _again = true;
        if (_ready) await ref.read(androidFeaturesProvider).receive();
      } while (_again && _ready);
    } catch (_) {
      // The native queue is acknowledged only after the database commit.
      // Reopening the app can retry an interrupted transfer.
    } finally {
      _reading = false;
    }
  }

  Future<void> _credit() async {
    if (!mounted) return;
    try {
      await ref.read(androidFeaturesProvider).syncCreditReminders();
    } catch (_) {
      // The next catalog change or resume reconciles settings.
    }
  }

  @override
  void dispose() {
    androidFeatureChannel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      privacyControllerProvider.select((state) => state.value?.locked),
      (_, locked) {
        if (locked == false) unawaited(_refresh());
      },
    );
    ref.listen(catalogRevisionProvider, (_, _) => unawaited(_credit()));
    return widget.child;
  }
}
