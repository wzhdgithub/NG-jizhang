import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/auto_entry/application/android_feature_lifecycle.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/security/presentation/privacy_gate.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void runAccountingApp({String? initialLocation}) {
  WidgetsFlutterBinding.ensureInitialized();
  if (defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  runApp(
    ProviderScope(
      overrides: [
        if (initialLocation == null &&
            defaultTargetPlatform == TargetPlatform.android)
          nativePrivacyProvider.overrideWithValue(true),
        if (initialLocation == null &&
            defaultTargetPlatform == TargetPlatform.android)
          productionRecurringProvider.overrideWithValue(true),
        if (initialLocation != null)
          prototypeModeProvider.overrideWithValue(true),
        if (initialLocation != null)
          initialLocationProvider.overrideWithValue(initialLocation),
      ],
      child: AccountingApp(
        initializeStorage:
            initialLocation == null &&
            defaultTargetPlatform == TargetPlatform.android,
      ),
    ),
  );
}

class AccountingApp extends ConsumerWidget {
  const AccountingApp({super.key, this.locale, this.initializeStorage = false});

  final Locale? locale;
  final bool initializeStorage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (initializeStorage) ref.watch(ledgerStorageReadyProvider);
    final secured = ref.watch(nativePrivacyProvider);
    final app = WidgetsApp.router(
      routerConfig: ref.watch(appRouterProvider),
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appName,
      color: AppTheme.seed,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          AppTheme(child: secured ? PrivacyGate(child: child!) : child!),
    );
    return initializeStorage
        ? AndroidFeatureLifecycle(child: _RecurringLifecycle(child: app))
        : app;
  }
}

class _RecurringLifecycle extends ConsumerStatefulWidget {
  const _RecurringLifecycle({required this.child});
  final Widget child;

  @override
  ConsumerState<_RecurringLifecycle> createState() =>
      _RecurringLifecycleState();
}

class _RecurringLifecycleState extends ConsumerState<_RecurringLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    recurringChannel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'refreshLedger') {
        refreshReplacedLedger(ref);
        await _refresh();
      }
      if (call.method == 'refreshBackups') {
        ref.invalidate(backupHistoryProvider);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(backupHistoryProvider);
      _refresh();
    }
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      await ref
          .read(extensionActionsProvider)
          .runRecurring(refreshExternal: true);
    } catch (_) {
      // Future launches and the scheduled Android job retry independently.
    }
  }

  @override
  void dispose() {
    recurringChannel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
