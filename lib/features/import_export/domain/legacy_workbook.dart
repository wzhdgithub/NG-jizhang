import 'dart:typed_data';

const _end = 0xfffffffe;
const _free = 0xffffffff;
const _ole = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1];

bool isCompoundWorkbook(Uint8List bytes) =>
    bytes.length >= _ole.length &&
    _ole.indexed.every((item) => bytes[item.$1] == item.$2);

typedef LegacyWorkbook = ({int epoch, List<List<List<String>>> sheets});

Never _invalid() => throw const FormatException('Invalid legacy workbook');

LegacyWorkbook readLegacyWorkbook(Uint8List bytes) {
  try {
    final workbook = _CompoundFile(bytes).workbook();
    return _BiffWorkbook(workbook).read();
  } on RangeError {
    _invalid();
  }
}

class _CompoundFile {
  _CompoundFile(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;
  final fat = <int>[];
  late final int sectorSize;
  late final int sectorCount;

  Uint8List sector(int id) {
    if (id >= sectorCount) _invalid();
    return Uint8List.sublistView(
      bytes,
      (id + 1) * sectorSize,
      (id + 2) * sectorSize,
    );
  }

  Uint8List chain(
    int start,
    List<int> table,
    Uint8List Function(int) read, {
    int? size,
  }) {
    final visited = <int>{};
    final out = BytesBuilder(copy: false);
    var id = start;
    while (id != _end && (size == null || out.length < size)) {
      if (id >= table.length || !visited.add(id)) _invalid();
      out.add(read(id));
      if (out.length > bytes.length) _invalid();
      id = table[id];
    }
    final result = out.takeBytes();
    if (size == null) return result;
    if (result.length < size || id != _end) _invalid();
    return Uint8List.sublistView(result, 0, size);
  }

  Uint8List workbook() {
    if (!isCompoundWorkbook(bytes) || bytes.length < 512) _invalid();
    final shift = data.getUint16(30, Endian.little);
    if ((shift != 9 && shift != 12) ||
        data.getUint16(28, Endian.little) != 0xfffe ||
        data.getUint16(32, Endian.little) != 6) {
      _invalid();
    }
    sectorSize = 1 << shift;
    sectorCount = bytes.length ~/ sectorSize - 1;
    final fatCount = data.getUint32(44, Endian.little);
    final difatCount = data.getUint32(72, Endian.little);
    if (fatCount > sectorCount || difatCount > sectorCount) _invalid();
    final fatSectors = <int>[
      for (var pos = 76; pos < 512; pos += 4)
        if (data.getUint32(pos, Endian.little) != _free)
          data.getUint32(pos, Endian.little),
    ];
    var extra = data.getUint32(68, Endian.little);
    final visited = <int>{};
    for (var i = 0; i < difatCount; i++) {
      if (!visited.add(extra)) _invalid();
      final block = ByteData.sublistView(sector(extra));
      for (var pos = 0; pos < sectorSize - 4; pos += 4) {
        final id = block.getUint32(pos, Endian.little);
        if (id != _free) fatSectors.add(id);
      }
      extra = block.getUint32(sectorSize - 4, Endian.little);
    }
    if (fatSectors.length != fatCount ||
        fatSectors.toSet().length != fatCount) {
      _invalid();
    }
    for (final id in fatSectors) {
      final block = ByteData.sublistView(sector(id));
      for (var pos = 0; pos < sectorSize; pos += 4) {
        fat.add(block.getUint32(pos, Endian.little));
      }
    }
    final directory = ByteData.sublistView(
      chain(data.getUint32(48, Endian.little), fat, sector),
    );
    (int, int)? root;
    (int, int)? workbook;
    for (var pos = 0; pos + 128 <= directory.lengthInBytes; pos += 128) {
      final type = directory.getUint8(pos + 66);
      if (type != 2 && type != 5) continue;
      final length = directory.getUint16(pos + 64, Endian.little);
      if (length < 2 || length > 64 || length.isOdd) _invalid();
      final name = String.fromCharCodes([
        for (var i = 0; i < length - 2; i += 2)
          directory.getUint16(pos + i, Endian.little),
      ]);
      final size = directory.getUint64(pos + 120, Endian.little);
      if (size < 0 || size > bytes.length) _invalid();
      final stream = (directory.getUint32(pos + 116, Endian.little), size);
      if (type == 5) root = stream;
      if (name == 'Workbook' || name == 'Book') workbook = stream;
      if (name == 'EncryptedPackage') {
        throw const FormatException('Encrypted workbook');
      }
    }
    final stream = workbook;
    if (stream == null || stream.$2 == 0) _invalid();
    if (stream.$2 >= data.getUint32(56, Endian.little)) {
      return chain(stream.$1, fat, sector, size: stream.$2);
    }
    if (root == null) _invalid();
    final miniData = chain(root.$1, fat, sector, size: root.$2);
    final miniFatData = ByteData.sublistView(
      chain(
        data.getUint32(60, Endian.little),
        fat,
        sector,
        size: data.getUint32(64, Endian.little) * sectorSize,
      ),
    );
    final miniFat = [
      for (var i = 0; i < miniFatData.lengthInBytes; i += 4)
        miniFatData.getUint32(i, Endian.little),
    ];
    return chain(
      stream.$1,
      miniFat,
      (id) => Uint8List.sublistView(miniData, id * 64, (id + 1) * 64),
      size: stream.$2,
    );
  }
}

class _BiffWorkbook {
  _BiffWorkbook(this.bytes) : data = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData data;
  var epoch = 1900;
  var totalRows = 0;
  var totalCells = 0;
  final offsets = <int>[];
  var strings = <String>[];

