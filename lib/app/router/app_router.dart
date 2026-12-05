import 'package:accounting/features/desktop_widgets/presentation/widgets_page.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/app/router/ledger_branches.dart';
import 'package:accounting/features/auto_entry/presentation/android_features_page.dart';
import 'package:accounting/features/auto_entry/presentation/capture_page.dart';
import 'package:accounting/features/backup/presentation/backup_page.dart';
import 'package:accounting/features/import_export/presentation/data_exchange_page.dart';
import 'package:accounting/features/security/presentation/privacy_page.dart';
import 'package:accounting/features/settings/presentation/about_page.dart';
import 'package:accounting/features/settings/presentation/storage_page.dart';
import 'package:accounting/features/sync/presentation/cloud_page.dart';
import 'package:accounting/features/sync/presentation/cloud_configuration.dart';
import 'package:accounting/app/router/ledger_shell.dart';
import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/glass_playground_page.dart';
import 'package:accounting/design_system/prism/glass_probe_page.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/statistics_page.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/activity_browse_page.dart';
import 'package:accounting/features/ledger/presentation/book_management_page.dart';
import 'package:accounting/features/ledger/presentation/category_management_page.dart';
import 'package:accounting/features/ledger/presentation/tag_management_page.dart';
import 'package:accounting/features/ledger/presentation/wallet_management_page.dart';
import 'package:accounting/features/ledger/presentation/entry_details_page.dart';
import 'package:accounting/features/ledger/presentation/entry_sheet.dart';
import 'package:accounting/features/ledger/presentation/extension_library_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/features/prototype/accounts/accounts_page.dart';
import 'package:accounting/features/prototype/entry/quick_entry_page.dart';
import 'package:accounting/features/prototype/insights/insights_page.dart';
import 'package:accounting/features/prototype/ledger/dashboard_page.dart';
import 'package:accounting/features/prototype/ledger/ledger_routes.dart';
import 'package:accounting/features/prototype/profile/profile_page.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final initialLocationProvider = Provider<String>((ref) => '/');

final prototypeModeProvider = Provider<bool>((ref) => false);

