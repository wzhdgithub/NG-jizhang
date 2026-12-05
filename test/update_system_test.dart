import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accounting/features/updates/application/update_controller.dart';
import 'package:accounting/features/updates/domain/update_manifest.dart';
import 'package:accounting/features/updates/infrastructure/android_update.dart';
import 'package:accounting/features/updates/infrastructure/update_download.dart';
import 'package:accounting/features/updates/infrastructure/update_source.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dav_fixture.dart';
import 'support/update_fixture.dart';

const package = 'dev.localfinance.accounting.settingsqa';

Matcher issue(UpdateIssue issue) => throwsA(
  isA<UpdateException>().having((error) => error.issue, 'issue', issue),
);

void main() {
  late DavFixture certificates;
  late UpdateFixture fixture;
  late Directory directory;
  setUpAll(() async => certificates = await DavFixture.start());
  tearDownAll(() => certificates.close());
  setUp(() async {
    fixture = await UpdateFixture.start(
      await File.fromUri(certificates.directory.uri.resolve('certificate.pem'))
          .readAsBytes(),
      await File.fromUri(certificates.directory.uri.resolve('key.pem'))
          .readAsBytes(),
      timeout: const Duration(milliseconds: 600),
    );
    fixture.primary = await fixture.sign(fixture.payload());
    directory = await Directory.systemTemp.createTemp('accounting-update-qa-');
  });
  tearDown(() async {
    await fixture.close();
    await directory.delete(recursive: true);
  });

  test('validates signed schema, channel, package, HTTPS, version bounds and signature', () async {
    expect((await fixture.source().fetch(package)).manifest.versionCode, 2);
    await expectLater(
      fixture.source(trusted: false).fetch(package),
      issue(UpdateIssue.untrusted),
    );
    await expectLater(
      fixture.source().fetch('another.package'),
      issue(UpdateIssue.configuration),
    );
    for (final invalid in <Map<String, Object?>>[
      {'schemaVersion': 2},
      {'channel': 'beta'},
      {'versionCode': 0},
      {'minimumSupportedVersionCode': 3},
      {'apkUrl': 'http://example.org/apk'},
      {'sha256': 'wrong'},
      {'releaseNotes': null},
    ]) {
      fixture.primary = await fixture.sign(fixture.payload()..addAll(invalid));
      await expectLater(
        fixture.source().fetch(package),
        issue(UpdateIssue.configuration),
      );
    }
    fixture.primary = '{';
    await expectLater(
      fixture.source().fetch(package),
      issue(UpdateIssue.configuration),
    );
    fixture.primary = null;
    await expectLater(
      fixture.source().fetch(package),
      issue(UpdateIssue.unavailable),
    );
    await expectLater(
      fixture.source(sources: [fixture.url('redirect')]).fetch(package),
      issue(UpdateIssue.configuration),
    );
  });

  test(
    'switches after timeout and rejects an authenticated rollback',
    () async {
      final previous = (await fixture.source().fetch(package)).manifest;
      final release = Completer<void>();
      fixture.primaryDelay = release.future;
      fixture.alternate = await fixture.sign(fixture.payload(code: 3));
      try {
        expect((await fixture.source().fetch(package)).manifest.versionCode, 3);
        fixture.primaryDelay = null;
        fixture.primary = await fixture.sign(fixture.payload(code: 1));
        fixture.alternate = null;
        await expectLater(
          fixture.source().fetch(package, previous: previous),
          issue(UpdateIssue.untrusted),
        );
      } finally {
        release.complete();
      }
    },
  );

  test('anonymous Gitee discovery ignores prereleases and reconciles signed mirrors', () async {
    final domestic = fixture.url('api/v5/repos/qa/mirror/releases/latest');
    final source = UpdateSource(
      publicKey: fixture.publicKey,
      domestic: domestic,
      sources: [fixture.url('stable')],
      transport: fixture.transport,
    );
    Future<String> envelope(int code) =>
        fixture.sign(fixture.payload(code: code, package: stablePackage));
    fixture.giteeEnvelope = await envelope(3);
    fixture.primary = await envelope(2);
    expect((await source.fetch(stablePackage)).endpoint.toString(), domestic);
    fixture.primary = await envelope(4);
    expect((await source.fetch(stablePackage)).manifest.versionCode, 4);
    fixture.primary = null;
    expect((await source.fetch(stablePackage)).manifest.versionCode, 3);
    fixture.giteePrerelease = true;
    fixture.primary = await envelope(2);
    expect((await source.fetch(stablePackage)).manifest.versionCode, 2);
    fixture.primary = null;
    await expectLater(
      source.fetch(stablePackage),
      issue(UpdateIssue.configuration),
    );
  });

  test(
    'downloads the preferred ABI and removes a stale universal partial',
    () async {
      final compact = List<int>.filled(4096, 52);
      fixture.mirror = compact;
      final digest = sha256.convert(compact).toString();
      final oldPartial = File.fromUri(
        directory.uri.resolve('${sha256.convert(fixture.apk)}.part.apk'),
      );
      await oldPartial.writeAsBytes([1, 2, 3]);
      final payload = fixture.payload()
        ..['apkVariants'] = {
          'arm64-v8a': {
            'apkUrl': fixture.url('mirror'),
            'fallbackApkUrls': <String>[],
            'apkBytes': compact.length,
            'sha256': digest,
          },
          'armeabi-v7a': {
            'apkUrl': fixture.url('apk'),
            'fallbackApkUrls': <String>[],
            'apkBytes': fixture.apk.length,
            'sha256': sha256.convert(fixture.apk).toString(),
          },
        };
      fixture.primary = await fixture.sign(payload);
      final platform = _Platform(
        directory,
        {},
        supportedAbis: ['arm64-v8a', 'armeabi-v7a'],
      );
      final container = _container(fixture, platform);
      addTearDown(container.dispose);
      final controller = container.read(updateControllerProvider.notifier);
      await controller.checkManually();
      expect(
        container.read(updateControllerProvider).update!.bytes,
        compact.length,
      );
      expect(await oldPartial.exists(), isFalse);
      await controller.download();
      expect(container.read(updateControllerProvider).phase, UpdatePhase.ready);
      expect(platform.verified, compact);
      expect(
        (await directory.list().toList()).single.uri.pathSegments.last,
        '$digest.apk',
      );

      final legacy = await fixture.source().verify(fixture.primary!, package);
      expect(legacy.bytes, fixture.apk.length);
      final preferred = await fixture.source().verify(
        fixture.primary!,
        package,
        supportedAbis: ['unsupported', 'armeabi-v7a', 'arm64-v8a'],
      );
      expect(preferred.bytes, fixture.apk.length);
      final cached = _container(fixture, platform);
      addTearDown(cached.dispose);
      await cached.read(updateControllerProvider.notifier).startup();
      expect(cached.read(updateControllerProvider).update!.sha256, digest);
      expect(fixture.manifestRequests, 2);
    },
  );

  test(
    'rejects unsigned variant changes and same-version variant replacement',
    () async {
      final target = {
        'apkUrl': fixture.url('mirror'),
        'fallbackApkUrls': <String>[],
        'apkBytes': 1,
        'sha256': 'a' * 64,
      };
      final payload = fixture.payload()..['apkVariants'] = {'x86_64': target};
      final envelope = await fixture.sign(payload);
      final source = fixture.source();
      final previous = await source.verify(
        envelope,
        package,
        supportedAbis: ['x86_64'],
      );
      target['sha256'] = 'b' * 64;
      final tampered = jsonDecode(envelope) as Map<String, dynamic>
        ..['payload'] = base64Encode(utf8.encode(jsonEncode(payload)));
      await expectLater(
        source.verify(jsonEncode(tampered), package),
        issue(UpdateIssue.untrusted),
      );
      fixture.primary = await fixture.sign(payload);
      await expectLater(
        source.fetch(package, previous: previous),
        issue(UpdateIssue.untrusted),
      );
      target['apkUrl'] = 'http://localhost/';
      await expectLater(
        source.verify(await fixture.sign(payload), package),
        issue(UpdateIssue.configuration),
      );
    },
  );

  test(
    'compares integer version codes and distinguishes incompatible devices',
    () async {
      for (final (code, sdk, phase) in [
        (1, 35, UpdatePhase.current),
        (2, 35, UpdatePhase.current),
        (3, 35, UpdatePhase.available),
        (3, 36, UpdatePhase.failed),
      ]) {
        fixture.primary = await fixture.sign(
          fixture.payload(code: code, sdk: sdk),
        );
        final state = await _check(fixture, _Platform(directory, {}, build: 2));
        expect(state.phase, phase);
        if (sdk > 35) expect(state.issue, UpdateIssue.incompatible);
      }
    },
  );

  test('startup cache, manual refresh, disabled auto check and skipped/forced releases', () async {
    final prefs = <String, Object?>{};
    final platform = _Platform(directory, prefs);
    final first = _container(fixture, platform);
    final controller = first.read(updateControllerProvider.notifier);
    await controller.startup();
    await controller.startup();
    expect(fixture.manifestRequests, 2);
    final update = first.read(updateControllerProvider).update!;
    await controller.skip(update);
    expect(first.read(updateControllerProvider).phase, UpdatePhase.idle);
    first.dispose();

    final second = _container(fixture, platform);
    final next = second.read(updateControllerProvider.notifier);
    await next.startup();
    expect(second.read(updateControllerProvider).phase, UpdatePhase.idle);
    expect(fixture.manifestRequests, 2);
    fixture.primary = await fixture.sign(fixture.payload(force: true));
    await next.checkManually();
    expect(fixture.manifestRequests, 4);
    final forced = second.read(updateControllerProvider).update!;
    expect(forced.requiresUpdate(1), isTrue);
    await next.skip(forced);
    expect(second.read(updateControllerProvider).phase, UpdatePhase.available);
    await next.later(forced);
    second.dispose();

    final third = _container(fixture, platform);
    final resumed = third.read(updateControllerProvider.notifier);
    await resumed.startup();
    expect(third.read(updateControllerProvider).phase, UpdatePhase.idle);
    await resumed.setAuto(false);
    third.dispose();
    final fourth = _container(fixture, platform);
    await fourth.read(updateControllerProvider.notifier).startup();
    expect(fixture.manifestRequests, 4);
    expect(fourth.read(updateControllerProvider).auto, isFalse);
    fourth.dispose();
    expect(
      UpdateManifest.decode(
        utf8.encode(jsonEncode(fixture.payload(minimumCode: 2))),
      ).requiresUpdate(1),
      isTrue,
    );
  });

  test('cancels a single active download, resumes via Range from a mirror and verifies bytes', () async {
    final manifest = (await fixture.source().fetch(package)).manifest;
    final download = UpdateDownload(
      directory,
      () async => 1024 * 1024 * 1024,
      transport: fixture.transport,
    );
    final pause = Completer<void>();
    fixture.pauseDownload = pause.future;
    var verified = 0;
    Future<File> run() => download.run(
      manifest,
      progress: (_) {},
      verifying: () {},
      verifyPackage: (_) async {
        verified++;
      },
    );
    final first = expectLater(run(), issue(UpdateIssue.cancelled));
    final partial = File.fromUri(
      directory.uri.resolve('${manifest.sha256}.part.apk'),
    );
    try {
      final wait = Stopwatch()..start();
      while ((!await partial.exists() || await partial.length() == 0) &&
          wait.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await partial.length(), greaterThan(0));
      await expectLater(run(), issue(UpdateIssue.unavailable));
      await download.clean(discard: true);
      expect(await partial.exists(), isTrue);
      download.cancel();
      await first;
    } finally {
      pause.complete();
    }
    fixture.pauseDownload = null;
    fixture.rejectPrimaryApk = true;
    final result = await run();
    expect(await result.readAsBytes(), fixture.apk);
    expect(fixture.ranges.whereType<String>().last, startsWith('bytes='));
    expect(verified, 1);
    expect(await partial.exists(), isFalse);
  });

  test(
    'preserves the partial download when the first source ignores Range',
    () async {
      final manifest = (await fixture.source().fetch(package)).manifest;
      final partial = File.fromUri(
        directory.uri.resolve('${manifest.sha256}.part.apk'),
      );
      await partial.writeAsBytes(fixture.apk.sublist(0, 4096));
      fixture.primarySupportsRange = false;
      final download = UpdateDownload(
        directory,
        () async => 1024 * 1024 * 1024,
        transport: fixture.transport,
      );
      final received = <int>[];
      final file = await download.run(
        manifest,
        progress: (report) => received.add(report.received),
        verifying: () {},
        verifyPackage: (_) async {},
      );
      expect(await file.readAsBytes(), fixture.apk);
      expect(fixture.ranges, ['bytes=4096-', 'bytes=4096-']);
      expect(received.first, 4096);
    },
  );

  test('a denied automatic transfer opens no HTTP download', () async {
    final update = (await fixture.source().fetch(package)).manifest;
    final downloader = UpdateDownload(
      directory,
      () async => 1024 * 1024 * 1024,
      transport: fixture.transport,
    );
    await expectLater(
      downloader.run(
        update,
        permitted: () async => false,
        progress: (_) {},
        verifying: () {},
        verifyPackage: (_) async {},
      ),
      issue(UpdateIssue.cancelled),
    );
    expect(fixture.ranges, isEmpty);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('keeps one resumable update and clears only managed files', () async {
    final manifest = (await fixture.source().fetch(package)).manifest;
    final download = UpdateDownload(directory, () async => 1024 * 1024);
    Future<File> seed(String name, DateTime modified) async {
      final file = File.fromUri(directory.uri.resolve(name));
      await file.writeAsBytes([1, 2, 3]);
      await file.setLastModified(modified);
      return file;
    }

    final now = DateTime.now();
    final partial = await seed('${manifest.sha256}.part.apk', now);
    final older = await seed(
      '${'a' * 64}.apk',
      now.subtract(const Duration(days: 1)),
    );
    final expired = await seed(
      '${'b' * 64}.apk',
      now.subtract(const Duration(days: 8)),
    );
    final unrelated = await seed('export.apk', now);
    await download.clean(keep: manifest.sha256);
    expect(await partial.exists(), isTrue);
    expect(await older.exists(), isFalse);
    expect(await expired.exists(), isFalse);
    await download.clean(discard: true);
    expect(await partial.exists(), isFalse);
    expect(await unrelated.exists(), isTrue);
  });

  test(
    'rejects low storage and corrupt file, restarts when Range is ignored',
    () async {
      final manifest = (await fixture.source().fetch(package)).manifest;
      final partial = File.fromUri(
        directory.uri.resolve('${manifest.sha256}.part.apk'),
      );
      await partial.writeAsBytes([1, 2, 3]);
      fixture.supportRange = false;
      var free = 0;
      final download = UpdateDownload(
        directory,
        () async => free,
        transport: fixture.transport,
      );
      Future<File> run() => download.run(
        manifest,
        progress: (_) {},
        verifying: () {},
        verifyPackage: (_) async {},
      );
      await expectLater(run(), issue(UpdateIssue.storage));
      free = 1024 * 1024 * 1024;
      final original = fixture.apk;
      fixture.apk = List.filled(fixture.apk.length, 99);
      await expectLater(run(), issue(UpdateIssue.integrity));
      fixture.apk = original;
      await partial.writeAsBytes([1, 2, 3]);
      expect(await (await run()).readAsBytes(), original);
    },
  );

  test('streams unknown totals without inventing a fraction and retains APK failure feedback', () async {
    fixture.unknownLength = true;
    fixture.primary = await fixture.sign(
      fixture.payload()..['apkBytes'] = null,
    );
    final manifest = (await fixture.source().fetch(package)).manifest;
    final reports = <DownloadProgress>[];
    final download = UpdateDownload(
      directory,
      () async => 1024 * 1024 * 1024,
      transport: fixture.transport,
    );
    for (final failure in [
      UpdateIssue.package,
      UpdateIssue.signature,
      UpdateIssue.version,
    ]) {
      await expectLater(
        download.run(
          manifest,
          progress: reports.add,
          verifying: () {},
          verifyPackage: (_) async => throw UpdateException(failure),
        ),
        issue(failure),
      );
    }
    expect(reports, isNotEmpty);
    expect(reports.every((progress) => progress.total == null), isTrue);
    expect(reports.last.received, fixture.apk.length);
  });
}

ProviderContainer _container(UpdateFixture fixture, _Platform platform) =>
    ProviderContainer(
      overrides: [
        updateSourceProvider.overrideWithValue(fixture.source()),
        androidUpdateProvider.overrideWithValue(platform),
      ],
    );

Future<UpdateState> _check(UpdateFixture fixture, _Platform platform) async {
  final container = _container(fixture, platform);
  try {
    await container.read(updateControllerProvider.notifier).checkManually();
    return container.read<UpdateState>(updateControllerProvider);
  } finally {
    container.dispose();
  }
}

class _Platform extends AndroidUpdate {
  _Platform(
    this.folder,
    this.prefs, {
    this.build = 1,
    this.supportedAbis = const [],
  });
  final Directory folder;
  final Map<String, Object?> prefs;
  final int build;
  final List<String> supportedAbis;
  List<int>? verified;

  @override
  Future<AppIdentity> identity() async => (
    name: 'Synthetic',
    package: package,
    version: '0.1.0',
    build: build,
    minimumSdk: 24,
    sdk: 35,
    supportedAbis: supportedAbis,
  );

  @override
  Future<Directory> directory() async => folder;

  @override
  Future<int> freeBytes() async => 1024 * 1024 * 1024;

  @override
  Future<void> verify(File file, UpdateManifest manifest) async {
    verified = await file.readAsBytes();
  }

  @override
  Future<Map<String, Object?>> settings() async => Map.of(prefs);

  @override
  Future<void> save(Map<String, Object?> values) async => prefs.addAll(values);
}
