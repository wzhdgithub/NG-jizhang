import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/app_theme.dart';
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
    return WidgetsApp.router(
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
      builder: (context, child) => AppTheme(child: child!),
    );
  }
}
