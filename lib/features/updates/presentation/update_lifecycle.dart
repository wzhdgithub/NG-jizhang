import 'dart:async';

import 'package:accounting/features/security/application/privacy_controller.dart';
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
    AndroidUpdate.channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'installationChanged') {
        ref
            .read(updateControllerProvider.notifier)
            .installationChanged(call.arguments as String);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await ref.read(updateControllerProvider.notifier).startup();
      if (!mounted) return;
      _pending =
          ref.read(updateControllerProvider).phase == UpdatePhase.available;
      _offer();
    });
  }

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
    _pending = false;
    if (delegate.currentConfiguration.uri.path != '/' ||
        navigator.canPop() ||
        ref.read(updateControllerProvider).phase != UpdatePhase.available) {
      return;
    }
    unawaited(
      ref.read(updatePromptProvider).show(navigator.context, navigator),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _offer();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(privacyControllerProvider, (_, _) {
      if (_pending) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _offer());
      }
    });
    return widget.child;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AndroidUpdate.channel.setMethodCallHandler(null);
    super.dispose();
  }
}
