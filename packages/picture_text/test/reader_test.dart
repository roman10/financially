import 'dart:math';
import 'dart:typed_data';

import 'package:picture_text/picture_text.dart';
import 'package:picture_text/src/lines.dart';
import 'package:test/test.dart';

import '../../pdf_text/test/pdf_writer.dart';

PictureWords _read(PictureReader reader, Scan scan) {
  final Scan(:width, :height, :greys) = scan;
  final pixels = Uint8List(width * height * 4);
  for (final (i, grey) in greys.indexed) {
    pixels.fillRange(i * 4, i * 4 + 4, grey);
  }
  return reader.read(width, height, pixels);
}

/// What is on each line, from top to bottom.
List<String> _lines(PictureWords read) {
  final lines = <List<PictureWord>>[];
  for (final word in [...read.words]..sort((a, b) => a.top.compareTo(b.top))) {
    final middle = (word.top + word.bottom) / 2;
    final line = lines.where((l) => middle > l.first.top && middle < l.first.bottom).firstOrNull;
    line == null ? lines.add([word]) : line.add(word);
  }
  return [
    for (final line in lines)
      (line..sort((a, b) => a.letters.first.left.compareTo(b.letters.first.left)))
          .map((word) => word.text)
          .join(' '),
  ];
}

void main() {
  // The page as it is drawn, and the same turned by one degree.
  group('a reader', () {
    late final PictureReader reader;
    setUpAll(() => reader = PictureReader.open()!);
    tearDownAll(() => reader.close());

    final page = pdf([
      typed('''
Date         Description                Amount
02/12/2030   KITE CAFE                1,234.50
31/12/2030   Interest                     0.40
'''),
    ]);

    test('reads the words of a tilted scan, and where they are once it is level', () {
      final [scan] = scansOf(page, tilt: pi / 180);
      final read = _read(reader, scan);
      expect(_lines(read), [
        'Date Description Amount',
        '02/12/2030 KITE CAFE 1,234.50',
        '31/12/2030 Interest 0.40',
      ]);
      expect(read.tilt, closeTo(pi / 180, 0.003));
      final toPoints = 595 / scan.width;
      PictureWord word(String text) => read.words.singleWhere((word) => word.text == text);
      double middle(String text) =>
          (word(text).letters.first.left + word(text).letters.last.right) / 2 * toPoints;
      // Each letter is 6 points wide, and the page starts at 20.
      expect(middle('Date'), closeTo(20 + 2 * 6, 3));
      expect(middle('1,234.50'), closeTo(20 + 42 * 6, 3));
      expect(word('Date').top * toPoints, closeTo(842 - 810 - 9, 4));
    });

    test('finds nothing in an empty page', () {
      expect(
        _read(reader, Scan(600, 800, Uint8List(600 * 800)..fillRange(0, 480000, 250))).words,
        isEmpty,
      );
    });

    test('can read a picture of any shape', () {
      for (final (width, height) in [(1, 1), (3, 4000), (4000, 3)]) {
        expect(_read(reader, Scan(width, height, Uint8List(width * height))).words, isEmpty);
      }
    });
  });

  test('a line is found with its tilt, and with room around it', () {
    const width = 200, height = 100, tilt = 0.1;
    final likely = Float32List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final along = (x - 100) * cos(tilt) + (y - 50) * sin(tilt);
        final down = (y - 50) * cos(tilt) - (x - 100) * sin(tilt);
        if (along.abs() < 60 && down.abs() < 5) likely[y * width + x] = 0.9;
      }
    }
    final line = linesIn(likely, width, height).single;
    expect(line.x, closeTo(100, 1));
    expect(line.y, closeTo(50, 1));
    expect(line.angle, closeTo(tilt, 0.02));
    expect(line.width, closeTo(120 + 14, 5));
    expect(line.height, closeTo(10 + 14, 4));
  });
}
