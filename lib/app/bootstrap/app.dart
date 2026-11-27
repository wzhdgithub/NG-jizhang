import 'dart:async';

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
          initialLocationProvider.overrideWithValue(initialLocation),
      ],
      child: const AccountingApp(),
    ),
  );
}

class AccountingApp extends ConsumerWidget {
  const AccountingApp({super.key, this.locale});

  final Locale? locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
