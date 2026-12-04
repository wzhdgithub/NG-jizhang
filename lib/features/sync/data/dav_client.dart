import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

enum DavProblem {
  authorization,
  permission,
  limit,
  offline,
  dns,
  timeout,
  tls,
  cleanup,
  protocol,
  damaged,
  wifi,
  busy,
}

enum CloudNetwork { wifi, mobile, vpn, other, offline, unknown }

DavProblem socketProblem(SocketException error) =>
    error.message.startsWith('Failed host lookup')
    ? DavProblem.dns
    : DavProblem.offline;

final class DavFailure implements Exception {
  const DavFailure(this.problem, {this.retryAfter});
  final DavProblem problem;
  final Duration? retryAfter;
}

typedef DavCapabilities = ({bool etag, bool conditional, bool move});

final class DavClient {
  DavClient(
    this.profile, {
    HttpClient? client,
    this.onWifi,
    this.network,
    this.restrictToWifi = false,
  }) : _http = (client ?? HttpClient())
         ..connectionTimeout = const Duration(seconds: 12)
         ..maxConnectionsPerHost = 2;

  final CloudProfile profile;
  final HttpClient _http;
  final Future<bool> Function()? onWifi;
  final Future<CloudNetwork> Function()? network;
  final bool restrictToWifi;
  final _collections = <String>{};
  bool _rejectsConditionals = false;
  static const _wait = Duration(seconds: 35);
  static const _uuid = Uuid();
  static final _segment = RegExp(r'^[a-zA-Z0-9_.-]+$');

  void close() => _http.close(force: true);

  Future<void> _checkNetwork() async {
    final current = await network?.call();
    if (current == CloudNetwork.offline) {
      throw const DavFailure(DavProblem.offline);
    }
    if ((restrictToWifi && current != CloudNetwork.wifi) ||
        (profile.wifiOnly && onWifi != null && !await onWifi!())) {
      throw const DavFailure(DavProblem.wifi);
    }
  }

  Stream<List<int>> _checkTransfer(Stream<List<int>> stream) async* {
    final elapsed = Stopwatch()..start();
    await for (final chunk in stream) {
      if (restrictToWifi && elapsed.elapsedMilliseconds >= 250) {
        await _checkNetwork();
        elapsed.reset();
      }
      yield chunk;
    }
  }

  Uri _uri(String path, {bool directory = false}) {
    final parts = path.isEmpty ? const <String>[] : path.split('/');
    if (parts.any((s) => !_segment.hasMatch(s) || s == '.' || s == '..')) {
      throw const DavFailure(DavProblem.protocol);
    }
    return profile.endpoint.resolve(
      path + (directory && path.isNotEmpty ? '/' : ''),
    );
  }

