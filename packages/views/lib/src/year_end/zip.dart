import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart' show Day;

/// Several files in one, as a ZIP file.
///
/// It is for a few files that are in memory anyway, so it has nothing for those above 4 GB.
Uint8List zipOf(Map<String, List<int>> files, {required Day on}) {
  final out = BytesBuilder(copy: false), directory = BytesBuilder(copy: false);
  final day = on.start, date = (day.year - 1980) << 9 | day.month << 5 | day.day;
  for (final MapEntry(key: name, value: bytes) in files.entries) {
    final path = utf8.encode(name), packed = _raw.encode(bytes), at = out.length;
    // What both headers have: the version that can read it, that the name is in UTF-8, how it is packed, when
    // it is from, its checksum and its sizes.
    final about = _numbers([
      (20, 2),
      (0x800, 2),
      (8, 2),
      (0, 2),
      (date, 2),
      (_checksum(bytes), 4),
      (packed.length, 4),
      (bytes.length, 4),
      (path.length, 2),
      (0, 2),
    ]);
    out
      ..add(_numbers([(0x04034b50, 4)]))
      ..add(about)
      ..add(path)
      ..add(packed);
    directory
      ..add(_numbers([(0x02014b50, 4), (20, 2)]))
      ..add(about)
      // No comment, on the first disk, nothing special about it, and where it is.
      ..add(_numbers([(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)]))
      ..add(path);
  }
  final start = out.length, length = directory.length;
  out
    ..add(directory.takeBytes())
    ..add(
      _numbers([
        (0x06054b50, 4),
        (0, 4),
        (files.length, 2),
        (files.length, 2),
        (length, 4),
        (start, 4),
        (0, 2),
      ]),
    );
  return out.takeBytes();
}

final _raw = ZLibCodec(raw: true);

/// Each with its number of bytes, the lowest first.
Uint8List _numbers(List<(int value, int size)> all) => Uint8List.fromList([
  for (final (value, size) in all)
    for (var i = 0; i < size; i++) value >> (8 * i) & 0xff,
]);

final _table = [
  for (var i = 0; i < 256; i++)
    Iterable<void>.generate(8).fold(i, (c, _) => c.isOdd ? 0xedb88320 ^ (c >> 1) : c >> 1),
];

int _checksum(List<int> bytes) {
  var sum = 0xffffffff;
  for (final byte in bytes) {
    sum = _table[(sum ^ byte) & 0xff] ^ (sum >> 8);
  }
  return sum ^ 0xffffffff;
}
