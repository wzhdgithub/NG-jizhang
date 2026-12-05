import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accounting/features/updates/infrastructure/update_source.dart';
import 'package:accounting/features/updates/infrastructure/update_transport.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

class UpdateFixture {
  UpdateFixture._(
    this.server,
    this.transport,
    this.signingKey,
    this.publicKey,
  ) {
    server.listen((request) async {
      try {
        switch (request.uri.path) {
          case '/api/v5/repos/qa/mirror/releases/latest':
            request.response.write(
              jsonEncode({'prerelease': giteePrerelease, 'tag_name': 'v0.1.0'}),
            );
          case '/qa/mirror/releases/download/v0.1.0/stable.json':
            if (giteeEnvelope == null) {
              request.response.statusCode = HttpStatus.notFound;
            } else {
              request.response.write(giteeEnvelope);
            }
          case '/stable':
          case '/alternate':
            manifestRequests++;
            if (request.uri.path == '/stable') {
              await primaryDelay;
            }
            final body = request.uri.path == '/stable' ? primary : alternate;
            if (body == null) {
              request.response.statusCode = HttpStatus.notFound;
            } else {
              request.response.write(body);
            }
          case '/redirect':
            request.response.statusCode = HttpStatus.temporaryRedirect;
            request.response.headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1/',
            );
          case '/apk':
          case '/mirror':
            final range = request.headers.value(HttpHeaders.rangeHeader);
            ranges.add(range);
            final rangeSupported =
                supportRange &&
                (request.uri.path == '/mirror' || primarySupportsRange);
            final offset = !rangeSupported || range == null
                ? 0
                : int.parse(range.split(RegExp(r'[=-]'))[1]);
            final response = request.response;
            if (request.uri.path == '/apk' && rejectPrimaryApk) {
              response.statusCode = HttpStatus.serviceUnavailable;
            } else {
              final bytes = request.uri.path == '/mirror'
                  ? (mirror ?? apk)
                  : apk;
              final remaining = bytes.length - offset;
              if (!unknownLength) response.contentLength = remaining;
              if (offset > 0) {
                response.statusCode = HttpStatus.partialContent;
                response.headers.set(
                  HttpHeaders.contentRangeHeader,
                  'bytes $offset-${bytes.length - 1}/${bytes.length}',
                );
              }
              if (pauseDownload case final pause?) {
                final middle = offset + remaining ~/ 2;
                response.add(bytes.sublist(offset, middle));
                await response.flush();
                await pause;
                response.add(bytes.sublist(middle));
              } else {
                response.add(bytes.sublist(offset));
              }
            }
        }
        await request.response.close();
      } on IOException {
        // Cancellation closes the peer while a fixture response is in flight.
      } on StateError {
        // The fixture can be stopped with a delayed response pending.
      }
    });
  }

  final HttpServer server;
  final UpdateTransport transport;
  final KeyPair signingKey;
  final String publicKey;
  String? primary;
  String? alternate;
  String? giteeEnvelope;
  bool giteePrerelease = false;
  var apk = List.generate(128 * 1024, (index) => index % 251);
  List<int>? mirror;
  bool supportRange = true;
  bool primarySupportsRange = true;
  bool rejectPrimaryApk = false;
  bool unknownLength = false;
  int manifestRequests = 0;
  Future<void>? primaryDelay;
  Future<void>? pauseDownload;
  final ranges = <String?>[];

  static Future<UpdateFixture> start(
    List<int> certificate,
    List<int> key, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final tls = SecurityContext()
      ..useCertificateChainBytes(certificate)
      ..usePrivateKeyBytes(key);
    final trust = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(certificate);
    final signingKey = await Ed25519().newKeyPair();
    return UpdateFixture._(
      await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, tls),
      _FixtureTransport(trust, timeout),
      signingKey,
      base64Encode((await signingKey.extractPublicKey()).bytes),
    );
  }

  String url(String path) => 'https://127.0.0.1:${server.port}/$path';

  UpdateSource source({List<String>? sources, bool trusted = true}) =>
      UpdateSource(
        publicKey: trusted ? publicKey : base64Encode(List.filled(32, 9)),
        sources: sources ?? [url('stable'), url('alternate')],
        transport: transport,
      );

  Map<String, Object?> payload({
    int code = 2,
    int sdk = 24,
    bool force = false,
    int minimumCode = 1,
    String package = 'dev.localfinance.accounting.settingsqa',
  }) => {
    'schemaVersion': 1,
    'channel': 'stable',
    'packageName': package,
    'versionName': '0.1.0',
    'versionCode': code,
    'publishedAt': '2026-12-04T00:00:00Z',
    'releaseNotes': '隔离测试发行说明',
    'apkUrl': url('apk'),
    'fallbackApkUrls': [url('mirror')],
    'apkBytes': apk.length,
    'sha256': crypto.sha256.convert(apk).toString(),
    'minimumAndroidApi': sdk,
    'minimumSupportedVersionCode': minimumCode,
    'forceUpdate': force,
  };

  Future<String> sign(Map<String, Object?> manifest) async {
    final payload = utf8.encode(jsonEncode(manifest));
    final signature = await Ed25519().sign(payload, keyPair: signingKey);
    return jsonEncode({
      'payload': base64Encode(payload),
      'signature': base64Encode(signature.bytes),
    });
  }

  Future<void> close() async => server.close(force: true);
}

class _FixtureTransport extends UpdateTransport {
  const _FixtureTransport(this.trust, Duration timeout)
    : super(timeout: timeout);

  final SecurityContext trust;

  @override
  HttpClient client() => HttpClient(context: trust)
    ..connectionTimeout = timeout
    ..autoUncompress = false;
}
