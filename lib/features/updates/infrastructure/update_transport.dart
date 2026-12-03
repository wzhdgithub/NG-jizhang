import 'dart:async';
import 'dart:io';

import '../domain/update_manifest.dart';

class UpdateTransport {
  const UpdateTransport({this.timeout = const Duration(seconds: 10)});
  final Duration timeout;

  HttpClient client() => HttpClient()
    ..connectionTimeout = timeout
    ..autoUncompress = false;

  Future<HttpClientResponse> get(
    HttpClient client,
    Uri source, {
    int offset = 0,
  }) async {
    final deadline = Stopwatch()..start();
    var uri = source;
    for (var i = 0; i <= 5; i++) {
      uri = updateHttpsUri(uri.toString());
      final request = await client
          .getUrl(uri)
          .timeout(timeout - deadline.elapsed);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      }
      final response = await request.close().timeout(
        timeout - deadline.elapsed,
      );
      if (!const [301, 302, 303, 307, 308].contains(response.statusCode)) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null || i == 5) break;
      uri = uri.resolve(location);
      await response.drain<void>().timeout(timeout - deadline.elapsed);
    }
    throw const UpdateException(UpdateIssue.unavailable);
  }

  void requireIdentity(HttpClientResponse response) {
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const UpdateException(UpdateIssue.configuration);
    }
  }
}
