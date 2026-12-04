import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import '../domain/update_manifest.dart';
import 'update_transport.dart';

const projectHome = 'https://github.com/wzhdgithub/NG-jizhang';
const projectIssues = '$projectHome/issues';

class UpdateSource {
  const UpdateSource({
    required this.publicKey,
    required this.sources,
    this.channel = 'stable',
    this.transport = const UpdateTransport(),
  });

  static const production = UpdateSource(
    publicKey: String.fromEnvironment('ACCOUNTING_UPDATE_PUBLIC_KEY'),
    channel: String.fromEnvironment(
      'ACCOUNTING_UPDATE_CHANNEL',
      defaultValue: 'stable',
    ),
    sources: [
      String.fromEnvironment(
        'ACCOUNTING_UPDATE_PRIMARY',
        defaultValue: 'https://raw.githubusercontent.com/wzhdgithub/NG-jizhang/updates/stable.json',
      ),
      String.fromEnvironment('ACCOUNTING_UPDATE_FALLBACK'),
    ],
  );

  final String publicKey;
  final List<String> sources;
  final String channel;
  final UpdateTransport transport;
  static const envelopeLimit = 128 * 1024;

  Future<UpdateManifest> verify(
    String envelope,
    String applicationId, {
    List<String> supportedAbis = const [],
  }) async {
    List<int> key;
    try {
      key = base64Decode(publicKey);
      if (key.length != 32) throw const FormatException();
    } catch (_) {
      throw const UpdateException(UpdateIssue.unconfigured);
    }

    List<int> payload;
    try {
      final data = jsonDecode(envelope) as Map<String, dynamic>;
      payload = base64Decode(data['payload'] as String);
      final signature = base64Decode(data['signature'] as String);
      if (signature.length != 64 ||
          !await Ed25519().verify(
            payload,
            signature: Signature(
              signature,
              publicKey: SimplePublicKey(key, type: KeyPairType.ed25519),
            ),
          )) {
        throw const UpdateException(UpdateIssue.untrusted);
      }
    } on UpdateException {
      rethrow;
    } catch (_) {
      throw const UpdateException(UpdateIssue.configuration);
    }
    final manifest = UpdateManifest.decode(
      payload,
      supportedAbis: supportedAbis,
    );
    if (manifest.channel != channel || manifest.packageName != applicationId) {
      throw const UpdateException(UpdateIssue.configuration);
    }
    return manifest;
  }

  Future<({String envelope, UpdateManifest manifest})> fetch(
    String applicationId, {
    UpdateManifest? previous,
    List<String> supportedAbis = const [],
  }) async {
    if (publicKey.isEmpty) {
      throw const UpdateException(UpdateIssue.unconfigured);
    }
    UpdateException? failure;
    for (final url in sources.where((url) => url.isNotEmpty).toSet()) {
      final client = transport.client();
      try {
        final response = await transport.get(client, updateHttpsUri(url));
        if (response.statusCode != HttpStatus.ok) {
          throw const UpdateException(UpdateIssue.unavailable);
        }
        transport.requireIdentity(response);
        final envelope = await _read(response).timeout(transport.timeout);
        final manifest = await verify(
          envelope,
          applicationId,
          supportedAbis: supportedAbis,
        );
        if (previous != null &&
            (manifest.versionCode < previous.versionCode ||
                (manifest.versionCode == previous.versionCode &&
                    !manifest.samePackages(previous)))) {
          throw const UpdateException(UpdateIssue.untrusted);
        }
        return (envelope: envelope, manifest: manifest);
      } on UpdateException catch (error) {
        if (error.issue == UpdateIssue.unconfigured) rethrow;
        if (failure == null ||
            failure.issue == UpdateIssue.network ||
            failure.issue == UpdateIssue.unavailable) {
          failure = error;
        }
      } on IOException {
        failure ??= const UpdateException(UpdateIssue.network);
      } on TimeoutException {
        failure ??= const UpdateException(UpdateIssue.network);
      } on FormatException {
        failure = const UpdateException(UpdateIssue.configuration);
      } finally {
        client.close(force: true);
      }
    }
    throw failure ?? const UpdateException(UpdateIssue.unconfigured);
  }

  Future<String> _read(HttpClientResponse response) async {
    final bytes = <int>[];
    await for (final chunk in response) {
      if (chunk.length > envelopeLimit - bytes.length) {
        throw const UpdateException(UpdateIssue.configuration);
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }
}