  Future<HttpClientResponse> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    File? file,
    List<int>? body,
  }) async {
    await _checkNetwork();
    HttpClientRequest? request;
    try {
      request = await _http.openUrl(method, url).timeout(_wait);
      if (restrictToWifi) await _checkNetwork();
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('${profile.user}:${profile.appPassword}'))}',
      );
      headers.forEach(request.headers.set);
      if (file != null) {
        request.contentLength = await file.length();
        await request
            .addStream(_checkTransfer(file.openRead()))
            .timeout(const Duration(minutes: 2));
      } else if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      } else if (method != 'GET' && method != 'HEAD') {
        request.contentLength = 0;
      }
      return await request.close().timeout(_wait);
    } on DavFailure {
      request?.abort();
      rethrow;
    } on SocketException catch (error) {
      request?.abort();
      throw DavFailure(socketProblem(error));
    } on TimeoutException {
      request?.abort();
      throw const DavFailure(DavProblem.timeout);
    } on HttpException {
      request?.abort();
      throw const DavFailure(DavProblem.protocol);
    } on TlsException {
      request?.abort();
      throw const DavFailure(DavProblem.tls);
    }
  }

  Duration? _retry(HttpClientResponse response) {
    final value = response.headers.value(HttpHeaders.retryAfterHeader);
    if (value == null) return null;
    final seconds = int.tryParse(value);
    if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
    try {
      final duration = HttpDate.parse(value).difference(DateTime.now());
      return duration.isNegative ? Duration.zero : duration;
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }

  DavFailure _failure(HttpClientResponse response) =>
      DavFailure(switch (response.statusCode) {
        401 => DavProblem.authorization,
        403 => DavProblem.permission,
        413 || 429 || 503 || 507 => DavProblem.limit,
        408 || 504 => DavProblem.timeout,
        _ => DavProblem.protocol,
      }, retryAfter: _retry(response));

  Future<void> _check(HttpClientResponse response, Set<int> expected) async {
    final accepted = expected.contains(response.statusCode);
    await response.drain<void>().timeout(_wait);
    if (!accepted) throw _failure(response);
  }

  Future<void> ensure(String path) async {
    var current = '';
    for (final segment in path.split('/')) {
      current = current.isEmpty ? segment : '$current/$segment';
      if (_collections.contains(current)) continue;
      final response = await _send('MKCOL', _uri(current, directory: true));
      await _check(response, {201, 405});
      _collections.add(current);
    }
  }

  Future<List<String>> list(String path, {bool missingOk = false}) async {
    final url = _uri(path, directory: true);
    final response = await _send(
      'PROPFIND',
      url,
      headers: const {
        'Depth': '1',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      body: utf8.encode(
        '<D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/></D:prop></D:propfind>',
      ),
    );
    if (response.statusCode != 207) {
      await _check(response, {if (missingOk) 404});
      return [];
    }
    final data = <int>[];
    await for (final chunk in response.timeout(_wait)) {
      if (data.length + chunk.length > 4 * 1024 * 1024) {
        throw const DavFailure(DavProblem.limit);
      }
      data.addAll(chunk);
    }
    final raw = utf8.decode(data);
    if (raw.contains('<!DOCTYPE') || raw.contains('<!ENTITY')) {
      throw const DavFailure(DavProblem.protocol);
    }
    final root = XmlDocument.parse(raw).rootElement;
    if (root.localName != 'multistatus' || root.namespaceUri != 'DAV:') {
      throw const DavFailure(DavProblem.protocol);
    }
    final names = <String>{};
    for (final member in root.findElements('response', namespace: 'DAV:')) {
      final href = member.getElement('href', namespace: 'DAV:')?.innerText;
      if (href == null) throw const DavFailure(DavProblem.protocol);
      final resolved = url.resolve(href);
      if (resolved.origin != url.origin) continue;
      final base = url.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      final parts = resolved.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (parts.length != base.length + 1 ||
          !base.indexed.every((part) => parts[part.$1] == part.$2)) {
        continue;
      }
      final status = member.getElement('status', namespace: 'DAV:')?.innerText;
      if (status != null && !status.contains(' 200 ')) {
        throw const DavFailure(DavProblem.protocol);
      }
      if (_segment.hasMatch(parts.last)) names.add(parts.last);
    }
    return names.toList()..sort();
  }

  Future<bool> download(
    String path,
    File target, {
    required int maxBytes,
  }) async {
    final response = await _send('GET', _uri(path));
    if (response.statusCode != 200) {
      await _check(response, {404});
      return false;
    }
    final output = await target.open(mode: FileMode.writeOnly);
    try {
      var received = 0;
      await for (final chunk in _checkTransfer(response.timeout(_wait))) {
        received += chunk.length;
        if (received > maxBytes) throw const DavFailure(DavProblem.limit);
        await output.writeFrom(chunk);
      }
      if (response.contentLength >= 0 && received != response.contentLength) {
        throw const DavFailure(DavProblem.damaged);
      }
    } finally {
      await output.close();
    }
    return true;
  }

  Future<Digest?> _remoteDigest(String path, int length) async {
    final response = await _send('GET', _uri(path));
    if (response.statusCode != 200) {
      await _check(response, {404});
      return null;
    }
    var received = 0;
    final chunks = _checkTransfer(response.timeout(_wait)).map((chunk) {
      received += chunk.length;
      if (received > length) throw const DavFailure(DavProblem.limit);
      return chunk;
    });
    final digest = await sha256.bind(chunks).single;
    if (received != length ||
        (response.contentLength >= 0 && received != response.contentLength)) {
      throw const DavFailure(DavProblem.damaged);
    }
    return digest;
  }

  Future<void> publishVerified(String path, File payload) async {
    final expected = await sha256.bind(payload.openRead()).first;
    final length = await payload.length();
    if (_rejectsConditionals) {
      final existing = await _remoteDigest(path, length);
      if (existing != null) {
        if (expected != existing) throw const DavFailure(DavProblem.damaged);
        return;
      }
    }
    final response = await _send(
      'PUT',
      _uri(path),
      file: payload,
      headers: {
        if (!_rejectsConditionals) 'If-None-Match': '*',
        'Content-Type': 'application/octet-stream',
      },
    );
    if (!_rejectsConditionals &&
        const {400, 501}.contains(response.statusCode)) {
      await _check(response, {400, 501});
      _rejectsConditionals = true;
      // A hash-addressed path can only be reused for the exact same content.
      await publishVerified(path, payload);
      return;
    }
    await _check(response, {200, 201, 204, 412});
    if (expected != await _remoteDigest(path, length)) {
      throw const DavFailure(DavProblem.damaged);
    }
  }

  Future<DavCapabilities> probe() async {
    final probe = '${profile.remote}/probe-${_uuid.v4()}';
    await ensure(probe);
    final source = '$probe/source';
    final target = '$probe/target';
    var verified = false;
    try {
      var first = await _send(
        'PUT',
        _uri(source),
        body: [76],
        headers: {'If-None-Match': '*'},
      );
      if (const {400, 501}.contains(first.statusCode)) {
        await _check(first, {400, 501});
        _rejectsConditionals = true;
        first = await _send('PUT', _uri(source), body: [76]);
      }
      await _check(first, {200, 201, 204});
      final etag = first.headers.value('ETag') != null;
      var conditional = false;
      if (!_rejectsConditionals) {
        final response = await _send(
          'PUT',
          _uri(source),
          body: [76],
          headers: {'If-None-Match': '*'},
        );
        conditional = response.statusCode == 412;
        await _check(response, {200, 201, 204, 400, 412, 501});
      }
      final move = await _send(
        'MOVE',
        _uri(source),
        headers: {'Destination': _uri(target).toString(), 'Overwrite': 'F'},
      );
      final moved = const {201, 204}.contains(move.statusCode);
      await _check(move, {201, 204, 400, 403, 405, 409, 501});
      if (!(await list(probe)).contains(moved ? 'target' : 'source')) {
        throw const DavFailure(DavProblem.protocol);
      }
      final get = await _send('GET', _uri(moved ? target : source));
      final readEtag = get.headers.value('ETag') != null;
      final bytes = <int>[];
      if (get.statusCode != 200) await _check(get, {200});
      await for (final chunk in get.timeout(_wait)) {
        if (bytes.length + chunk.length > 1) {
          throw const DavFailure(DavProblem.damaged);
        }
        bytes.addAll(chunk);
      }
      if (bytes.singleOrNull != 76) throw const DavFailure(DavProblem.damaged);
      verified = true;
      return (etag: etag || readEtag, conditional: conditional, move: moved);
    } finally {
      try {
        await _check(await _send('DELETE', _uri(probe, directory: true)), {
          200,
          204,
          404,
        });
      } on DavFailure catch (failure) {
        // Keep the primary failure if verification also failed.
        if (verified) {
          if (failure.problem == DavProblem.offline ||
              failure.problem == DavProblem.timeout) {
            try {
              await _check(
                await _send('DELETE', _uri(probe, directory: true)),
                {200, 204, 404},
              );
            } on Exception {
              throw const DavFailure(DavProblem.cleanup);
            }
          } else {
            throw const DavFailure(DavProblem.cleanup);
          }
        }
      } on Exception {
        if (verified) throw const DavFailure(DavProblem.cleanup);
      }
    }
  }
}
