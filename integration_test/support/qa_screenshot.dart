import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> qaScreenshot(
  WidgetTester tester,
  GlobalKey surface,
  Directory parent,
  String filename, {
  required bool enabled,
  bool settle = true,
}) async {
  if (!enabled) return;
  if (settle) await tester.pumpAndSettle();
  final boundary =
      surface.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final screenshot = await boundary.toImage(
    pixelRatio: tester.view.devicePixelRatio,
  );
  try {
    final data = (await screenshot.toByteData(format: ui.ImageByteFormat.png))!;
    await File.fromUri(parent.uri.resolve(filename)).writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } finally {
    screenshot.dispose();
  }
}
