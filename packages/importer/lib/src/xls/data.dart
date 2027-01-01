import 'dart:typed_data';

import '../rows.dart';

const damaged = CantOpen(
  'This Excel file is damaged or only a part of it is here, so download it again.',
);

/// Numbers in a file, with the lowest byte first. A place outside the file means that it's damaged.
class Data {
  Data(this.bytes) : _view = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData _view;

  int get length => bytes.length;

  int u8(int at) => bytes[_have(at, 1)];
  int u16(int at) => _view.getUint16(_have(at, 2), Endian.little);
  int u32(int at) => _view.getUint32(_have(at, 4), Endian.little);
  double f64(int at) => _view.getFloat64(_have(at, 8), Endian.little);

  /// Not a copy.
  Uint8List slice(int at, int count) => Uint8List.sublistView(bytes, _have(at, count), at + count);

  int _have(int at, int count) => at < 0 || count < 0 || at + count > length ? throw damaged : at;
}
