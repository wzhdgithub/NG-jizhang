import 'dart:io';

import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test(
    'all widget providers keep isolated receivers and event-driven refresh',
    () {
      const main = 'android/app/src/main';
      XmlDocument read(String path) =>
          XmlDocument.parse(File('$main/$path').readAsStringSync());
      final manifest = read('AndroidManifest.xml');
      final receivers = manifest.findAllElements('receiver');
      String? attr(XmlElement node, String name) =>
          node.getAttribute('android:$name');
      final providers = receivers
          .where(
            (node) => node
                .findElements('meta-data')
                .any(
                  (meta) => attr(meta, 'name') == 'android.appwidget.provider',
                ),
          )
          .toList();

      final expected = [
        for (final kind in widgetKinds)
          if (kind == 'quick')
            '.QuickEntryWidget'
          else
            '.${kind[0].toUpperCase()}${kind.substring(1)}Widget',
      ];
      expect(providers.map((r) => attr(r, 'name')), unorderedEquals(expected));
      for (final provider in providers) {
        expect(attr(provider, 'exported'), 'false');
        final resource = attr(
          provider.findElements('meta-data').single,
          'resource',
        )!;
        final info = read('res/${resource.substring(1)}.xml').rootElement;
        expect(attr(info, 'widgetCategory'), 'home_screen');
        expect(attr(info, 'updatePeriodMillis'), '0');
        expect(attr(info, 'initialLayout'), isNotNull);
        expect(attr(info, 'previewLayout'), isNotNull);
        expect(
          attr(info, 'configure'),
          'dev.localfinance.accounting.WidgetConfigurationActivity',
        );
        expect(
          attr(info, 'widgetFeatures'),
          contains('configuration_optional'),
        );
      }
      final pin = receivers.singleWhere(
        (node) => attr(node, 'name') == '.WidgetPinReceiver',
      );
      expect(attr(pin, 'exported'), 'false');
      final worker = manifest
          .findAllElements('service')
          .singleWhere((node) => attr(node, 'name') == '.WidgetRefreshService');
      expect(attr(worker, 'permission'), 'android.permission.BIND_JOB_SERVICE');
    },
  );
}
