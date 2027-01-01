import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../errors.dart';

/// Just enough ZIP for ePub: stored and deflated entries, no ZIP64, no encryption.

const int _maxEntry = 32 << 20;

final List<int> _crcTable = List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

class ZipReader {
  ZipReader(this._bytes) {
    final d = ByteData.sublistView(_bytes);
    var end = _bytes.length - 22;
    while (end >= 0 && d.getUint32(end, Endian.little) != 0x06054b50) {
      end--;
    }
    if (end < 0) throw const ProjectException('not an ePub file (no ZIP directory)');
    final count = d.getUint16(end + 10, Endian.little);
    var p = d.getUint32(end + 16, Endian.little);
    for (var i = 0; i < count; i++) {
      if (p + 46 > _bytes.length || d.getUint32(p, Endian.little) != 0x02014b50) {
        throw const ProjectException('the ePub file is damaged');
      }
      final nameLen = d.getUint16(p + 28, Endian.little);
      final name = utf8.decode(_bytes.sublist(p + 46, p + 46 + nameLen), allowMalformed: true);
      _entries[name] = (
        method: d.getUint16(p + 10, Endian.little),
        packed: d.getUint32(p + 20, Endian.little),
        size: d.getUint32(p + 24, Endian.little),
        offset: d.getUint32(p + 42, Endian.little),
      );
      p += 46 + nameLen + d.getUint16(p + 30, Endian.little) + d.getUint16(p + 32, Endian.little);
    }
  }

  final Uint8List _bytes;
  final _entries = <String, ({int method, int packed, int size, int offset})>{};

  bool has(String name) => _entries.containsKey(name);

  Uint8List read(String name) {
    final e = _entries[name];
    if (e == null) throw ProjectException('$name is missing from the book');
    if (e.size > _maxEntry) throw ProjectException('$name is too large');
    final d = ByteData.sublistView(_bytes);
    final start = e.offset +
        30 +
        d.getUint16(e.offset + 26, Endian.little) +
        d.getUint16(e.offset + 28, Endian.little);
    final data = Uint8List.sublistView(_bytes, start, start + e.packed);
    if (e.method == 0) return data;
    if (e.method != 8) throw ProjectException('$name uses an unsupported compression');
    // Stop as soon as the limit is passed, whatever size the header claims.
    final out = BytesBuilder(copy: false);
    final sink = ZLibDecoder(raw: true).startChunkedConversion(ByteConversionSink.withCallback(out.add));
    for (var i = 0; i < data.length; i += 4096) {
      sink.add(Uint8List.sublistView(data, i, i + 4096 > data.length ? data.length : i + 4096));
    }
    sink.close();
    final bytes = out.takeBytes();
    if (bytes.length > _maxEntry) throw ProjectException('$name is too large');
    return bytes;
  }
}

/// Builds a ZIP. Entries keep the order they are given in.
Uint8List writeZip(List<(String, List<int>, bool compress)> entries) {
  final body = BytesBuilder(), dir = BytesBuilder();
  Uint8List le(List<(int, int)> fields) {
    final b = BytesBuilder();
    for (final (value, size) in fields) {
      for (var i = 0; i < size; i++) {
        b.addByte((value >> (8 * i)) & 0xFF);
      }
    }
    return b.takeBytes();
  }

  for (final (name, data, compress) in entries) {
    final n = utf8.encode(name);
    final packed = compress ? ZLibEncoder(raw: true).convert(data) : data;
    // version, flags (UTF-8 names), method, time, date (1980-01-01), crc, sizes, name and extra length
    final common = le([
      (20, 2), (0x800, 2), (compress ? 8 : 0, 2), (0, 2), (0x21, 2),
      (crc32(data), 4), (packed.length, 4), (data.length, 4), (n.length, 2), (0, 2),
    ]);
    final offset = body.length;
    body..add(le([(0x04034b50, 4)]))..add(common)..add(n)..add(packed);
    dir
      ..add(le([(0x02014b50, 4), (20, 2)]))
      ..add(common)
      ..add(le([(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)]))
      ..add(n);
  }
  final start = body.length, size = dir.length;
  body
    ..add(dir.takeBytes())
    ..add(le([
      (0x06054b50, 4), (0, 2), (0, 2), (entries.length, 2), (entries.length, 2),
      (size, 4), (start, 4), (0, 2),
    ]));
  return body.takeBytes();
}
