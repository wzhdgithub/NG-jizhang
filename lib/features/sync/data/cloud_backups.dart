import 'dart:io';

import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:uuid/uuid.dart';

typedef CloudArchive = ({String name, DateTime createdAt, bool encrypted});

final class CloudBackups {
  const CloudBackups(this.dav, this.local);

  final DavClient dav;
  final LedgerBackups local;
  static const _uuid = Uuid();
  static final _name = RegExp(
    r'^(\d{13})-([ep])-([a-f0-9-]{36})-([a-f0-9]{64})\.afb$',
  );
  String get _root => 'accounting-v1/${dav.profile.space}/backups';

  Future<List<CloudArchive>> history() async {
    final files = await dav.list(_root, missingOk: true);
    return [
      for (final name in files.reversed)
        if (_name.firstMatch(name) case final info?)
          (
            name: name,
            createdAt: DateTime.fromMillisecondsSinceEpoch(int.parse(info[1]!)),
            encrypted: info[2] == 'e',
          ),
    ];
  }

  Future<void> upload() async {
    final folder = await local.directory.createTemp('dav-backup-');
    try {
      final archive = File.fromUri(folder.uri.resolve('archive.afb'));
      await local.createPortable(archive, password: dav.profile.recovery);
      final length = await archive.length();
      if (length > maxBackupSize + 1048576) {
        throw const DavFailure(DavProblem.limit);
      }
      final hash = await sha256.bind(archive.openRead()).first;
      final mode = dav.profile.encrypted ? 'e' : 'p';
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final name = '$stamp-$mode-${_uuid.v4()}-$hash.afb';
      await dav.ensure(_root);
      await dav.publishVerified(
        '$_root/$name',
        archive,
        File.fromUri(folder.uri.resolve('verify.afb')),
      );
    } finally {
      await folder.delete(recursive: true);
    }
  }

  Future<void> restore(CloudArchive archive, {String? password}) async {
    final name = _name.firstMatch(archive.name);
    if (name == null || (name[2] == 'e') != archive.encrypted) {
      throw const DavFailure(DavProblem.damaged);
    }
    final folder = await local.directory.createTemp('dav-restore-');
    try {
      final payload = File.fromUri(folder.uri.resolve('archive.afb'));
      if (!await dav.download(
            '$_root/${archive.name}',
            payload,
            maxBytes: maxBackupSize + 1048576,
          ) ||
          (await sha256.bind(payload.openRead()).first).toString() != name[4] ||
          await encryptedBackup(payload) != archive.encrypted) {
        throw const DavFailure(DavProblem.damaged);
      }
      try {
        await local.restore(payload, password: password);
      } on SecretBoxAuthenticationError {
        throw const DavFailure(DavProblem.damaged);
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }
}
