import 'dart:async';

import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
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
            default:
              final uri = Uri.tryParse(action);
              if (action.startsWith('widget-config:')) {
                final id = int.tryParse(
                  action.substring('widget-config:'.length),
                );
                if (id != null && path != '/widgets') {
                  unawaited(router.push('/widgets?instance=$id&host=true'));
                }
              } else if (uri?.scheme == 'widget' &&
                  action.startsWith('widget:ledger-widget://')) {
                final target = Uri.tryParse(action.substring('widget:'.length));
                if (target != null) _openWidget(target);
              }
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

  void _openWidget(Uri target) {
    if (target.pathSegments.length != 2) return;
    final id = int.tryParse(target.pathSegments.first);
    final action = target.pathSegments.last;
    final router = ref.read(appRouterProvider);
    final path = router.state.matchedLocation;
    final rawBook = target.queryParameters['book'];
    final book = rawBook != null && rawBook.length <= 120 ? rawBook : null;
    switch (action) {
      case 'entry':
      case 'expense':
      case 'income':
      case 'transfer':
        if (path != '/entry') {
          unawaited(
            router.push(
              Uri(
                path: '/entry',
                queryParameters: book == null && action == 'entry'
                    ? null
                    : {'book': ?book, if (action != 'entry') 'kind': action},
              ).toString(),
            ),
          );
        }
      case 'capture':
        if (!path.startsWith('/capture')) {
          unawaited(
            router.push(
              Uri(
                path: '/capture',
                queryParameters: {'book': ?book},
              ).toString(),
            ),
          );
        }
      case 'assets':
        router.go('/assets');
      case 'statistics':
        router.go('/statistics');
      case 'budget':
        if (path != '/budget') unawaited(router.push('/budget'));
      case 'recent':
        if (path != '/activity') {
          unawaited(
            router.push('/activity', extra: ActivityFilter(bookId: book)),
          );
        }
      case 'detail':
        final bill = target.queryParameters['bill'];
        if (bill != null && RegExp(r'^[a-zA-Z0-9_-]{1,120}$').hasMatch(bill)) {
          unawaited(router.push('/details/$bill'));
        }
      case 'manage':
        if (id != null && path != '/widgets') {
          unawaited(router.push('/widgets?instance=$id'));
        }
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
