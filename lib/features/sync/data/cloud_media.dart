import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/sync_operation.dart';
import 'package:crypto/crypto.dart';

final class CloudMedia {
  const CloudMedia(this.dav, this.ledger, this.work);
  final DavClient dav;
  final SyncLedger ledger;
  final Directory work;
  static const _receiveLimit = 2;
  static const _uploadLimit = 2;
  static const _max = 7 * 1024 * 1024;
  static final _suffix = RegExp(r'^[a-f0-9]{64}\.asa$');
  static const _write = 'media-write';

  String _folder(String device, int ordinal) =>
      '${dav.profile.remote}/media/$device/${ordinal ~/ 64}';
  String _key(String device) => 'media:$device';
  String _prefix(int ordinal) => '${ordinal.toString().padLeft(10, '0')}-';

  Future<bool> run(String local, Set<String> peers) async {
    final recovered = await _download(local, own: true);
    final peerLimit = _receiveLimit - (recovered ? 1 : 0);
    final pulled = await ledger.receiveFromPeers(
      'media-pull',
      peers,
      peerLimit,
      (peer) => _download(peer, own: false),
    );
    var remaining = recovered ? 0 : _uploadLimit;
    while (remaining > 0) {
      final pos = await ledger.position(_write);
      final rows = await ledger.db.rows(
        '''
        SELECT s.sequence, s.attachment_id, s.transaction_id, s.removed,
          a.image, a.thumbnail, a.created_at
        FROM sync_assets s LEFT JOIN attachments a ON a.id = s.attachment_id
        WHERE s.sequence > ? ORDER BY s.sequence LIMIT 1
      ''',
        [pos.cursor],
      );
      if (rows.isEmpty) break;
      final item = rows.firstOrNull;
      if (item == null) break;
      final attachment = item.read<String>('attachment_id');
      final bill = item.read<String>('transaction_id');
      final sequence = item.read<int>('sequence');
      final image = item.readNullable<Uint8List>('image');
      final removed = item.read<int>('removed') == 1;
      // A later tombstone covers an attachment removed before the initial upload.
      if (!removed && image == null) {
        await ledger.savePosition(_write, pos.ordinal, sequence);
        continue;
      }
      final published = await ledger.position(_key(local));
      final body = <String, Object?>{
        'protocol': 1,
        'space': dav.profile.space,
        'device': local,
        'ordinal': pos.ordinal,
        'sequence': max(sequence, published.cursor + 1),
        'attachment': attachment,
        'transaction': bill,
        'removed': removed,
        if (!removed) ...{
          'at': item.read<int>('created_at'),
          'image': base64Encode(image!),
          'thumbnail': base64Encode(item.read<Uint8List>('thumbnail')),
        },
      };
      final source = File.fromUri(work.uri.resolve('media.json'));
      final archive = File.fromUri(work.uri.resolve('media.asa'));
      final readback = File.fromUri(work.uri.resolve('media-check'));
      final shelf = _folder(local, pos.ordinal);
      await dav.ensure(shelf);
      if ((await dav.list(shelf))
          .any((name) => name.startsWith(_prefix(pos.ordinal)))) {
        throw const DavFailure(DavProblem.busy);
      }
      await source.writeAsString(jsonEncode(body), flush: true);
      await packBackup(source, archive, password: dav.profile.recovery);
      final checksum = await sha256.bind(archive.openRead()).first;
      await dav.publishVerified(
        '$shelf/${_prefix(pos.ordinal)}$checksum.asa',
        archive,
        readback,
      );
      await _receive(local, pos.ordinal, body, own: true);
      remaining--;
    }
    await _drain();
    return pulled == peerLimit || remaining == 0;
  }

  Future<bool> _download(String peer, {required bool own}) async {
    final ordinal = (await ledger.position(_key(peer))).ordinal;
    final shelf = _folder(peer, ordinal);
    final prefix = _prefix(ordinal);
    final candidates = (await dav.list(
      shelf,
      missingOk: true,
    )).where((name) => name.startsWith(prefix)).toList();
    if (candidates.isEmpty) return false;
    Map<String, Object?>? accepted;
    String? previous;
    for (final name in candidates) {
      final suffix = name.substring(prefix.length);
      final payload = File.fromUri(work.uri.resolve('media-in'));
      final decoded = File.fromUri(work.uri.resolve('media-clear'));
      if (!_suffix.hasMatch(suffix) ||
          !await dav.download('$shelf/$name', payload, maxBytes: _max) ||
          '${await sha256.bind(payload.openRead()).first}.asa' != suffix ||
          await encryptedBackup(payload) != dav.profile.encrypted) {
        throw const DavFailure(DavProblem.damaged);
      }
      await unpackBackup(payload, decoded, password: dav.profile.recovery);
      final text = await decoded.readAsString();
      if (previous != null && previous != text) {
        throw const DavFailure(DavProblem.damaged);
      }
      previous = text;
      accepted ??= jsonDecode(text) as Map<String, Object?>;
    }
    await _receive(peer, ordinal, accepted!, own: own);
    return true;
  }

