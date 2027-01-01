import 'dart:math';
import 'dart:typed_data';

import 'data.dart';

/// The container of old Office files ([MS-CFB]): streams with names, each cut into sectors that can
/// be anywhere in the file. A table says which sector comes after which.
class CompoundFile {
  CompoundFile(Uint8List bytes) : _file = Data(bytes) {
    final shift = _file.u16(30);
    if (shift != 9 && shift != 12 || _file.u16(32) != 6) throw damaged;
    _size = 1 << shift;
    // The header takes the place of one.
    _count = (bytes.length / _size).ceil() - 1;
    _readTable();
    _readNames();
  }

  static const _signature = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1];
  static bool isOne(Uint8List bytes) =>
      bytes.length >= 8 && _signature.indexed.every((b) => bytes[b.$1] == b.$2);

  final Data _file;

  /// Of a sector, in bytes, and how many there are.
  late final int _size, _count;

  /// The sectors that hold the table.
  final _table = <int>[];

  /// Where the streams that aren't in a folder start, and how long they are.
  final _streams = <String, (int, int)>{};

  /// Streams shorter than [_small] are kept together in one stream, in sectors of 64 bytes with a
  /// table of their own.
  late final int _small = _file.u32(56);
  late final (int, int) _root;
  late final _smallStreams = Data(_read(_root.$1, _root.$2));
  late final _smallTable = Data(_read(_file.u32(60), _file.u32(64) * _size));

  /// What follows the last sector of a stream.
  static const _end = 0xfffffffe;

  int _place(int sector) => sector < _count ? (sector + 1) * _size : throw damaged;

  void _readTable() {
    final perSector = _size ~/ 4, needed = (_count / perSector).ceil();
    for (var i = 0; i < min(needed, 109); i++) {
      _table.add(_file.u32(76 + 4 * i));
    }
    // The list goes on in sectors that each end with the number of the next.
    var next = _file.u32(68);
    while (_table.length < needed) {
      final at = _place(next);
      for (var i = 0; i < perSector - 1 && _table.length < needed; i++) {
        _table.add(_file.u32(at + 4 * i));
      }
      next = _file.u32(at + _size - 4);
    }
  }

  int _after(int sector) {
    final perSector = _size ~/ 4;
    return _file.u32(_place(_table[sector ~/ perSector]) + sector % perSector * 4);
  }

  /// The names are a tree in which each has one to its left, one to its right, and what is in it.
  void _readNames() {
    final names = Data(_read(_file.u32(48), null));
    (int, int) stream(int at) {
      // Older files have anything in the upper half of the length.
      if (_file.u16(26) != 3 && names.u32(at + 124) != 0) throw damaged;
      return (names.u32(at + 116), names.u32(at + 120));
    }

    _root = stream(0);
    final open = [names.u32(76)], seen = <int>{};
    while (open.isNotEmpty) {
      final i = open.removeLast(), at = i * 128;
      if (i == 0xffffffff) continue;
      if (!seen.add(i)) throw damaged;
      final length = names.u16(at + 64);
      if (length > 64) throw damaged;
      final name = String.fromCharCodes([
        for (var c = 0; c + 2 < length; c += 2) names.u16(at + c),
      ]);
      if (names.u8(at + 66) == 2) _streams[name.toLowerCase()] = stream(at);
      open.addAll([names.u32(at + 68), names.u32(at + 72)]);
    }
  }

  /// Null if there is none. Capitals don't matter.
  Uint8List? stream(String name) => switch (_streams[name.toLowerCase()]) {
    (final start, final length) when length < _small => _follow(
      start,
      length,
      count: _smallTable.length ~/ 4,
      after: (i) => _smallTable.u32(i * 4),
      sector: (i) => _part(_smallStreams, i * 64, 64),
      size: 64,
    ),
    (final start, final length) => _read(start, length),
    null => null,
  };

  /// All there is if [length] is null.
  Uint8List _read(int start, int? length) => _follow(
    start,
    length,
    count: _count,
    after: _after,
    sector: (i) => _part(_file, _place(i), _size),
    size: _size,
  );

  /// Up to [size] bytes, because the last sector of a file can be cut short.
  static Uint8List _part(Data data, int at, int size) =>
      data.slice(at, min(size, data.length - at));

  static Uint8List _follow(
    int start,
    int? length, {
    required int count,
    required int Function(int) after,
    required Uint8List Function(int) sector,
    required int size,
  }) {
    final found = BytesBuilder(copy: false), seen = <int>{};
    bool isDone(int next) => length == null ? next == _end : found.length >= length;
    for (var i = start; !isDone(i); i = after(i)) {
      if (i >= count || !seen.add(i)) throw damaged;
      final part = sector(i);
      found.add(part);
      if (part.length < size && (length == null || found.length < length)) throw damaged;
    }
    final bytes = found.takeBytes();
    return Uint8List.sublistView(bytes, 0, length);
  }
}
