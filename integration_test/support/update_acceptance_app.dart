import 'dart:convert';
import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/updates/application/update_controller.dart';
import 'package:accounting/features/updates/infrastructure/android_update.dart';
import 'package:accounting/features/updates/infrastructure/update_source.dart';
import 'package:accounting/features/updates/infrastructure/update_transport.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Test entry point for the Android system installer, with an isolated package
/// and an explicitly trusted loopback service. Release builds use lib/main.dart.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final identity = await const AndroidUpdate().identity();
  if (identity.package != 'dev.localfinance.accounting.updateqa') {
    throw StateError('Use the isolated update QA application ID');
  }
  final settings = await loadVisualSettings();
  runApp(
    ProviderScope(
      overrides: [
        nativePrivacyProvider.overrideWithValue(true),
        initialVisualSettingsProvider.overrideWithValue(settings),
        saveVisualSettingsProvider.overrideWithValue(saveVisualSettings),
        updateSourceProvider.overrideWithValue(
          UpdateSource(
            publicKey: const String.fromEnvironment('UPDATE_QA_PUBLIC_KEY'),
            sources: const ['https://127.0.0.1:45853/stable.json'],
            transport: _LoopbackTransport(),
          ),
        ),
      ],
      child: const AccountingApp(locale: Locale('zh'), initializeStorage: true),
    ),
  );
}

class _LoopbackTransport extends UpdateTransport {
  final SecurityContext _trust = SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificatesBytes(
      base64Decode(const String.fromEnvironment('UPDATE_QA_CERT')),
    );

  @override
  HttpClient client() => HttpClient(context: _trust)
    ..connectionTimeout = timeout
    ..autoUncompress = false;
}
