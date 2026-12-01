import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/sync/data/cloud_media.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/sync_operation.dart';
import 'package:crypto/crypto.dart';

typedef SyncProgress = ({int downloaded, int uploaded, int waiting, bool more});

final class CloudSync {
  const CloudSync(this.dav, this.ledger, this.directory);

  final DavClient dav;
  final SyncLedger ledger;
  final Directory directory;
  static const _limit = 8;
  static const _maxPacket = 4 * 1024 * 1024;
  static const _shelfLength = 64;
  static final _packet = RegExp(r'^(\d{10})-([a-f0-9]{64})\.asb$');
  String get _root => '${dav.profile.remote}/ledger';

  String _shelf(String device, int ordinal) =>
      '$_root/$device/${ordinal ~/ _shelfLength}';
  String _prefix(int ordinal) => ordinal.toString().padLeft(10, '0');

  Future<SyncProgress> run() async {
    final local = await ledger.device();
    return ledger.withLease(() => _sync(local));
  }

  Future<SyncProgress> _sync(String local) async {
    final work = await directory.createTemp('dav-sync-');
    try {
      final inbox = File.fromUri(work.uri.resolve('incoming'));
      final clear = File.fromUri(work.uri.resolve('decoded'));
      await dav.ensure('$_root/$local');
      final peers = (await dav.list(_root)).where(isSyncUuid).toSet()
        ..remove(local);
      var available = _limit;
      var received = 0;
      var sent = 0;
      // Read existing local publications first. This also resumes a round after
      // a lost acknowledgement or an explicit restore to an older backup.
      for (final peer in [local, ...peers]) {
        final pos = await ledger.position(peer);
        var ordinal = pos.ordinal;
        while (available > 0) {
          final shelf = _shelf(peer, ordinal);
          final files = await dav.list(shelf, missingOk: true);
          final names = files
              .where((name) => name.startsWith('${_prefix(ordinal)}-'))
              .toList();
          if (names.isEmpty) break;
          final operations = await _read(
            shelf,
            names,
            peer,
            ordinal,
            inbox,
            clear,
          );
          await ledger.acceptPacket(
            peer,
            ordinal,
            operations,
            own: local == peer,
          );
          received += operations.length;
          ordinal++;
          available--;
        }
        if (available == 0) break;
      }

      final raw = File.fromUri(work.uri.resolve('packet.json'));
      final sealed = File.fromUri(work.uri.resolve('packet.asb'));
      final check = File.fromUri(work.uri.resolve('verify.asb'));
      var uploads = min(available, 4);
      while (uploads > 0) {
        final position = await ledger.position('write');
        // A receive pass can stop before the end of this device's existing stream.
        if ((await ledger.position(local)).ordinal != position.ordinal) {
          throw const DavFailure(DavProblem.damaged);
        }
        final operations = await ledger.outgoing(position.cursor, local);
        if (operations.isEmpty) break;
        final shelf = _shelf(local, position.ordinal);
        final prefix = _prefix(position.ordinal);
        await dav.ensure(shelf);
        final old = (await dav.list(shelf))
            .where((name) => name.startsWith('$prefix-'))
            .toList();
        if (old.isNotEmpty) throw const DavFailure(DavProblem.busy);
        final body = <String, Object>{
          'protocol': 1,
          'space': dav.profile.space,
          'device': local,
          'ordinal': position.ordinal,
          'operations': [for (final op in operations) op.wire],
        };
        await raw.writeAsString(jsonEncode(body), flush: true);
        await packBackup(raw, sealed, password: dav.profile.recovery);
        final digest = await sha256.bind(sealed.openRead()).first;
        await dav.publishVerified('$shelf/$prefix-$digest.asb', sealed, check);
        await ledger.acceptPacket(
          local,
          position.ordinal,
          operations,
          own: true,
        );
        sent += operations.length;
        uploads--;
      }
      final mediaMore = dav.profile.attachments
          ? await CloudMedia(dav, ledger, work).run(local, peers)
          : false;
      return (
        downloaded: received,
        uploaded: sent,
        waiting: await ledger.waiting(),
        more: available == 0 || uploads == 0 || mediaMore,
      );
    } finally {
      await work.delete(recursive: true);
    }
  }

  Future<List<SyncOperation>> _read(
    String shelf,
    List<String> files,
    String peer,
    int ordinal,
    File sealed,
    File clear,
  ) async {
    String? expected;
    List<SyncOperation>? parsed;
    for (final name in files) {
      final match = _packet.firstMatch(name);
      if (match == null ||
          !await dav.download('$shelf/$name', sealed, maxBytes: _maxPacket) ||
          (await sha256.bind(sealed.openRead()).first).toString() != match[2] ||
          await encryptedBackup(sealed) != dav.profile.encrypted) {
        throw const DavFailure(DavProblem.damaged);
      }
      try {
        await unpackBackup(sealed, clear, password: dav.profile.recovery);
      } catch (_) {
        throw const DavFailure(DavProblem.damaged);
      }
      final text = await clear.readAsString();
      if (expected != null && expected != text) {
        throw const DavFailure(DavProblem.damaged);
      }
      expected = text;
      if (parsed != null) continue;
      final body = jsonDecode(text) as Map<String, Object?>;
      if (body['protocol'] != 1 ||
          body['space'] != dav.profile.space ||
          body['device'] != peer ||
          body['ordinal'] != ordinal) {
        throw const DavFailure(DavProblem.damaged);
      }
      final operations = syncRows(body['operations']);
      if (operations.isEmpty || operations.length > 50) {
        throw const DavFailure(DavProblem.damaged);
      }
      parsed = operations.map(SyncOperation.fromJson).toList();
    }
    return parsed!;
  }
}
