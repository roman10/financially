import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../rows.dart';
import '../xls/data.dart';

const tooMuch = CantOpen(
  'This Excel file has far more in it than a bank’s file would. Save the part you need as CSV, and '
  'import that.',
);

/// The files inside a ZIP file. Throws [CantOpen] if it was cut off, because their list comes last.
class ZipFile {
  ZipFile(Uint8List bytes) : _data = Data(bytes) {
    final end = _end();
    final count = _data.u16(end + 10);
    var at = _data.u32(end + 16);
    // These say that the real numbers are elsewhere, which only huge files need.
    if (count == 0xffff || at == 0xffffffff) throw tooMuch;
    for (var i = 0; i < count; i++) {
      if (_data.u32(at) != 0x02014b50) throw damaged;
      final length = _data.u16(at + 28);
      final name = utf8.decode(_data.slice(at + 46, length), allowMalformed: true);
      // Two programs could each take another one of them.
      if (_starts.containsKey(name)) throw damaged;
      _starts[name] = at;
      at += 46 + length + _data.u16(at + 30) + _data.u16(at + 32);
    }
  }

  final Data _data;

  /// Where the list has each file, by name.
  final _starts = <String, int>{};

  /// How many bytes everything that is read may have. A small file can unpack to one that fills the
  /// memory.
  static const _most = 64 << 20;
  int _read = 0;

  Iterable<String> get names => _starts.keys;

  /// Null if there is no file called [name].
  Uint8List? file(String name) {
    final at = _starts[name];
    if (at == null) return null;
    final flags = _data.u16(at + 8), method = _data.u16(at + 10);
    if (flags & 1 != 0) throw damaged;
    final start = _data.u32(at + 42);
    if (_data.u32(start) != 0x04034b50) throw damaged;
    final packed = _data.slice(
      start + 30 + _data.u16(start + 26) + _data.u16(start + 28),
      _data.u32(at + 20),
    );
    final Uint8List bytes = switch (method) {
      0 => _counted(packed),
      8 => _unpacked(packed),
      _ => throw damaged,
    };
    if (bytes.length != _data.u32(at + 24) || _checksum(bytes) != _data.u32(at + 16)) throw damaged;
    return bytes;
  }

  int _end() {
    // Only a comment can come after it, and that has 65,535 bytes at most.
    final last = _data.length - 22;
    for (var at = last; at >= 0 && at >= last - 0xffff; at--) {
      if (_data.u32(at) == 0x06054b50 && at + 22 + _data.u16(at + 20) == _data.length) return at;
    }
    throw damaged;
  }

  Uint8List _counted(Uint8List bytes) {
    _read += bytes.length;
    return _read > _most ? throw tooMuch : bytes;
  }

  Uint8List _unpacked(Uint8List packed) {
    final all = BytesBuilder(copy: false);
    final decoder = ZLibDecoder(raw: true).startChunkedConversion(
      _Each((part) {
        all.add(_counted(part is Uint8List ? part : Uint8List.fromList(part)));
      }),
    );
    // One byte can become a thousand, so the count is looked at after every few.
    const step = 4096;
    try {
      for (var at = 0; at < packed.length; at += step) {
        final end = at + step < packed.length ? at + step : packed.length;
        decoder.add(Uint8List.sublistView(packed, at, end));
      }
      decoder.close();
    } on FormatException {
      throw damaged;
    }
    return all.takeBytes();
  }

  static int _checksum(Uint8List bytes) {
    var sum = 0xffffffff;
    for (final byte in bytes) {
      sum = _table[(sum ^ byte) & 0xff] ^ (sum >> 8);
    }
    return sum ^ 0xffffffff;
  }

  static final _table = [
    for (var i = 0; i < 256; i++)
      Iterable<int>.generate(8).fold(i, (n, _) => n & 1 != 0 ? 0xedb88320 ^ (n >> 1) : n >> 1),
  ];
}

/// Hands on each part as it comes.
class _Each extends ByteConversionSink {
  _Each(this._take);
  final void Function(List<int>) _take;

  @override
  void add(List<int> chunk) => _take(chunk);

  @override
  void close() {}
}
