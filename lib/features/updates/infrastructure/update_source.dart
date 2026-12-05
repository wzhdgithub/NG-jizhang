import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../domain/update_manifest.dart';
import 'update_transport.dart';

const projectHome = 'https://github.com/wzhdgithub/NG-jizhang';
const projectIssues = '$projectHome/issues';
const stablePackage = 'dev.localfinance.accounting';

enum UpdateOrigin {
  automatic,
  gitee,
  github;

  static UpdateOrigin of(Uri url) {
    if (url.host == 'gitee.com' || url.host.endsWith('.gitee.com')) {
      return gitee;
    }
    if (url.host == 'github.com' ||
        url.host.endsWith('.githubusercontent.com')) {
      return github;
    }
    return automatic;
  }
}

typedef UpdateCandidate = ({
  String envelope,
  UpdateManifest manifest,
  Uri endpoint,
});

class UpdateSource {
  const UpdateSource({
    required this.publicKey,
    required this.sources,
    this.channel = 'stable',
    this.domestic = '',
    this.transport = const UpdateTransport(),
  });

  static const production = UpdateSource(
    publicKey: kReleaseMode
        ? String.fromEnvironment('ACCOUNTING_UPDATE_PUBLIC_KEY')
        : '',
    domestic: String.fromEnvironment(
      'ACCOUNTING_UPDATE_GITEE',
      defaultValue: 'https://gitee.com/api/v5/repos/wzhsbwssg/ng-jizhang-release/releases/latest',
    ),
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
  final String domestic;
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

  Future<UpdateCandidate> fetch(
    String applicationId, {
    UpdateManifest? previous,
    List<String> supportedAbis = const [],
    UpdateOrigin preferred = UpdateOrigin.automatic,
  }) async {
    if (publicKey.isEmpty) {
      throw const UpdateException(UpdateIssue.unconfigured);
    }
    final endpoints = {
      if (domestic.isNotEmpty &&
          applicationId == stablePackage &&
          channel == 'stable')
        domestic,
      ...sources.where((value) => value.isNotEmpty),
    };
    final outcomes = await Future.wait(
      endpoints.map((endpoint) async {
        try {
          return (
            candidate: await _fetchEndpoint(
              endpoint,
              applicationId,
              supportedAbis,
            ),
            failure: null as UpdateException?,
          );
        } on UpdateException catch (failure) {
          return (candidate: null as UpdateCandidate?, failure: failure);
        }
      }),
    );
    UpdateCandidate? best;
    UpdateException? failure;
    for (final outcome in outcomes) {
      final candidate = outcome.candidate;
      if (candidate == null) {
        final issue = outcome.failure!;
        if (failure == null ||
            failure.issue == UpdateIssue.network ||
            failure.issue == UpdateIssue.unavailable) {
          failure = issue;
        }
        continue;
      }
      final release = candidate.manifest;
      if (previous != null &&
          (release.versionCode < previous.versionCode ||
              release.versionCode == previous.versionCode &&
                  !release.samePackages(previous))) {
        failure = const UpdateException(UpdateIssue.untrusted);
        continue;
      }
      if (best == null || release.versionCode > best.manifest.versionCode) {
        best = candidate;
      } else if (release.versionCode == best.manifest.versionCode) {
        if (!release.samePackages(best.manifest)) {
          throw const UpdateException(UpdateIssue.untrusted);
        }
        if (preferred != UpdateOrigin.automatic &&
            UpdateOrigin.of(candidate.endpoint) == preferred) {
          best = candidate;
        }
      }
    }
    return best ??
        (throw failure ?? const UpdateException(UpdateIssue.unconfigured));
  }

  Future<UpdateCandidate> _fetchEndpoint(
    String endpoint,
    String applicationId,
    List<String> supportedAbis,
  ) async {
    final uri = updateHttpsUri(endpoint);
    final discover = endpoint == domestic;
    UpdateException failure = const UpdateException(UpdateIssue.network);
    for (var attempt = 0; attempt < 2; attempt++) {
      final client = transport.client();
      try {
        final document = await _document(client, uri);
        var envelope = document;
        String? tag;
        if (discover) {
          final release = jsonDecode(document) as Map<String, dynamic>;
          tag = release['tag_name'] as String?;
          if (release['prerelease'] != false ||
              tag == null ||
              !RegExp(r'^v[0-9]+\.[0-9]+\.[0-9]+$').hasMatch(tag)) {
            throw const UpdateException(UpdateIssue.configuration);
          }
          final path = uri.pathSegments;
          if (path.length != 7 ||
              path[2] != 'repos' ||
              path[5] != 'releases' ||
              path[6] != 'latest') {
            throw const UpdateException(UpdateIssue.configuration);
          }
          final attachment = uri.replace(
            path: '/${path[3]}/${path[4]}/releases/download/$tag/stable.json',
            queryParameters: const {},
          );
          envelope = await _document(client, attachment);
        }
        final manifest = await verify(
          envelope,
          applicationId,
          supportedAbis: supportedAbis,
        );
        if (tag != null && tag != 'v${manifest.versionName}') {
          throw const UpdateException(UpdateIssue.untrusted);
        }
        return (envelope: envelope, manifest: manifest, endpoint: uri);
      } on _TransientSource {
        failure = const UpdateException(UpdateIssue.unavailable);
      } on IOException {
        failure = const UpdateException(UpdateIssue.network);
      } on TimeoutException {
        failure = const UpdateException(UpdateIssue.network);
      } on FormatException {
        throw const UpdateException(UpdateIssue.configuration);
      } on TypeError {
        throw const UpdateException(UpdateIssue.configuration);
      } finally {
        client.close(force: true);
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    throw failure;
  }

  Future<String> _document(HttpClient client, Uri uri) async {
    final response = await transport.get(client, uri);
    if (response.statusCode == 429 || response.statusCode >= 500) {
      throw const _TransientSource();
    }
    if (response.statusCode != HttpStatus.ok) {
      throw const UpdateException(UpdateIssue.unavailable);
    }
    transport.requireIdentity(response);
    return _read(response).timeout(transport.timeout);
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

class _TransientSource implements Exception {
  const _TransientSource();
}
