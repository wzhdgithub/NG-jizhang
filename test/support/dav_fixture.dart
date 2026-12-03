import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';

final class DavFixture {
  DavFixture._(this.server, this.trust, this.directory) {
    server.listen((request) => unawaited(_serve(request)));
  }

  final HttpServer server;
  final SecurityContext trust;
  final Directory directory;
  final collections = <String>{'/dav'};
  final files = <String, Uint8List>{};
  bool reject = false;
  bool rateLimited = false;
  bool failAfterPut = false;
  bool supportsConditional = true;
  bool supportsMove = true;
  bool rejectsConditional = false;
  int puts = 0;
  int calls = 0;
  Future<void>? pauseRequests;

  static Future<DavFixture> bindWithCertificate(
    List<int> certificate,
    List<int> key,
  ) async {
    final folder = await Directory.systemTemp.createTemp('synthetic-webdav-');
    try {
      final context = SecurityContext()
        ..useCertificateChainBytes(certificate)
        ..usePrivateKeyBytes(key);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      final trust = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(certificate);
      return DavFixture._(server, trust, folder);
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  static Future<DavFixture> start() async {
    final folder = await Directory.systemTemp.createTemp('synthetic-webdav-');
    final certificate = File.fromUri(folder.uri.resolve('certificate.pem'));
    final key = File.fromUri(folder.uri.resolve('key.pem'));
    final gitSsl = File(r'C:\Program Files\Git\usr\bin\openssl.exe');
    final openssl = Platform.isWindows && gitSsl.existsSync()
        ? gitSsl.path
        : (Platform.environment['OPENSSL'] ?? 'openssl');
    try {
      final result = await Process.run(openssl, [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-days',
        '1',
        '-subj',
        '/CN=localhost',
        '-addext',
        'subjectAltName=IP:127.0.0.1',
        '-keyout',
        key.path,
        '-out',
        certificate.path,
      ]);
      if (result.exitCode != 0) {
        throw StateError('Cannot generate synthetic TLS fixture');
      }
      final context = SecurityContext()
        ..useCertificateChain(certificate.path)
        ..usePrivateKey(key.path);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      final trust = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(certificate.path);
      return DavFixture._(server, trust, folder);
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  CloudProfile profile({
    String? key,
    bool attachments = false,
    bool wifiOnly = false,
    String space = 'qa',
  }) => CloudProfile(
    address: 'https://127.0.0.1:${server.port}/dav/',
    user: 'qa',
    appPassword: 'synthetic',
    space: space,
    encrypted: key != null,
    recovery: key,
    wifiOnly: wifiOnly,
    autoBackup: false,
    autoSync: false,
    attachments: attachments,
  );

  DavClient client(CloudProfile profile, {Future<bool> Function()? wifi}) =>
      DavClient(
        profile,
        client: HttpClient(context: trust),
        onWifi: wifi,
      );

  Future<void> close() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  }

  String _path(Uri uri) => uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;

  Future<void> _serve(HttpRequest request) async {
    calls++;
    await pauseRequests;
    final response = request.response;
    final key = _path(request.uri);
    final current = await request.fold(
      BytesBuilder(),
      (buffer, chunk) => buffer..add(chunk),
    );
    if (reject ||
        request.headers.value('authorization') != 'Basic cWE6c3ludGhldGlj') {
      response.statusCode = 401;
    } else if (rateLimited) {
      response.statusCode = 429;
      response.headers.set('Retry-After', '600');
    } else {
      switch (request.method) {
        case 'MKCOL':
          response.statusCode = collections.add(key) ? 201 : 405;
        case 'PROPFIND':
          if (!collections.contains(key)) {
            response.statusCode = 404;
            break;
          }
          final children = [...collections, ...files.keys].where(
            (entry) =>
                entry.startsWith('$key/') &&
                !entry.substring(key.length + 1).contains('/'),
          );
          response.statusCode = 207;
          response.headers.contentType = ContentType(
            'application',
            'xml',
            charset: 'utf-8',
          );
          response.write(
            '<D:multistatus xmlns:D="DAV:">${[key, ...children].map((entry) => '<D:response><D:href>$entry</D:href><D:status>HTTP/1.1 200 OK</D:status></D:response>').join()}</D:multistatus>',
          );
        case 'PUT':
          if (rejectsConditional &&
              request.headers.value('if-none-match') != null) {
            response.statusCode = 501;
            break;
          }
          if (files.containsKey(key) &&
              supportsConditional &&
              request.headers.value('if-none-match') == '*') {
            response.statusCode = 412;
            break;
          }
          files[key] = current.takeBytes();
          puts++;
          response.headers.set('ETag', '"fixture"');
          response.statusCode = 201;
          if (failAfterPut) {
            failAfterPut = false;
            (await response.detachSocket(writeHeaders: false)).destroy();
            return;
          }
        case 'GET':
          final bytes = files[key];
          if (bytes == null) {
            response.statusCode = 404;
          } else {
            response.headers.set('ETag', '"fixture"');
            response.contentLength = bytes.length;
            response.add(bytes);
          }
        case 'MOVE':
          if (!supportsMove) {
            response.statusCode = 405;
            break;
          }
          final destination = _path(
            Uri.parse(request.headers.value('destination')!),
          );
          final value = files.remove(key);
          if (value == null) {
            response.statusCode = 404;
          } else {
            files[destination] = value;
            response.statusCode = 201;
          }
        case 'DELETE':
          collections.removeWhere(
            (path) => path == key || path.startsWith('$key/'),
          );
          files.removeWhere(
            (path, _) => path == key || path.startsWith('$key/'),
          );
          response.statusCode = 204;
        default:
          response.statusCode = 405;
      }
    }
    await response.close();
  }
}