  Future<void> _receive(
    String peer,
    int ordinal,
    Map<String, Object?> data, {
    required bool own,
  }) => ledger.db.transaction(() async {
    final id = syncUuid(data['attachment']);
    final bill = syncUuid(data['transaction']);
    final removed = data['removed'] as bool;
    final sequence = data['sequence'] as int;
    final pos = await ledger.position(_key(peer));
    if (pos.ordinal > ordinal) return;
    if (pos.ordinal != ordinal ||
        data['protocol'] != 1 ||
        data['space'] != dav.profile.space ||
        data['device'] != peer ||
        data['ordinal'] != ordinal ||
        sequence <= pos.cursor) {
      throw const DavFailure(DavProblem.damaged);
    }
    final db = ledger.db;
    final stored = await db.one(
      '''
          SELECT transaction_id FROM attachments WHERE id = ?
          UNION SELECT transaction_id FROM sync_asset_tombstones WHERE attachment_id = ?
          UNION SELECT transaction_id FROM sync_asset_waiting WHERE scope = ? AND attachment_id = ?
        ''',
      [id, id, dav.profile.scope, id],
    );
    if (stored != null && stored.read<String>('transaction_id') != bill) {
      throw const DavFailure(DavProblem.damaged);
    }
    if (removed) {
      await db.customStatement(
        'INSERT OR IGNORE INTO sync_asset_tombstones VALUES (?, ?)',
        [id, bill],
      );
      await db.customStatement(
        'DELETE FROM attachments WHERE id = ? AND transaction_id = ?',
        [id, bill],
      );
      await db.customStatement(
        'DELETE FROM sync_asset_waiting WHERE attachment_id = ?',
        [id],
      );
    } else if (await db.one(
          'SELECT attachment_id FROM sync_asset_tombstones WHERE attachment_id = ?',
          [id],
        ) ==
        null) {
      final picture = base64Decode(data['image'] as String);
      final thumbnail = base64Decode(data['thumbnail'] as String);
      if (picture.isEmpty ||
          picture.length > 4194304 ||
          thumbnail.isEmpty ||
          thumbnail.length > 524288) {
        throw const DavFailure(DavProblem.damaged);
      }
      final at = data['at'] as int;
      final existing = await db.one(
        'SELECT image, thumbnail, created_at FROM attachments WHERE id = ?',
        [id],
      );
      if (existing != null) {
        if (existing.read<int>('created_at') != at ||
            sha256.convert(existing.read<Uint8List>('image')) !=
                sha256.convert(picture) ||
            sha256.convert(existing.read<Uint8List>('thumbnail')) !=
                sha256.convert(thumbnail)) {
          throw const DavFailure(DavProblem.damaged);
        }
      } else {
        await db.customStatement(
          '''
              INSERT INTO sync_asset_waiting (scope, attachment_id, transaction_id, image, thumbnail, created_at)
              VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(scope, attachment_id) DO NOTHING
            ''',
          [dav.profile.scope, id, bill, picture, thumbnail, at],
        );
      }
    }
    await ledger.savePosition(_key(peer), ordinal + 1, sequence);
    if (own) {
      final current = await ledger.position(_write);
      if (current.ordinal != ordinal) {
        throw const DavFailure(DavProblem.damaged);
      }
      // A restored backup may predate a valid publication. A replay advances
      // the local queue only when it acknowledges the next unpublished event.
      final next = await db.one(
        '''
        SELECT sequence, attachment_id, transaction_id, removed FROM sync_assets
        WHERE sequence > ? ORDER BY sequence LIMIT 1
        ''',
        [current.cursor],
      );
      final matches =
          next != null &&
          next.read<String>('attachment_id') == id &&
          next.read<String>('transaction_id') == bill &&
          next.read<int>('removed') == (removed ? 1 : 0);
      await ledger.savePosition(
        _write,
        ordinal + 1,
        matches ? next.read<int>('sequence') : current.cursor,
      );
    }
    await _drain();
  });

  Future<void> _drain() => ledger.db.transaction(() async {
    final db = ledger.db;
    await db.customStatement(
      '''
      INSERT INTO attachments (id, transaction_id, image, thumbnail, created_at)
      SELECT w.attachment_id, w.transaction_id, w.image, w.thumbnail, w.created_at
      FROM sync_asset_waiting w JOIN transactions t ON t.id = w.transaction_id
      WHERE w.scope = ?
      ON CONFLICT(id) DO NOTHING
    ''',
      [dav.profile.scope],
    );
    await db.customStatement(
      '''
      DELETE FROM sync_asset_waiting WHERE scope = ? AND attachment_id IN (SELECT id FROM attachments)
    ''',
      [dav.profile.scope],
    );
  });
}
