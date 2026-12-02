import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Appearance { system, light, dark }

enum GlassMode { automatic, standard, ultra, off }

enum LedgerLanguage {
  system(null),
  chinese('zh'),
  english('en');

  const LedgerLanguage(this.code);
  final String? code;
}

const appearanceChannel = MethodChannel(
  'dev.localfinance.accounting/appearance',
);

final systemMotionScaleProvider = StreamProvider<double>((ref) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return const Stream.empty();
  }
  return const EventChannel('dev.localfinance.accounting/motion-scale')
      .receiveBroadcastStream()
      .map((value) {
        final scale = (value as num).toDouble();
        return scale.isFinite ? scale.clamp(0, 10).toDouble() : 1.0;
      })
      .distinct();
});

typedef DeviceAppearance = ({Color? accent, bool lowMemory});

final deviceAppearanceProvider = FutureProvider<DeviceAppearance>((ref) async {
  try {
    final data = await appearanceChannel.invokeMapMethod<String, Object?>(
      'appearance',
    );
    final value = data?['accent'] as int?;
    return (
      accent: value == null ? null : Color(value),
      lowMemory: data?['lowMemory'] == true,
    );
  } on MissingPluginException {
    return (accent: null, lowMemory: false);
  } on PlatformException {
    return (accent: null, lowMemory: false);
  }
});

final visualSettingsProvider =
    NotifierProvider<VisualSettingsController, VisualSettings>(
      VisualSettingsController.new,
    );

typedef VisualSettings = ({
  Appearance appearance,
  GlassMode glass,
  bool dynamicColor,
  bool reduceMotion,
  bool haptics,
  int color,
  LedgerLanguage language,
  Map<String, String> accounts,
});

const defaultVisualSettings = (
  appearance: Appearance.system,
  glass: GlassMode.automatic,
  dynamicColor: false,
  reduceMotion: false,
  haptics: true,
  color: 0xFF276651,
  language: LedgerLanguage.system,
  accounts: <String, String>{},
);

final initialVisualSettingsProvider = Provider<VisualSettings>(
  (ref) => defaultVisualSettings,
);
final saveVisualSettingsProvider =
    Provider<Future<void> Function(VisualSettings)>((ref) => (_) async {});

VisualSettings decodeVisualSettings(String? stored) {
  if (stored == null) return defaultVisualSettings;
  try {
    final json = jsonDecode(stored);
    if (json is! Map<String, dynamic>) return defaultVisualSettings;
    T readEnum<T extends Enum>(List<T> values, String key, T fallback) =>
        values.where((value) => value.name == json[key]).firstOrNull ??
        fallback;
    final color = json['color'];
    final accounts = json['accounts'];
    return (
      appearance: readEnum(Appearance.values, 'appearance', Appearance.system),
      glass: readEnum(GlassMode.values, 'glass', GlassMode.automatic),
      dynamicColor: json['dynamicColor'] == true,
      reduceMotion: json['reduceMotion'] == true,
      haptics: json['haptics'] != false,
      color: color is int && color >= 0xff000000 && color <= 0xffffffff
          ? color
          : defaultVisualSettings.color,
      language: readEnum(
        LedgerLanguage.values,
        'language',
        LedgerLanguage.system,
      ),
      accounts: Map.unmodifiable({
        if (accounts is Map<String, dynamic>)
          for (final item in accounts.entries)
            if (item.value is String) item.key: item.value as String,
      }),
    );
  } on FormatException {
    return defaultVisualSettings;
  }
}

Future<VisualSettings> loadVisualSettings() async {
  try {
    return decodeVisualSettings(
      await appearanceChannel.invokeMethod<String>('visualLoad'),
    );
  } on PlatformException {
    return defaultVisualSettings;
  } on MissingPluginException {
    return defaultVisualSettings;
  }
}

Future<void> saveVisualSettings(VisualSettings state) =>
    appearanceChannel.invokeMethod<void>(
      'visualSave',
      jsonEncode({
        'appearance': state.appearance.name,
        'glass': state.glass.name,
        'dynamicColor': state.dynamicColor,
        'reduceMotion': state.reduceMotion,
        'haptics': state.haptics,
        'color': state.color,
        'language': state.language.name,
        'accounts': state.accounts,
      }),
    );

class VisualSettingsController extends Notifier<VisualSettings> {
  late VisualSettings _committed;
  Future<void> _writes = Future.value();

  @override
  VisualSettings build() =>
      _committed = ref.watch(initialVisualSettingsProvider);

  Future<void> configure({
    Appearance? appearance,
    GlassMode? glass,
    bool? dynamicColor,
    bool? reduceMotion,
    bool? haptics,
    int? color,
    LedgerLanguage? language,
    Map<String, String>? accounts,
  }) async {
    final previous = state;
    final next = (
      appearance: appearance ?? previous.appearance,
      glass: glass ?? previous.glass,
      dynamicColor: dynamicColor ?? previous.dynamicColor,
      reduceMotion: reduceMotion ?? previous.reduceMotion,
      haptics: haptics ?? previous.haptics,
      color: color ?? previous.color,
      language: language ?? previous.language,
      accounts: accounts == null
          ? previous.accounts
          : Map<String, String>.unmodifiable(accounts),
    );
    if (next == previous) return;
    state = next;
    final save = ref.read(saveVisualSettingsProvider);
    final write = _writes.then((_) async {
      await save(next);
      _committed = next;
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    try {
      await write;
    } catch (_) {
      if (ref.mounted && state == next) state = _committed;
      rethrow;
    }
  }
}
