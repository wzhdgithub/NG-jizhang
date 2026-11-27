import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Appearance { system, light, dark }

enum GlassMode { automatic, standard, ultra, off }

typedef DeviceAppearance = ({Color? accent, bool lowMemory});

final deviceAppearanceProvider = FutureProvider<DeviceAppearance>((ref) async {
  const channel = MethodChannel('dev.localfinance.accounting/appearance');
  try {
    final data = await channel.invokeMapMethod<String, Object?>('appearance');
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
});

class VisualSettingsController extends Notifier<VisualSettings> {
  @override
  VisualSettings build() => (
    appearance: Appearance.system,
    glass: GlassMode.automatic,
    dynamicColor: false,
    reduceMotion: false,
  );

  void configure({
    Appearance? appearance,
    GlassMode? glass,
    bool? dynamicColor,
    bool? reduceMotion,
  }) {
    state = (
      appearance: appearance ?? state.appearance,
      glass: glass ?? state.glass,
      dynamicColor: dynamicColor ?? state.dynamicColor,
      reduceMotion: reduceMotion ?? state.reduceMotion,
    );
  }
}
