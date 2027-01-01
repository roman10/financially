import 'dart:async';
import 'dart:typed_data';

/// A line had more than it may have. Asking for the next one skips the rest of it.
class LineTooLong implements Exception {
  const LineTooLong();
}

/// Reads a stream line by line, and never keeps more of it than a line may have.
class Lines {
  Lines(Stream<List<int>> stream) : _chunks = StreamIterator(stream);
  final StreamIterator<List<int>> _chunks;
  Uint8List _chunk = Uint8List(0);
  int _at = 0;
  bool _isSkipping = false;

  static const _end = 0x0a;

  /// The next line without its end, or null if there is none. Throws [LineTooLong] if it has more than
  /// [limit] bytes.
  Future<Uint8List?> next({required int limit}) async {
    final line = BytesBuilder(copy: false);
    while (true) {
      if (_at == _chunk.length) {
        if (!await _chunks.moveNext()) {
          return line.isEmpty || _isSkipping ? null : line.takeBytes();
        }
        _chunk = switch (_chunks.current) {
          final Uint8List chunk => chunk,
          final chunk => Uint8List.fromList(chunk),
        };
        _at = 0;
        continue;
      }
      final end = _chunk.indexOf(_end, _at), isWhole = end >= 0;
      final to = isWhole ? end : _chunk.length, from = _at;
      _at = isWhole ? end + 1 : to;
      if (_isSkipping) {
        _isSkipping = !isWhole;
        continue;
      }
      if (line.length + to - from > limit) {
        _isSkipping = !isWhole;
        throw const LineTooLong();
      }
      line.add(Uint8List.sublistView(_chunk, from, to));
      if (isWhole) return line.takeBytes();
    }
  }
}
