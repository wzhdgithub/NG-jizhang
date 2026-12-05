import 'dart:io';

import 'package:accounting/app/theme/visual_settings.dart';
import 'package:flutter/services.dart';

import '../domain/update_manifest.dart';

typedef AppIdentity = ({
  String name,
  String version,
  int build,
  String package,
  int minimumSdk,
  int sdk,
  List<String> supportedAbis,
});

class AndroidUpdate {
  const AndroidUpdate();
  static const channel = MethodChannel('dev.localfinance.accounting/updates');

  Future<AppIdentity> identity() async {
    final data = (await appearanceChannel.invokeMapMethod<String, Object?>(
      'appInfo',
    ))!;
    return (
      name: data['name'] as String,
      version: data['version'] as String,
      build: data['build'] as int,
      package: data['package'] as String,
      minimumSdk: data['minimumSdk'] as int,
      sdk: data['sdk'] as int,
      supportedAbis:
          (data['supportedAbis'] as List?)?.cast<String>() ?? const [],
    );
  }

  Future<Directory> directory() async =>
      Directory((await channel.invokeMethod<String>('directory'))!);

  Future<int> freeBytes() async => (await channel.invokeMethod<int>('space'))!;

  Future<Map<String, Object?>> settings() async =>
      (await channel.invokeMapMethod<String, Object?>('settings'))!;

  Future<void> save(Map<String, Object?> values) =>
      channel.invokeMethod('save', values);

  Future<bool> isWifi() async =>
      (await channel.invokeMethod<bool>('unmeteredWifi')) == true;
  Future<bool> canInstall() async =>
      (await channel.invokeMethod<bool>('canInstall'))!;
  Future<bool> requestPermission() async =>
      (await channel.invokeMethod<bool>('requestPermission'))!;

  Future<void> openLink(String url) => channel.invokeMethod('openLink', url);

  Future<void> verify(File file, UpdateManifest manifest) =>
      _packageCall('verify', file, manifest);
  Future<void> install(File file, UpdateManifest manifest) =>
      _packageCall('install', file, manifest);

  Future<void> confirm() => channel.invokeMethod('confirm');
  Future<void> abandon() => channel.invokeMethod('abandon');

  Future<void> _packageCall(
    String method,
    File file,
    UpdateManifest manifest,
  ) async {
    try {
      await channel.invokeMethod<void>(method, {
        'path': file.path,
        'code': manifest.versionCode,
        'name': manifest.versionName,
        'minimumSdk': manifest.minimumSdk,
        'sha256': manifest.sha256,
        'bytes': manifest.bytes,
      });
    } on PlatformException catch (error) {
      throw UpdateException(
        UpdateIssue.values.asNameMap()[error.code] ?? UpdateIssue.installer,
      );
    }
  }
}
