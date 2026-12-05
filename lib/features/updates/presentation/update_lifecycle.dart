import 'dart:async';

import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../application/update_controller.dart';
import '../infrastructure/android_update.dart';
import 'update_sheet.dart';

class UpdateLifecycle extends ConsumerStatefulWidget {
  const UpdateLifecycle({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<UpdateLifecycle> createState() => _UpdateLifecycleState();
}

class _UpdateLifecycleState extends ConsumerState<UpdateLifecycle>
    with WidgetsBindingObserver {
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.router.routerDelegate.addListener(_routeChanged);
    AndroidUpdate.channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'installationChanged') {
        ref
            .read(updateControllerProvider.notifier)
            .installationChanged(call.arguments as String);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        // The Launcher editor can use a second Flutter engine in the same app.
        if (await widgetChannel.invokeMethod<int>('configuration') != null) {
          return;
        }
      } on MissingPluginException {
        // Non-Android test hosts have no widget configuration Activity.
      }
      if (!mounted) return;
      await ref.read(updateControllerProvider.notifier).startup();
      if (!mounted) return;
      _pending = _canOffer(ref.read(updateControllerProvider).phase);
      _offer();
    });
  }

  bool _canOffer(UpdatePhase phase) => const <UpdatePhase>{
    UpdatePhase.available,
    UpdatePhase.downloading,
    UpdatePhase.verifying,
    UpdatePhase.ready,
  }.contains(phase);

  void _offer() {
    if (!_pending ||
        !mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ref.read(privacyControllerProvider).value?.locked != false) {
      return;
    }
    final delegate = widget.router.routerDelegate;
    final navigator = delegate.navigatorKey.currentState;
    if (navigator == null) return;
    if (!_canOffer(ref.read(updateControllerProvider).phase)) {
      _pending = false;
      return;
    }
    if (delegate.currentConfiguration.uri.path != '/' || navigator.canPop()) {
      return;
    }
    _pending = false;
    unawaited(
      ref.read(updatePromptProvider).show(navigator.context, navigator),
    );
  }

  void _routeChanged() {
    if (_pending) WidgetsBinding.instance.addPostFrameCallback((_) => _offer());
  }

  @override
  void didUpdateWidget(UpdateLifecycle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router == widget.router) return;
    oldWidget.router.routerDelegate.removeListener(_routeChanged);
    widget.router.routerDelegate.addListener(_routeChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _offer();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      privacyControllerProvider.select((state) => state.value?.locked),
      (_, locked) {
        if (locked == false) _routeChanged();
      },
    );
    return widget.child;
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    AndroidUpdate.channel.setMethodCallHandler(null);
    super.dispose();
  }
}
