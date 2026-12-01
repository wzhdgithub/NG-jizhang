import 'package:accounting/app/theme/visual_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('saved settings load known values and tolerate malformed fields', () {
    final settings = decodeVisualSettings('''
      {"appearance":"dark","glass":"no-such-mode","haptics":false,
       "language":"english","color":1,"accounts":{"known":"wallet","invalid":3}}
    ''');
    expect(settings.appearance, Appearance.dark);
    expect(settings.glass, GlassMode.automatic);
    expect(settings.haptics, isFalse);
    expect(settings.language, LedgerLanguage.english);
    expect(settings.color, defaultVisualSettings.color);
    expect(settings.accounts, {'known': 'wallet'});
    expect(decodeVisualSettings('{broken'), defaultVisualSettings);
  });

  test(
    'ordered saves revert to the last committed appearance on failure',
    () async {
      final writes = <VisualSettings>[];
      final container = ProviderContainer(
        overrides: [
          saveVisualSettingsProvider.overrideWithValue((settings) async {
            writes.add(settings);
            if (settings.glass == GlassMode.off) {
              throw StateError('synthetic write failure');
            }
          }),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(visualSettingsProvider.notifier);
      final first = controller.configure(appearance: Appearance.dark);
      final second = controller.configure(glass: GlassMode.off);
      final third = controller.configure(haptics: false);
      await Future.wait([
        first,
        expectLater(second, throwsStateError),
        expectLater(third, throwsStateError),
      ]);
      expect(writes.map((item) => item.glass), [
        GlassMode.automatic,
        GlassMode.off,
        GlassMode.off,
      ]);
      final committed = container.read(visualSettingsProvider);
      expect(committed.appearance, Appearance.dark);
      expect(committed.glass, GlassMode.automatic);
      expect(committed.haptics, isTrue);
    },
  );
}
