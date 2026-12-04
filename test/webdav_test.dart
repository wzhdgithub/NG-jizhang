import 'dart:io';
import 'dart:typed_data';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/sync/data/cloud_backups.dart';
import 'package:accounting/features/sync/data/cloud_sync.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dav_fixture.dart';
import 'support/ledger_fixture.dart';

void main() {
  late DavFixture dav;
  late Directory firstDir, secondDir;
  late LedgerDatabase first, second;

  setUp(() async {
    dav = await DavFixture.start();
    addTearDown(dav.close);
    firstDir = await dav.directory.createTemp('first-');
    secondDir = await dav.directory.createTemp('second-');
    first = LedgerDatabase.open(
      File.fromUri(firstDir.uri.resolve('ledger.sqlite')),
    );
    second = LedgerDatabase.open(
      File.fromUri(secondDir.uri.resolve('ledger.sqlite')),
    );
    addTearDown(first.close);
    addTearDown(second.close);
  });

  DavClient connection(CloudProfile profile, {Future<bool> Function()? wifi}) {
    final client = dav.client(profile, wifi: wifi);
    addTearDown(client.close);
    return client;
  }

  test('manual DAV uses mobile and VPN while automatic DAV rechecks the default network', () async {
    final profile = dav.profile(wifiOnly: true);
    var state = CloudNetwork.mobile;
    final manual = DavClient(
      profile,
      client: HttpClient(context: dav.trust),
      network: () async => state,
    );
    addTearDown(manual.close);
    expect((await manual.probe()).etag, isTrue);
    state = CloudNetwork.vpn;
    expect((await manual.probe()).etag, isTrue);
    state = CloudNetwork.unknown;
    expect((await manual.probe()).etag, isTrue);
    state = CloudNetwork.offline;
    await expectLater(
      manual.probe(),
      throwsA(
        isA<DavFailure>().having(
          (error) => error.problem,
          'problem',
          DavProblem.offline,
        ),
      ),
    );

    final automatic = DavClient(
      profile,
      client: HttpClient(context: dav.trust),
      network: () async => state,
      restrictToWifi: true,
    );
    addTearDown(automatic.close);
    state = CloudNetwork.wifi;
    await automatic.ensure('qa-auto');
    state = CloudNetwork.mobile;
    final before = dav.calls;
    await expectLater(
      automatic.list('qa-auto'),
      throwsA(
        isA<DavFailure>().having(
          (error) => error.problem,
          'problem',
          DavProblem.wifi,
        ),
      ),
    );
    expect(dav.calls, before);
    state = CloudNetwork.wifi;
    expect(await automatic.list('qa-auto'), isEmpty);
  });

  test('HTTPS verifies permissions and capabilities, handles retry limits and Wi-Fi only', () async {
    final client = connection(dav.profile());
    expect(await client.probe(), (etag: true, conditional: true, move: true));
    dav.supportsMove = false;
    dav.supportsConditional = false;
    expect(await client.probe(), (etag: true, conditional: false, move: false));
    final calls = dav.calls;
    final wifi = connection(
      dav.profile(wifiOnly: true),
      wifi: () async => false,
    );
    await expectLater(
      wifi.probe(),
      throwsA(
        isA<DavFailure>().having((e) => e.problem, 'type', DavProblem.wifi),
      ),
    );
    expect(dav.calls, calls);
    dav.reject = true;
    await expectLater(
      client.probe(),
      throwsA(
        isA<DavFailure>().having(
          (e) => e.problem,
          'type',
          DavProblem.authorization,
        ),
      ),
    );
    dav.reject = false;
    dav.rateLimited = true;
    await expectLater(
      client.probe(),
      throwsA(
        isA<DavFailure>()
            .having((e) => e.problem, 'type', DavProblem.limit)
            .having((e) => e.retryAfter, 'retry', const Duration(minutes: 10)),
      ),
    );
  });

  test('encrypted and plaintext cloud archives coexist and restore to a new device safely', () async {
    const secret = 'Synthetic backup credentials';
    final source = await LedgerFixture.create(first);
    final original = await source.post(source.expense(670));
    final receiver = await LedgerFixture.create(second);
    final previous = await receiver.post(receiver.expense(300));
    final receiverId = await receiver.repo.outbox.localDeviceId();
    final sending = LedgerBackups(firstDir, first);
    await CloudBackups(connection(dav.profile(key: secret)), sending).upload();
    await CloudBackups(connection(dav.profile()), sending).upload();
    final receiving = CloudBackups(
      connection(dav.profile()),
      LedgerBackups(secondDir, second),
    );
    final history = await receiving.history();
    final sealed = history.singleWhere((item) => item.encrypted);
    final plain = history.singleWhere((item) => !item.encrypted);
    await expectLater(
      receiving.restore(sealed, password: 'Bad synthetic credential'),
      throwsA(anything),
    );
    expect(await receiver.repo.find(previous.id), isNotNull);
    await receiving.restore(sealed, password: secret);
    expect(await receiver.repo.find(original.id), isNotNull);
    expect(await receiver.repo.find(previous.id), isNull);
    expect(await receiver.repo.outbox.localDeviceId(), receiverId);
    await receiving.restore(plain);
    expect(await receiver.repo.checkIntegrity(), isEmpty);
    expect(dav.files.keys.every((path) => path.contains('/backups/')), isTrue);
  });

  test('two ledgers resume lost acknowledgement, merge edits and propagate deletion without duplicate entries', () async {
    dav.supportsConditional = false;
    dav.supportsMove = false;
    dav.rejectsConditional = true;
    final draft = await LedgerFixture.create(first);
    final repo = draft.repo;
    final initial = await draft.post(draft.expense(1000));
    await repo.markReimbursement(initial);
    final remote = DriftLedgerRepository(second);
    final profile = dav.profile();
    final a = SyncLedger(first, profile.scope);
    final b = SyncLedger(second, profile.scope);
    final upload = CloudSync(connection(profile), a, firstDir);
    final pull = CloudSync(connection(profile), b, secondDir);

    dav.failAfterPut = true;
    await expectLater(upload.run(), throwsA(isA<DavFailure>()));
    final before = dav.puts;
    await upload.run();
    expect(dav.puts, before);
    await pull.run();
    expect((await remote.reimbursement(initial.id))?.remainingMinor, 1000);
    expect((await remote.balance(draft.cash.id)).minor, BigInt.from(-1000));

    final original = (await repo.find(initial.id))!;
    await repo.replace(
      id: initial.id,
      expectedVersion: original.version,
      draft: draft.expense(1200),
      occurredAt: LedgerFixture.at,
      memo: 'A',
    );
    final remoteCard = await remote.createAccount(
      bookId: draft.book.id,
      name: draft.card.name,
      currency: draft.card.currency,
      kind: draft.card.kind,
    );
    await remote.replace(
      id: initial.id,
      expectedVersion: original.version,
      draft: draft.expense(1350, account: remoteCard),
      occurredAt: LedgerFixture.at,
      memo: 'B',
    );
    await upload.run();
    await pull.run();
    await upload.run();
    final conflict = (await a.conflicts()).single;
    expect(conflict.current?.memo, 'A');
    expect(conflict.incoming.memo, 'B');
    final comparison = await a.compare(conflict);
    expect(comparison.current?.accounts[draft.cash.id], draft.cash.name);
    expect(comparison.incoming.accounts[remoteCard.id], remoteCard.name);
    expect(comparison.incoming.categories[draft.food.id], draft.food.name);
    expect(comparison.incoming.reimbursement, isTrue);
    await a.resolve(
      conflict.operationId,
      expectedVersion: conflict.current!.version,
      useIncoming: true,
    );
    await upload.run();
    await pull.run();
    expect(
      (await repo.find(initial.id))!.version,
      (await remote.find(initial.id))!.version,
    );
    expect((await remote.totals(draft.book.id)).expense, BigInt.from(1350));
    expect(await b.conflicts(), isEmpty);

    final current = (await remote.find(initial.id))!;
    await remote.delete(initial.id, expectedVersion: current.version);
    await pull.run();
    await upload.run();
    expect((await repo.find(initial.id))!.deletedAt, isNotNull);
    expect((await repo.totals(draft.book.id)).expense, BigInt.zero);
    expect(await repo.checkIntegrity(), isEmpty);
    expect(await remote.checkIntegrity(), isEmpty);
    expect((await pull.run()).uploaded, 0);
  });

  test(
    'attachments are opt-in and delete markers reach the original device',
    () async {
      final draft = await LedgerFixture.create(first);
      final bill = await draft.post(draft.expense(1000));
      await draft.repo.addAttachment(bill.id, (
        image: Uint8List.fromList([4, 5, 6]),
        thumbnail: Uint8List.fromList([7]),
      ));
      final off = dav.profile();
      final b = SyncLedger(second, off.scope);
      final remote = DriftLedgerRepository(second);
      await CloudSync(
        connection(off),
        SyncLedger(first, off.scope),
        firstDir,
      ).run();
      await CloudSync(connection(off), b, secondDir).run();
      expect(await remote.attachments(bill.id), isEmpty);
      expect(dav.files.keys.any((name) => name.endsWith('.asa')), isFalse);
      final on = dav.profile(attachments: true);
      final upload = CloudSync(
        connection(on),
        SyncLedger(first, on.scope),
        firstDir,
      );
      final pull = CloudSync(connection(on), b, secondDir);
      await upload.run();
      await pull.run();
      final asset = (await remote.attachments(bill.id)).single;
      expect(await remote.attachmentImage(bill.id, asset.id), [4, 5, 6]);
      await remote.removeAttachment(bill.id, asset.id);
      await pull.run();
      await upload.run();
      expect(await draft.repo.attachments(bill.id), isEmpty);
    },
  );

  test(
    'receive turns persist across rounds for busy devices and attachments',
    () async {
      final scope = dav.profile().scope;
      final received = <String>[];
      for (final schedule in ['pull', 'media-pull']) {
        received.clear();
        for (var round = 0; round < 3; round++) {
          final ledger = SyncLedger(first, scope);
          expect(
            await ledger.receiveFromPeers(schedule, {'c', 'b', 'a'}, 2, (
              peer,
            ) async {
              received.add(peer);
              return true;
            }),
            2,
          );
        }
        expect(received, ['a', 'b', 'c', 'a', 'b', 'c']);
      }
    },
  );

  test('an older restore replays published bills and images without skipping new work', () async {
    final source = await LedgerFixture.create(first);
    final bill = await source.post(source.expense(1000));
    final backups = LedgerBackups(firstDir, first);
    final profile = dav.profile(attachments: true);
    final sender = CloudSync(
      connection(profile),
      SyncLedger(first, profile.scope),
      firstDir,
    );
    final target = CloudSync(
      connection(profile),
      SyncLedger(second, profile.scope),
      secondDir,
    );
    final receiver = DriftLedgerRepository(second);

    Future<void> attach(int value) => source.repo.addAttachment(bill.id, (
      image: Uint8List.fromList([value]),
      thumbnail: Uint8List.fromList([value]),
    ));

    await attach(1);
    final older = await backups.create();
    await attach(2);
    await sender.run();
    await target.run();
    final before = await receiver.attachments(bill.id);
    expect(
      before.map((image) => image.thumbnail.single),
      unorderedEquals([1, 2]),
    );
    final sentId = before
        .singleWhere((image) => image.thumbnail.single == 2)
        .id;
    await source.repo.removeAttachment(bill.id, sentId);
    await attach(3);
    final published = await source.post(source.expense(200));
    await sender.run();
    await target.run();

    await backups.restore(older);
    await attach(4);
    final queued = await source.post(source.expense(300));
    for (var i = 0; i < 5; i++) {
      await sender.run();
      await target.run();
    }
    for (final repo in [source.repo, receiver]) {
      expect(await repo.find(published.id), isNotNull);
      expect(await repo.find(queued.id), isNotNull);
      expect(
        (await repo.attachments(bill.id))
            .map((image) => image.thumbnail.single),
        unorderedEquals([1, 3, 4]),
      );
      expect(await repo.checkIntegrity(), isEmpty);
    }
  });

  test('encrypted stream requires the shared password and uses a separate plain namespace', () async {
    final draft = await LedgerFixture.create(first);
    final bill = await draft.post(draft.expense(25));
    final sealed = dav.profile(key: 'Synthetic shared passphrase');
    await CloudSync(
      connection(sealed),
      SyncLedger(first, sealed.scope),
      firstDir,
    ).run();
    final wrong = dav.profile(key: 'Incorrect synthetic key');
    await expectLater(
      CloudSync(
        connection(wrong),
        SyncLedger(second, wrong.scope),
        secondDir,
      ).run(),
      throwsA(
        isA<DavFailure>().having((e) => e.problem, 'type', DavProblem.damaged),
      ),
    );
    final remote = DriftLedgerRepository(second);
    expect(await remote.find(bill.id), isNull);
    final plain = dav.profile();
    await CloudSync(
      connection(plain),
      SyncLedger(second, plain.scope),
      secondDir,
    ).run();
    expect(await remote.find(bill.id), isNull);
    await CloudSync(
      connection(sealed),
      SyncLedger(second, sealed.scope),
      secondDir,
    ).run();
    expect(await remote.find(bill.id), isNotNull);
  });

  test(
    'a restored book can seed a new sync space without its original device',
    () async {
      final source = await LedgerFixture.create(first);
      final bill = await source.post(source.expense(421));
      final archive = await LedgerBackups(firstDir, first).create();
      final receiving = LedgerBackups(secondDir, second);
      await receiving.restore(archive);
      final local = DriftLedgerRepository(second);
      expect(
        await local.outbox.localDeviceId(),
        isNot(await source.repo.outbox.localDeviceId()),
      );

      final profile = dav.profile();
      final restored = SyncLedger(second, profile.scope);
      expect(
        (await CloudSync(
          connection(profile),
          restored,
          secondDir,
        ).run()).uploaded,
        1,
      );

      final peerDir = await dav.directory.createTemp('third-');
      final peerDb = LedgerDatabase.open(
        File.fromUri(peerDir.uri.resolve('ledger.sqlite')),
      );
      addTearDown(peerDb.close);
      final peer = SyncLedger(peerDb, profile.scope);
      await CloudSync(connection(profile), peer, peerDir).run();
      expect(
        (await DriftLedgerRepository(peerDb).find(bill.id))?.version,
        bill.version,
      );
    },
  );

  test(
    'waiting edits stay out of balances until their parent is durably received',
    () async {
      final source = await LedgerFixture.create(first);
      final initial = await source.post(source.expense(235));
      final edit = await source.repo.replace(
        id: initial.id,
        expectedVersion: initial.version,
        draft: source.expense(392),
        occurredAt: LedgerFixture.at,
        memo: 'After the parent',
      );
      final profile = dav.profile();
      final sender = SyncLedger(first, profile.scope);
      final target = SyncLedger(second, profile.scope);
      final origin = await sender.device();
      final operations = await sender.outgoing();
      await target.acceptPacket(origin, 0, [operations.last]);
      expect(await target.waiting(), 1);
      final remote = DriftLedgerRepository(second);
      expect(await remote.find(initial.id), isNull);
      await target.acceptPacket(origin, 1, [operations.first]);
      expect(await target.waiting(), 0);
      expect((await remote.find(initial.id))?.version, edit.version);
      expect(await remote.checkIntegrity(), isEmpty);
      await target.acceptPacket(origin, 1, [operations.first]);
      expect((await target.position(origin)).ordinal, 2);
    },
  );
}
