import 'dart:convert';

enum UpdateIssue {
  unconfigured,
  network,
  unavailable,
  configuration,
  untrusted,
  incompatible,
  storage,
  integrity,
  package,
  signature,
  version,
  permission,
  cancelled,
  installer,
}

class UpdateException implements Exception {
  const UpdateException(this.issue);
  final UpdateIssue issue;
}

Uri updateHttpsUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const UpdateException(UpdateIssue.configuration);
  }
  return uri;
}

class UpdateManifest {
  const UpdateManifest({
    required this.channel,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.publishedAt,
    required this.notes,
    required this.urls,
    required this.bytes,
    required this.sha256,
    required this.minimumSdk,
    required this.minimumSupportedCode,
    required this.force,
  });

  factory UpdateManifest.decode(List<int> payload) {
    try {
      final data = jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;
      final code = data['versionCode'] as int;
      final size = data['apkBytes'] as int?;
      final digest = data['sha256'] as String;
      final sdk = data['minimumAndroidApi'] as int;
      final minimum = data['minimumSupportedVersionCode'] as int;
      final published = data['publishedAt'] as String;
      final date = DateTime.parse(published);
      final notes = (data['releaseNotes'] as String).trim();
      final version = (data['versionName'] as String).trim();
      final channel = data['channel'] as String;
      final packageName = data['packageName'] as String;
      final alternatives = (data['fallbackApkUrls'] as List).cast<String>();
      if (data['schemaVersion'] != 1 ||
          code < 1 ||
          code > 2100000000 ||
          minimum < 1 ||
          minimum > code ||
          sdk < 24 ||
          sdk > 1000 ||
          (size != null && (size < 1 || size > maxApkBytes)) ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
          !date.isUtc ||
          version.isEmpty ||
          version.length > 80 ||
          packageName.isEmpty ||
          channel.isEmpty ||
          notes.isEmpty ||
          notes.length > 16000 ||
          alternatives.length > 3) {
        throw const FormatException();
      }
      return UpdateManifest(
        channel: channel,
        packageName: packageName,
        versionName: version,
        versionCode: code,
        publishedAt: date,
        notes: notes,
        urls: {
          updateHttpsUri(data['apkUrl'] as String),
          ...alternatives.map(updateHttpsUri),
        }.toList(growable: false),
        bytes: size,
        sha256: digest,
        minimumSdk: sdk,
        minimumSupportedCode: minimum,
        force: (data['forceUpdate'] as bool?) ?? false,
      );
    } on UpdateException {
      rethrow;
    } catch (_) {
      throw const UpdateException(UpdateIssue.configuration);
    }
  }

  static const maxApkBytes = 512 * 1024 * 1024;
  final String channel;
  final String packageName;
  final String versionName;
  final int versionCode;
  final DateTime publishedAt;
  final String notes;
  final List<Uri> urls;
  final int? bytes;
  final String sha256;
  final int minimumSdk;
  final int minimumSupportedCode;
  final bool force;

  bool requiresUpdate(int installed) =>
      force || installed < minimumSupportedCode;
}
