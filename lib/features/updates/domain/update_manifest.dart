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

typedef UpdateArtifact = ({List<Uri> urls, int? bytes, String sha256});

class UpdateManifest {
  const UpdateManifest._({
    required this.channel,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.publishedAt,
    required this.notes,
    required this.universal,
    required this.variants,
    required this.artifact,
    required this.minimumSdk,
    required this.minimumSupportedCode,
    required this.force,
  });

  factory UpdateManifest.decode(
    List<int> payload, {
    List<String> supportedAbis = const [],
  }) {
    try {
      final data = jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;
      final code = data['versionCode'] as int;
      final sdk = data['minimumAndroidApi'] as int;
      final minimum = data['minimumSupportedVersionCode'] as int;
      final published = data['publishedAt'] as String;
      final date = DateTime.parse(published);
      final notes = (data['releaseNotes'] as String).trim();
      final version = (data['versionName'] as String).trim();
      final channel = data['channel'] as String;
      final packageName = data['packageName'] as String;
      final universal = _artifact(data);
      final variants = <String, UpdateArtifact>{};
      if (data['apkVariants'] case final Object raw) {
        final entries = raw as Map<String, dynamic>;
        if (entries.length > 8) throw const FormatException();
        for (final MapEntry(key: abi, value: value) in entries.entries) {
          final variant = _artifact(value as Map<String, dynamic>);
          if (!RegExp(r'^[a-z0-9_-]{1,24}$').hasMatch(abi) ||
              variant.bytes == null) {
            throw const FormatException();
          }
          variants[abi] = variant;
        }
      }
      final selected = supportedAbis
          .map((abi) => variants[abi])
          .nonNulls
          .firstOrNull;
      if (data['schemaVersion'] != 1 ||
          code < 1 ||
          code > 2100000000 ||
          minimum < 1 ||
          minimum > code ||
          sdk < 24 ||
          sdk > 1000 ||
          !date.isUtc ||
          version.isEmpty ||
          version.length > 80 ||
          packageName.isEmpty ||
          channel.isEmpty ||
          notes.isEmpty ||
          notes.length > 16000) {
        throw const FormatException();
      }
      return UpdateManifest._(
        channel: channel,
        packageName: packageName,
        versionName: version,
        versionCode: code,
        publishedAt: date,
        notes: notes,
        universal: universal,
        variants: Map.unmodifiable(variants),
        artifact: selected ?? universal,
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

  static UpdateArtifact _artifact(Map<String, dynamic> data) {
    final bytes = data['apkBytes'] as int?;
    final sha256 = data['sha256'] as String;
    final alternatives = (data['fallbackApkUrls'] as List).cast<String>();
    if ((bytes != null && (bytes < 1 || bytes > maxApkBytes)) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256) ||
        alternatives.length > 3) {
      throw const FormatException();
    }
    return (
      urls: List.unmodifiable({
        updateHttpsUri(data['apkUrl'] as String),
        ...alternatives.map(updateHttpsUri),
      }),
      bytes: bytes,
      sha256: sha256,
    );
  }

  static const maxApkBytes = 512 * 1024 * 1024;
  final String channel;
  final String packageName;
  final String versionName;
  final int versionCode;
  final DateTime publishedAt;
  final String notes;
  final UpdateArtifact universal;
  final Map<String, UpdateArtifact> variants;
  final UpdateArtifact artifact;
  List<Uri> get urls => artifact.urls;
  int? get bytes => artifact.bytes;
  String get sha256 => artifact.sha256;

  bool samePackages(UpdateManifest other) =>
      versionName == other.versionName &&
      universal.sha256 == other.universal.sha256 &&
      variants.length == other.variants.length &&
      variants.entries.every(
        (entry) => entry.value.sha256 == other.variants[entry.key]?.sha256,
      );
  final int minimumSdk;
  final int minimumSupportedCode;
  final bool force;

  bool requiresUpdate(int installed) =>
      force || installed < minimumSupportedCode;
}
