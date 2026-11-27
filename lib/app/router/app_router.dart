import 'package:accounting/app/router/ledger_branches.dart';
import 'package:accounting/app/router/ledger_shell.dart';
import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/glass_playground_page.dart';
import 'package:accounting/design_system/prism/glass_probe_page.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/presentation/entry_details_page.dart';
import 'package:accounting/features/ledger/presentation/entry_sheet.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/prototype/accounts/accounts_page.dart';
import 'package:accounting/features/prototype/entry/quick_entry_page.dart';
import 'package:accounting/features/prototype/insights/insights_page.dart';
import 'package:accounting/features/prototype/ledger/dashboard_page.dart';
import 'package:accounting/features/prototype/ledger/ledger_routes.dart';
import 'package:accounting/features/prototype/profile/profile_page.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final initialLocationProvider = Provider<String>((ref) => '/');

final prototypeModeProvider = Provider<bool>((ref) => false);

final appRouterProvider = Provider<GoRouter>((ref) {
  final preview = ref.watch(prototypeModeProvider);
  final router = GoRouter(
    initialLocation: ref.watch(initialLocationProvider),
    routes: [
      StatefulShellRoute(
        navigatorContainerBuilder: (context, navigation, branches) =>
            LedgerBranches(index: navigation.currentIndex, branches: branches),
        builder: (context, state, navigation) =>
            LedgerShell(navigation: navigation, preview: preview),
        branches: [
          _branch(
            '/',
            preview ? const DashboardPage() : const LiveDashboardPage(),
          ),
          _branch(
            '/statistics',
            preview ? const InsightsPage() : const LiveStatisticsPage(),
          ),
          _branch(
            '/assets',
            preview ? const AccountsPage() : const LiveAssetsPage(),
          ),
          _branch(
            '/profile',
            preview ? const ProfilePage() : const LiveProfilePage(),
          ),
        ],
      ),
      _route(
        '/entry',
        preview ? const QuickEntryPage() : const EntrySheet(),
        sheet: true,
      ),
      _route('/entry-preview', const QuickEntryPage(), sheet: true),
      _route('/playground', const GlassPlaygroundPage()),
      _route('/glass-check', const GlassProbePage()),
      if (!preview) ...[
        _route('/recycle', const RecyclePage()),
        GoRoute(
          path: '/details/:id',
          pageBuilder: (context, state) => _page(
            context,
            state,
            LiveEntryDetailsPage(id: state.pathParameters['id']!),
          ),
        ),
        for (final (path, mode) in [
          ('/edit/:id', EditorMode.edit),
          ('/refund/:id', EditorMode.refund),
        ])
          GoRoute(
            path: path,
            pageBuilder: (context, state) => _page(
              context,
              state,
              EntrySheet(mode: mode, id: state.pathParameters['id']),
              sheet: true,
            ),
          ),
      ] else ...[
        _route('/budget', const BudgetPage()),
        _route('/search', const SearchEntriesPage()),
        GoRoute(
          path: '/details/:id',
          redirect: (context, state) =>
              SampleEntry.values.any(
                (entry) => entry.name == state.pathParameters['id'],
              )
              ? null
              : '/',
          pageBuilder: (context, state) => _page(
            context,
            state,
            EntryDetailsPage(
              entry: SampleEntry.values.byName(state.pathParameters['id']!),
            ),
          ),
        ),
        GoRoute(
          path: '/activity/:day',
          redirect: (context, state) {
            final day = int.tryParse(state.pathParameters['day']!);
            return day != null && day >= 1 && day <= 30 ? null : '/';
          },
          pageBuilder: (context, state) => _page(
            context,
            state,
            DayActivityPage(day: int.parse(state.pathParameters['day']!)),
          ),
        ),
        GoRoute(
          path: '/accounts/:id',
          redirect: (context, state) =>
              SampleAccount.values.any(
                (account) => account.name == state.pathParameters['id'],
              )
              ? null
              : '/',
          pageBuilder: (context, state) => _page(
            context,
            state,
            AccountDetailsPage(
              account: SampleAccount.values.byName(state.pathParameters['id']!),
            ),
          ),
        ),
      ],
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

StatefulShellBranch _branch(String path, Widget child) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: path,
      pageBuilder: (context, state) =>
          NoTransitionPage(key: state.pageKey, child: child),
    ),
  ],
);

GoRoute _route(String path, Widget child, {bool sheet = false}) => GoRoute(
  path: path,
  pageBuilder: (context, state) => _page(context, state, child, sheet: sheet),
);

CustomTransitionPage<bool> _page(
  BuildContext context,
  GoRouterState state,
  Widget child, {
  bool sheet = false,
}) => CustomTransitionPage<bool>(
  key: state.pageKey,
  child: child,
  opaque: !sheet,
  barrierDismissible: sheet,
  barrierColor: sheet ? const Color(0x720B1711) : null,
  barrierLabel: sheet ? context.strings.close : null,
  transitionDuration: LedgerMotion.duration(context, LedgerMotion.route),
  reverseTransitionDuration: LedgerMotion.duration(context, LedgerMotion.exit),
  transitionsBuilder: (context, animation, secondaryAnimation, child) =>
      LedgerTransition(animation: animation, sheet: sheet, child: child),
);