  Iterable<(int, ByteData)> records(int start) sync* {
    for (var pos = start; pos + 4 <= bytes.length;) {
      final type = data.getUint16(pos, Endian.little);
      final size = data.getUint16(pos + 2, Endian.little);
      yield (type, ByteData.sublistView(bytes, pos + 4, pos + 4 + size));
      pos += size + 4;
      if (type == 0x0a) return;
    }
    _invalid();
  }

  LegacyWorkbook read() {
    if (data.getUint16(0, Endian.little) != 0x809 ||
        data.getUint16(4, Endian.little) != 0x600) {
      throw const FormatException('Unsupported legacy workbook version');
    }
    final global = records(0).iterator;
    var hasRecord = global.moveNext();
    while (hasRecord) {
      final (type, block) = global.current;
      hasRecord = global.moveNext();
      switch (type) {
        case 0x2f:
          throw const FormatException('Encrypted workbook');
        case 0x22:
          epoch = block.getUint16(0, Endian.little) == 1 ? 1904 : 1900;
        case 0x85:
          if (block.getUint8(5) == 0) {
            offsets.add(block.getUint32(0, Endian.little));
          }
        case 0xfc:
          final chunks = [block];
          while (hasRecord && global.current.$1 == 0x3c) {
            chunks.add(global.current.$2);
            hasRecord = global.moveNext();
          }
          final count = block.getUint32(4, Endian.little);
          if (count > 300000) throw const FormatException('Workbook too large');
          final cursor = _BiffStrings(chunks, 8);
          strings = [for (var i = 0; i < count; i++) cursor.read()];
      }
    }
    if (offsets.isEmpty || offsets.length > 64) _invalid();
    return (
      epoch: epoch,
      sheets: [for (final offset in offsets) sheet(offset)],
    );
  }

  List<List<String>> sheet(int offset) {
    final rows = <List<String>>[];
    for (final (type, block) in records(offset)) {
      if (type != 0xfd &&
          type != 0x203 &&
          type != 0x27e &&
          type != 0xbd &&
          type != 0x204 &&
          type != 0x06 &&
          type != 0x205) {
        continue;
      }
      final row = block.getUint16(0, Endian.little);
      final column = block.getUint16(2, Endian.little);
      void put(int col, String value) {
        if (col >= 160) throw const FormatException('Too many columns');
        while (rows.length <= row) {
          if (++totalRows > 100100) {
            throw const FormatException('Too many rows');
          }
          rows.add([]);
        }
        final cells = rows[row];
        while (cells.length <= col) {
          if (++totalCells > 2000000) {
            throw const FormatException('Workbook too large');
          }
          cells.add('');
        }
        cells[col] = value;
      }

      if (type == 0xbd) {
        final last = block.getUint16(block.lengthInBytes - 2, Endian.little);
        if (last < column ||
            block.lengthInBytes != 6 + 6 * (last - column + 1)) {
          _invalid();
        }
        for (var col = column; col <= last; col++) {
          put(col, _rk(block.getUint32(6 + 6 * (col - column), Endian.little)));
        }
        continue;
      }
      put(column, switch (type) {
        0xfd => strings[block.getUint32(6, Endian.little)],
        0x203 => _decimal(block.getFloat64(6, Endian.little)),
        0x27e => _rk(block.getUint32(6, Endian.little)),
        0x204 => _BiffStrings([block], 6).read(),
        _ => '�',
      });
    }
    return rows;
  }

  static String _rk(int value) {
    final buffer = ByteData(8)..setUint32(4, value & 0xfffffffc, Endian.little);
    final number = value & 2 != 0
        ? (value.toSigned(32) >> 2).toDouble()
        : buffer.getFloat64(0, Endian.little);
    return _decimal(value & 1 != 0 ? number / 100 : number);
  }

  static String _decimal(double number) {
    if (!number.isFinite) _invalid();
    return number.toString();
  }
}

class _BiffStrings {
  _BiffStrings(this.chunks, this.offset);
  final List<ByteData> chunks;
  int offset;
  var chunk = 0;
  ByteData get block => chunks[chunk];

  void next() {
    chunk++;
    offset = 0;
  }

  int byte() {
    if (offset == block.lengthInBytes) next();
    return block.getUint8(offset++);
  }

  int integer(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value |= byte() << (i * 8);
    }
    return value;
  }

  String read() {
    final length = integer(2);
    final flags = byte();
    final rich = flags & 8 == 0 ? 0 : integer(2) * 4;
    final extended = flags & 4 == 0 ? 0 : integer(4);
    var wide = flags & 1 != 0;
    final chars = <int>[];
    for (var i = 0; i < length; i++) {
      if (offset == block.lengthInBytes) {
        next();
        wide = byte() & 1 != 0;
      }
      if (wide && offset + 2 > block.lengthInBytes) _invalid();
      chars.add(integer(wide ? 2 : 1));
    }
    for (var i = 0; i < rich + extended; i++) {
      byte();
    }
    return String.fromCharCodes(chars);
  }
}