final appRouterProvider = Provider<GoRouter>((ref) {
  final preview = !kReleaseMode && ref.watch(prototypeModeProvider);
  final router = GoRouter(
    initialLocation: ref.watch(initialLocationProvider),
    routes: [
      StatefulShellRoute(
        navigatorContainerBuilder: (context, navigation, branches) =>
            LedgerBranches(index: navigation.currentIndex, branches: branches),
        pageBuilder: (context, state, navigation) => NoTransitionPage<void>(
          key: state.pageKey,
          child: LedgerShell(navigation: navigation, preview: preview),
        ),
        branches: [
          _branch(
            '/',
            preview ? const DashboardPage() : const LiveDashboardPage(),
          ),
          _branch(
            '/statistics',
            preview ? const InsightsPage() : const StatisticsPage(),
          ),
          _branch(
            '/assets',
            preview ? const AccountsPage() : const LedgerPortfolioPage(),
          ),
          _branch(
            '/profile',
            preview ? const ProfilePage() : const LiveProfilePage(),
          ),
        ],
      ),
      GoRoute(
        path: '/entry',
        pageBuilder: (context, state) => _page(
          context,
          state,
          preview
              ? const QuickEntryPage()
              : EntrySheet(
                  from: state.uri.queryParameters['from'],
                  to: state.uri.queryParameters['to'],
                  book: state.uri.queryParameters['book'],
                  initialKind: switch (state.uri.queryParameters['kind']) {
                    'expense' => TransactionKind.expense,
                    'income' => TransactionKind.income,
                    'transfer' => TransactionKind.transfer,
                    _ => null,
                  },
                ),
          sheet: true,
        ),
      ),
      if (!kReleaseMode) ...[
        _route('/entry-preview', const QuickEntryPage(), sheet: true),
        _route('/playground', const GlassPlaygroundPage()),
        _route('/glass-check', const GlassProbePage()),
      ],
      if (!preview) ...[
        _route('/about', const AboutPage()),
        _route('/preferences', const AppearanceSettingsPage()),
        _route('/storage', const StoragePage()),
        _route('/licenses', const AppLicensesPage()),
        _route('/privacy', const PrivacyPage()),
        _route('/android', const AndroidFeaturesPage()),
        GoRoute(
          path: '/widgets',
          pageBuilder: (context, state) => _page(
            context,
            state,
            WidgetsPage(
              initialId: int.tryParse(
                state.uri.queryParameters['instance'] ?? '',
              ),
              initialKind: state.uri.queryParameters['kind'],
              host: state.uri.queryParameters['host'] == 'true',
            ),
          ),
        ),
        GoRoute(
          path: '/capture',
          pageBuilder: (context, state) => _page(
            context,
            state,
            CapturePage(book: state.uri.queryParameters['book']),
          ),
        ),
        _route('/backups', const BackupPage()),
        GoRoute(
          path: '/webdav',
          pageBuilder: (context, state) =>
              _page(context, state, const CloudPage()),
          routes: [_route('connection', const CloudConfigurationPage())],
        ),
        _route('/data-exchange', const DataExchangePage()),
        _route(
          '/recurring',
          const ExtensionLibraryPage(ExtensionLibrary.recurring),
        ),
        _route(
          '/templates',
          const ExtensionLibraryPage(ExtensionLibrary.templates),
        ),
        _route(
          '/reimbursements',
          const ExtensionLibraryPage(ExtensionLibrary.reimbursements),
        ),
        _route('/budget', const LedgerBudgetPage()),
        _route('/books', const BookManagementPage()),
        _route('/categories', const CategoryManagementPage()),
        _route('/tags', const TagManagementPage()),
        GoRoute(
          path: '/activity',
          pageBuilder: (context, state) => _page(
            context,
            state,
            ActivityBrowsePage(
              initialFilter: state.extra is ActivityFilter
                  ? state.extra as ActivityFilter
                  : null,
              accountId: state.uri.queryParameters['account'],
              showCalendar: state.uri.queryParameters['calendar'] == 'true',
              global: state.uri.queryParameters['global'] == 'true',
            ),
          ),
        ),
        GoRoute(
          path: '/wallet/:id',
          pageBuilder: (context, state) => _page(
            context,
            state,
            WalletDetailsPage(id: state.pathParameters['id']!),
          ),
        ),
        GoRoute(
          path: '/details/:id',
          pageBuilder: (context, state) {
            final launch = state.extra;
            return _page(
              context,
              state,
              LiveEntryDetailsPage(
                id: state.pathParameters['id']!,
                launch: launch is LedgerDetailsLaunch ? launch : null,
              ),
              origin: launch is LedgerDetailsLaunch ? launch.origin : null,
              background: (context) => context.tones.background,
            );
          },
        ),
        for (final (path, mode) in [
          ('/edit/:id', EditorMode.edit),
          ('/copy/:id', EditorMode.copy),
          ('/refund/:id', EditorMode.refund),
          ('/capture/review/:id', EditorMode.capture),
        ])
          GoRoute(
            path: path,
            pageBuilder: (context, state) => _page(
              context,
              state,
              EntrySheet(
                mode: mode,
                id: state.pathParameters['id'],
                book: mode == EditorMode.capture
                    ? state.uri.queryParameters['book']
                    : null,
                from: mode == EditorMode.capture
                    ? state.uri.queryParameters['original']
                    : null,
              ),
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

LedgerPage<bool> _page(
  BuildContext context,
  GoRouterState state,
  Widget child, {
  bool sheet = false,
  LedgerTransitionOrigin? origin,
  Color Function(BuildContext)? background,
}) => LedgerPage<bool>(
  key: state.pageKey,
  child: child,
  sheet: sheet,
  barrierLabel: sheet ? context.strings.close : null,
  origin: origin,
  background: background,
  duration: LedgerMotion.duration(context, LedgerMotion.emphasized),
  reverseDuration: LedgerMotion.duration(context, LedgerMotion.standard),
);
