import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../domain/update_manifest.dart';
import 'update_transport.dart';
import 'update_source.dart';

typedef DownloadProgress = ({int received, int? total, double bytesPerSecond});

class UpdateDownload {
  UpdateDownload(
    this.directory,
    this.availableBytes, {
    this.transport = const UpdateTransport(),
  });

  final Directory directory;
  final Future<int> Function() availableBytes;
  final UpdateTransport transport;
  HttpClient? _client;
  bool _active = false;
  bool _cancelled = false;
  bool _cleaning = false;
  static final _cacheName = RegExp(r'^([0-9a-f]{64})\.(apk|part\.apk)$');

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  void _checkCancellation() {
    if (_cancelled) throw const UpdateException(UpdateIssue.cancelled);
  }

  File _file(UpdateManifest update, String extension) => File(
    '${directory.path}${Platform.pathSeparator}${update.sha256}.$extension',
  );

  Future<void> clean({String? keep, bool discard = false}) async {
    if (_active || _cleaning) return;
    _cleaning = true;
    try {
      if (!await directory.exists()) return;
      final expire = DateTime.now().subtract(const Duration(days: 7));
      final files =
          <({File file, String hash, bool complete, FileStat stat})>[];
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File) continue;
        final match = _cacheName.firstMatch(entry.uri.pathSegments.last);
        if (match == null) continue;
        files.add((
          file: entry,
          hash: match[1]!,
          complete: match[2] == 'apk',
          stat: await entry.stat(),
        ));
      }
      files.sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
      final eligible = files.where(
        (item) =>
            (keep == null || item.hash == keep) &&
            item.stat.size > 0 &&
            item.stat.size <= UpdateManifest.maxApkBytes &&
            item.stat.modified.isAfter(expire),
      );
      final newest = discard ? null : eligible.firstOrNull;
      final retained = newest == null
          ? null
          : eligible.firstWhere(
              (item) => item.hash == newest.hash && item.complete,
              orElse: () => newest,
            );
      for (final item in files) {
        if (item.file != retained?.file) await item.file.delete();
      }
    } finally {
      _cleaning = false;
    }
  }

  Future<File> run(
    UpdateManifest update, {
    required void Function(DownloadProgress) progress,
    required void Function() verifying,
    required Future<void> Function(File) verifyPackage,
    Future<bool> Function()? permitted,
    UpdateOrigin preferred = UpdateOrigin.automatic,
    void Function(Uri)? onSource,
  }) async {
    if (_active || _cleaning) {
      throw const UpdateException(UpdateIssue.unavailable);
    }
    _active = true;
    _cancelled = false;
    try {
      await directory.create(recursive: true);
      final target = _file(update, 'apk');
      final partial = _file(update, 'part.apk');
      if (await target.exists()) {
        try {
          await _verify(target, update, verifying, verifyPackage);
          return target;
        } on UpdateException catch (error) {
          if (error.issue != UpdateIssue.integrity) rethrow;
          await target.delete();
        }
      }
      if (await partial.exists() && update.bytes == await partial.length()) {
        try {
          await _verify(partial, update, verifying, verifyPackage);
          return await partial.rename(target.path);
        } on UpdateException catch (error) {
          if (error.issue != UpdateIssue.integrity) rethrow;
          await partial.delete();
        }
      }

      UpdateException? failure;
      final urls = preferred == UpdateOrigin.automatic
          ? update.urls
          : [
              ...update.urls.where((url) => UpdateOrigin.of(url) == preferred),
              ...update.urls.where((url) => UpdateOrigin.of(url) != preferred),
            ];
      final sources = [
        for (final url in urls) (url: url, allowRestart: urls.length == 1),
      ];
      for (var index = 0; index < sources.length; index++) {
        final (url: url, allowRestart: allowRestart) = sources[index];
        onSource?.call(url);
        // A corrupt retained prefix gets one clean attempt from this source.
        final hasPrefix = await partial.exists() && await partial.length() > 0;
        for (var attempt = 0; attempt < (hasPrefix ? 2 : 1); attempt++) {
          final client = _client = transport.client();
          try {
            final transferred = await _transfer(
              client,
              url,
              partial,
              update.bytes,
              progress,
              permitted,
              allowRestart: allowRestart,
            );
            if (!transferred) {
              sources.add((url: url, allowRestart: true));
              break;
            }
            await _verify(partial, update, verifying, verifyPackage);
            return await partial.rename(target.path);
          } on UpdateException catch (error) {
            _checkCancellation();
            failure = error;
            if (error.issue == UpdateIssue.integrity) {
              if (await partial.exists()) await partial.delete();
              continue;
            }
            if (error.issue != UpdateIssue.network &&
                error.issue != UpdateIssue.unavailable &&
                error.issue != UpdateIssue.configuration) {
              if (error.issue != UpdateIssue.storage &&
                  error.issue != UpdateIssue.cancelled &&
                  await partial.exists()) {
                await partial.delete();
              }
              rethrow;
            }
            break;
          } on HttpException {
            _checkCancellation();
            failure = const UpdateException(UpdateIssue.network);
            break;
          } on SocketException {
            _checkCancellation();
            failure = const UpdateException(UpdateIssue.network);
            break;
          } on TlsException {
            _checkCancellation();
            failure = const UpdateException(UpdateIssue.network);
            break;
          } on TimeoutException {
            _checkCancellation();
            failure = const UpdateException(UpdateIssue.network);
            break;
          } finally {
            client.close(force: true);
            _client = null;
          }
        }
      }
      throw failure ?? const UpdateException(UpdateIssue.unavailable);
    } on FileSystemException {
      throw const UpdateException(UpdateIssue.storage);
    } finally {
      _active = false;
    }
  }

  Future<void> _verify(
    File file,
    UpdateManifest update,
    void Function() verifying,
    Future<void> Function(File) verifyPackage,
  ) async {
    _checkCancellation();
    verifying();
    final length = await file.length();
    if (length == 0 ||
        length > UpdateManifest.maxApkBytes ||
        (update.bytes != null && length != update.bytes) ||
        (await sha256.bind(file.openRead()).first).toString() !=
            update.sha256) {
      throw const UpdateException(UpdateIssue.integrity);
    }
    _checkCancellation();
    await verifyPackage(file);
    _checkCancellation();
  }

  Future<void> _space(int received, int? total) async {
    const reserve = 16 * 1024 * 1024;
    // Allow for the installer's private staging copy in addition to this file.
    final expected = total ?? received + 8 * 1024 * 1024;
    if (await availableBytes() < reserve + expected + expected - received) {
      throw const UpdateException(UpdateIssue.storage);
    }
  }

  Future<bool> _transfer(
    HttpClient client,
    Uri url,
    File partial,
    int? expectedSize,
    void Function(DownloadProgress) progress,
    Future<bool> Function()? permitted, {
    required bool allowRestart,
  }) async {
    Future<void> checkNetwork() async {
      if (permitted != null && !await permitted()) {
        throw const UpdateException(UpdateIssue.cancelled);
      }
    }

    _checkCancellation();
    await checkNetwork();
    var received = await partial.exists() ? await partial.length() : 0;
    if (received >= UpdateManifest.maxApkBytes ||
        (expectedSize != null && received > expectedSize)) {
      await partial.delete();
      received = 0;
    }
    final response = await transport.get(client, url, offset: received);
    _checkCancellation();
    transport.requireIdentity(response);
    final length = response.contentLength >= 0 ? response.contentLength : null;
    int? total;
    if (response.statusCode == HttpStatus.partialContent && received > 0) {
      final header =
          response.headers.value(HttpHeaders.contentRangeHeader) ?? '';
      final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(header);
      final start = int.tryParse(range?.group(1) ?? '');
      final end = int.tryParse(range?.group(2) ?? '');
      total = int.tryParse(range?.group(3) ?? '');
      if (start != received ||
          total == null ||
          end != total - 1 ||
          total <= received ||
          (length != null && length != total - received)) {
        throw const UpdateException(UpdateIssue.integrity);
      }
    } else if (response.statusCode == HttpStatus.ok) {
      // Preserve the prefix until other mirrors have had a chance to resume it.
      if (received > 0 && !allowRestart) return false;
      received = 0;
      total = length;
    } else if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
        received > 0) {
      throw const UpdateException(UpdateIssue.integrity);
    } else {
      throw const UpdateException(UpdateIssue.unavailable);
    }
    if (total != null &&
        (total > UpdateManifest.maxApkBytes ||
            (expectedSize != null && total != expectedSize))) {
      throw const UpdateException(UpdateIssue.integrity);
    }
    total ??= expectedSize;
    await _space(received, total);
    final initial = received;
    var nextSpaceCheck = received + 8 * 1024 * 1024;
    final timer = Stopwatch()..start();
    var last = 0;
    void report() {
      final time = timer.elapsedMilliseconds;
      last = time;
      progress((
        received: received,
        total: total,
        bytesPerSecond: time <= 0 ? 0 : (received - initial) * 1000 / time,
      ));
    }

    final output = await partial.open(
      mode: received == 0 ? FileMode.write : FileMode.append,
    );
    try {
      report();
      await for (final chunk in response.timeout(transport.timeout)) {
        _checkCancellation();
        received += chunk.length;
        if (received > (total ?? UpdateManifest.maxApkBytes)) {
          throw const UpdateException(UpdateIssue.integrity);
        }
        if (received >= nextSpaceCheck) {
          await _space(received, total);
          nextSpaceCheck = received + 8 * 1024 * 1024;
        }
        await output.writeFrom(chunk);
        if (timer.elapsedMilliseconds - last >= 240) {
          await checkNetwork();
          report();
        }
      }
      _checkCancellation();
      await checkNetwork();
      await output.flush();
      report();
      if (total != null && received != total) {
        throw const UpdateException(UpdateIssue.network);
      }
    } finally {
      await output.close();
    }
    return true;
  }
}
