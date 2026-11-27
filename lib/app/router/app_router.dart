import 'package:accounting/app/bootstrap/environment_page.dart';
import 'package:accounting/design_system/prism/glass_probe_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const glassProbeRoute = 'glass-probe';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => EnvironmentPage(
          onCheckGlass: () => context.pushNamed(glassProbeRoute),
        ),
        routes: [
          GoRoute(
            name: glassProbeRoute,
            path: 'glass-check',
            builder: (context, state) => const GlassProbePage(),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
