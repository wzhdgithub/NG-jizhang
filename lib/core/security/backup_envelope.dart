import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';

const maxBackupSize = 2 * 1024 * 1024 * 1024;
const _chunkSize = 256 * 1024;
const _magic = 'ACCTBK01';
const _headerSize = 41;
const _tagSize = 16;

String recoveryKey() => base64UrlEncode(_randomBytes(32)).replaceAll('=', '');

Future<bool> encryptedBackup(File file) async {
  final input = await file.open();
  try {
    return _decode(await input.read(_headerSize)).encrypted;
  } finally {
    await input.close();
  }
}

Future<void> packBackup(File input, File output, {String? password}) =>
    Isolate.run(() => _pack(input, output, password));

Future<void> unpackBackup(File input, File output, {String? password}) =>
    Isolate.run(() => _unpack(input, output, password));

Future<void> _pack(File input, File output, String? password) async {
  final length = await input.length();
  if (length < 1 ||
      length > maxBackupSize ||
      (password != null && password.length < 12)) {
    throw const FormatException('Invalid backup input');
  }
  final header = Uint8List(_headerSize)
    ..setRange(0, 8, ascii.encode(_magic))
    ..[8] = password == null ? 0 : 1;
  ByteData.sublistView(header).setUint64(9, length);
  if (password != null) header.setRange(17, _headerSize, _randomBytes(24));
  final source = await input.open();
  try {
    final target = await output.open(mode: FileMode.writeOnly);
    try {
      await target.writeFrom(header);
      if (password == null) {
        await _copy(source, target, length);
        await target.writeFrom(
          (await hashes.sha256.bind(input.openRead()).first).bytes,
        );
      } else {
        final key = await _derive(password, header);
        final algorithm = AesGcm.with256bits();
        for (var offset = 0, index = 0; ; index++) {
          final size = min(length - offset, _chunkSize);
          final clear = await _readExact(source, size);
          final box = await algorithm.encrypt(
            clear,
            secretKey: key,
            nonce: _nonce(header, index),
            aad: _aad(header, index),
          );
          await target.writeFrom(box.cipherText);
          await target.writeFrom(box.mac.bytes);
          if (size == 0) break;
          offset += size;
        }
      }
      await target.flush();
    } finally {
      await target.close();
    }
  } finally {
    await source.close();
  }
}

Future<void> _unpack(File input, File output, String? password) async {
  final source = await input.open();
  try {
    final header = await _readExact(source, _headerSize);
    final info = _decode(header);
    final chunks = (info.length + _chunkSize - 1) ~/ _chunkSize;
    final expectedSize =
        _headerSize +
        info.length +
        (info.encrypted ? (chunks + 1) * _tagSize : 32);
    if (await source.length() != expectedSize ||
        (info.encrypted && password == null)) {
      throw const FormatException('Invalid backup size or credential');
    }
    final target = await output.open(mode: FileMode.writeOnly);
    try {
      if (!info.encrypted) {
        await _copy(source, target, info.length);
        await target.flush();
        final expected = await _readExact(source, 32);
        final actual = await hashes.sha256.bind(output.openRead()).first;
        if (actual != hashes.Digest(expected)) {
          throw const FormatException('Backup digest mismatch');
        }
      } else {
        final key = await _derive(password!, header);
        final algorithm = AesGcm.with256bits();
        for (var offset = 0, index = 0; ; index++) {
          final size = min(info.length - offset, _chunkSize);
          final box = SecretBox(
            await _readExact(source, size),
            nonce: _nonce(header, index),
            mac: Mac(await _readExact(source, _tagSize)),
          );
          final clear = await algorithm.decrypt(
            box,
            secretKey: key,
            aad: _aad(header, index),
          );
          await target.writeFrom(clear);
          if (size == 0) break;
          offset += size;
        }
        await target.flush();
      }
    } finally {
      await target.close();
    }
  } catch (_) {
    if (await output.exists()) await output.delete();
    rethrow;
  } finally {
    await source.close();
  }
}

({bool encrypted, int length}) _decode(Uint8List header) {
  if (header.length != _headerSize ||
      ascii.decode(header.sublist(0, 8), allowInvalid: true) != _magic ||
      header[8] > 1) {
    throw const FormatException('Unsupported backup format');
  }
  final length = ByteData.sublistView(header).getUint64(9);
  if (length < 1 || length > maxBackupSize) {
    throw const FormatException('Backup size');
  }
  return (encrypted: header[8] == 1, length: length);
}

Future<SecretKey> _derive(String password, Uint8List header) => Argon2id(
  parallelism: 1,
  memory: 65536,
  iterations: 3,
  hashLength: 32,
).deriveKeyFromPassword(password: password, nonce: header.sublist(17, 33));

Uint8List _nonce(Uint8List header, int chunk) {
  final nonce = Uint8List(12)..setRange(0, 8, header, 33);
  ByteData.sublistView(nonce).setUint32(8, chunk);
  return nonce;
}

Uint8List _aad(Uint8List header, int chunk) {
  final aad = Uint8List(_headerSize + 4)..setRange(0, _headerSize, header);
  ByteData.sublistView(aad).setUint32(_headerSize, chunk);
  return aad;
}

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

Future<Uint8List> _readExact(RandomAccessFile file, int size) async {
  final result = await file.read(size);
  if (result.length != size) throw const FormatException('Truncated backup');
  return result;
}

Future<void> _copy(
  RandomAccessFile source,
  RandomAccessFile target,
  int length,
) async {
  var remaining = length;
  while (remaining > 0) {
    final chunk = await _readExact(source, min(remaining, _chunkSize));
    await target.writeFrom(chunk);
    remaining -= chunk.length;
  }
}
