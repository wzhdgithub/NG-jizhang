import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/app/theme/prism_strings.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/auto_entry/application/android_feature_lifecycle.dart';
import 'package:accounting/features/desktop_widgets/application/widget_lifecycle.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/security/presentation/privacy_gate.dart';
import 'package:accounting/features/updates/presentation/update_lifecycle.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> runAccountingApp({String? initialLocation}) async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'NG 记账 (GPL-3.0-only)',
    ], await rootBundle.loadString('LICENSE'));
    for (final (family, asset) in [
      ('Inter', 'Inter-OFL.txt'),
      ('Noto Sans SC', 'NotoSansSC-OFL.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString('assets/fonts/$asset'));
    }
  });
  final android = defaultTargetPlatform == TargetPlatform.android;
  final production = initialLocation == null && android;
  if (android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  final settings = production
      ? await loadVisualSettings()
      : defaultVisualSettings;
  runApp(
    ProviderScope(
      overrides: [
        if (production) nativePrivacyProvider.overrideWithValue(true),
        if (production) productionRecurringProvider.overrideWithValue(true),
        if (production)
          initialVisualSettingsProvider.overrideWithValue(settings),
        if (production)
          saveVisualSettingsProvider.overrideWithValue(saveVisualSettings),
        if (initialLocation != null)
          prototypeModeProvider.overrideWithValue(true),
        if (initialLocation != null)
          initialLocationProvider.overrideWithValue(initialLocation),
      ],
      child: AccountingApp(initializeStorage: production),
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
    final language = ref.watch(
      visualSettingsProvider.select((value) => value.language.code),
    );
    final router = ref.watch(appRouterProvider);
    final app = WidgetsApp.router(
      routerConfig: router,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appName,
      color: AppTheme.seed,
      locale: locale ?? (language == null ? null : Locale(language)),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        PrismStrings.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          AppTheme(child: secured ? PrivacyGate(child: child!) : child!),
    );
    return initializeStorage
        ? AndroidFeatureLifecycle(
            child: WidgetLifecycle(
              child: _RecurringLifecycle(
                child: UpdateLifecycle(router: router, child: app),
              ),
            ),
          )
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
        await _refresh(refreshExternal: false);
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

  Future<void> _refresh({bool refreshExternal = true}) async {
    if (!mounted) return;
    try {
      await ref
          .read(extensionActionsProvider)
          .runRecurring(refreshExternal: refreshExternal);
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
