import 'dart:convert';

import 'package:pdf_text/pdf_text.dart';
import 'package:test/test.dart';

import 'pdf_writer.dart';

/// Where each line of the page is, from its left edge and down from its top edge.
const lines = [
  (60, 100, '03 Mar 2031'),
  (60, 116, 'KITE CAFE 12.40'),
  (60, 132, 'SALARY 5,200.00'),
];

/// The same page however it's stored. A page that is turned by [rotate] has its text drawn turned
/// back, as landscape pages do. The part of [box] is what is shown.
List<PdfPage> page(int rotate, List<num> box, {String extra = ''}) {
  final [x0, y0, x1, y1] = box;
  final content = [
    for (final (x, y, text) in lines)
      switch (rotate) {
        90 => drawn(text, x0 + y, y0 + x, turn: '0 1 -1 0'),
        180 => drawn(text, x1 - x, y0 + y, turn: '-1 0 0 -1'),
        270 => drawn(text, x1 - y, y1 - x, turn: '0 -1 1 0'),
        _ => drawn(text, x0 + x, y1 - y),
      },
  ].join();
  return readPdf(pdf(['$content$extra'], rotate: rotate, mediaBox: [0, 0, 700, 700], cropBox: box));
}

List<String> textOf(PdfPage page) => [for (final line in page.lines) line.text];

Matcher unreadable(PdfProblem problem) =>
    throwsA(isA<PdfUnreadable>().having((e) => e.problem, 'problem', problem));

void main() {
  final expected = [for (final (_, _, text) in lines) text];

  test('words are where they are seen, however the page is stored', () {
    for (final rotate in [0, 90, 180, 270]) {
      final only = page(rotate, [50, 80, 650, 680]).single;
      expect(textOf(only), expected, reason: '$rotate');
      expect((only.width, only.height), (600, 600));
      for (final (i, (x, y, text)) in lines.indexed) {
        final box = only.lines[i].box;
        expect(box.left, closeTo(x, 0.1), reason: '$rotate');
        expect(box.right, closeTo(x + text.length * 10 * letterWidth, 0.1), reason: '$rotate');
        // Letters stand on the line at y, and some reach below it.
        expect(box.top, inInclusiveRange(y - 12, y - 6), reason: '$rotate');
        expect(box.bottom, inInclusiveRange(y, y + 5), reason: '$rotate');
        expect(only.read(box), text, reason: '$rotate');
      }
    }
  });

  test('text that runs another way is never part of a row', () {
    final sideways = drawn('FORM REV 0042', 58, 560, turn: '0 1 -1 0', size: 7);
    final slanted = drawn('COPY', 100, 560, turn: '0.8 0.6 -0.6 0.8', size: 60);
    for (final extra in [sideways, slanted]) {
      final only = page(0, [0, 0, 700, 700], extra: extra).single;
      expect(textOf(only), containsAll(expected));
      expect(only.lines, hasLength(4));
    }
    final margin = page(0, [0, 0, 700, 700], extra: sideways).single.lines;
    expect(margin.where((line) => !line.words.first.isUpright).single.text, 'FORM REV 0042');
  });

  test('a hyphen at the end of a line stays one, and the next line stays apart', () {
    final wrapped = drawn('CO-', 60, 400) + drawn('OP 9.90', 60, 388);
    final only = page(0, [0, 0, 700, 700], extra: wrapped).single;
    expect(textOf(only).skip(3), ['CO-', 'OP 9.90']);
  });

  test('text outside the part of the page that is shown isn’t read', () {
    final hidden = drawn('HIDDEN', 60, 20);
    expect(textOf(page(0, [0, 40, 700, 700], extra: hidden).single), expected);
    expect(textOf(page(0, [0, 0, 700, 700], extra: hidden).single), [...expected, 'HIDDEN']);
  });

  group('a page with a picture for every letter', () {
    const letters = [
      (60, 100, 'POST DATE  AMOUNT(SGD)'),
      (60, 116, "03 Mar  Kite Cafe & Bar's #12  1,234,567.89CR"),
      (60, 132, 'swift brown fox jumps over 13 lazy dogs - 0.05'),
    ];
    String drawing(List<(int, int, String)> lines) =>
        [for (final (x, y, text) in lines) pictured(text, x, 700 - y)].join();
    PdfPage read(String content, {int rotate = 0}) =>
        readPdf(pdf([content], rotate: rotate, mediaBox: [0, 0, 700, 700])).single;

    test('has words like any other page', () {
      final only = read(drawing([...letters, (60, 720, 'BELOW THE PAGE')]));
      expect(textOf(only), [for (final (_, _, text) in letters) text.replaceAll('  ', ' ')]);
      for (final (i, (x, y, text)) in letters.indexed) {
        final box = only.lines[i].box;
        expect(box.left, closeTo(x, 0.1));
        expect(box.top, inInclusiveRange(y - 9, y - 6));
        expect(box.bottom, inInclusiveRange(y, y + 3));
        expect(only.read(box), text.replaceAll('  ', ' '));
      }
      final sideways = read(drawing(letters), rotate: 90);
      expect(sideways.lines, hasLength(3));
      expect(sideways.words.where((word) => word.isUpright), isEmpty);
    });

    test('never has a guessed letter', () {
      // The first picture isn't known, and the second can be two letters.
      for (final unclear in ['□', '|']) {
        final only = read(drawing([...letters, (60, 148, 'FEE 1${unclear}0.50')]));
        expect(textOf(only).last, 'FEE 1 $unknownLetter 0.50');
      }
    });

    test('never leaves out a letter that is turned over', () {
      // A line of [pictured] is one letter, and the fifth of these is the 2.
      final fee = pictured('FEE 120.50', 60, 552).trimRight().split('\n');
      final [_, width, _, _, height, left, bottom, ...rest] = fee[4].split(' ');
      final (w, h, x) = (double.parse(width), double.parse(height), double.parse(left));
      for (final place in ['-$w 0 0 $h ${x + w} $bottom', '0 $w -$h 0 ${x + h} $bottom']) {
        final turned = [...fee]..[4] = 'q $place ${rest.join(' ')}';
        final only = read(drawing(letters) + turned.join('\n'));
        expect(textOf(only).last, 'FEE 1 $unknownLetter 0.50', reason: place);
      }
    });

    test('can have text too, which counts once if it is on top of the pictures', () {
      final expected = textOf(read(drawing(letters)));
      final again = [
        for (final (i, line) in read(drawing(letters)).lines.indexed)
          for (final word in line.words)
            drawn(
              word.text,
              word.box.left,
              700 - letters[i].$2,
              size: word.box.width / word.text.length / letterWidth,
            ),
      ].join();
      for (final text in ['', again]) {
        final only = read('${drawing(letters)}$text${drawn('Page 2 of 3', 300, 20)}');
        expect(textOf(only), [...expected, 'Page 2 of 3']);
      }
    });

    test('tells a comma from an apostrophe by its height', () {
      final only = read(drawing([...letters, (60, 148, 'Noor’s 5‚000')]));
      expect(textOf(only).last, 'Noor’s 5,000');
    });

    test('is only read if most of the letters are known', () {
      final others = [for (var i = 1; i < 20; i++) (60, 148 + i * 10, '□□□□□□□□□□')];
      for (final content in [
        drawing(others),
        drawing([...others, ...letters]),
        pictured('9.90', 60, 60),
      ]) {
        final only = read(content);
        expect((only.words.isEmpty, only.isBlank), (true, false));
      }
    });
  });

  test('a page can be drawn, with its words where they were read', () {
    for (final rotate in [0, 90, 180, 270]) {
      const box = [50, 80, 650, 480];
      final content = drawn('KITE CAFE 12.40', 200, 300);
      final file = pdf(['', content], rotate: rotate, mediaBox: [0, 0, 700, 700], cropBox: box);
      final words = readPdf(file)[1].words;
      final (width, height) = pageSizes(file)[1];
      expect((width, height), rotate % 180 == 0 ? (600.0, 400.0) : (400.0, 600.0));

      final PdfPicture(width: across, height: down, :pixels) = drawPage(file, 1, width: 900);
      expect((across, down), (900, 900 * height ~/ width), reason: '$rotate');
      expect(pixels, hasLength(across * down * 4));
      var dark = 0, elsewhere = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        expect(pixels[i + 3], 255);
        if (pixels[i] > 128) continue;
        final x = i ~/ 4 % across * width / across, y = i ~/ 4 ~/ across * height / down;
        bool isIn(Box box) =>
            x >= box.left - 1 && x <= box.right + 1 && y >= box.top - 1 && y <= box.bottom + 1;
        words.any((word) => isIn(word.box)) ? dark++ : elsewhere++;
      }
      expect(elsewhere, 0, reason: '$rotate');
      expect(dark, greaterThan(100), reason: '$rotate');
    }
  });

  test('a page of an odd shape doesn’t need more memory than there is', () {
    final thread = pdf([typed('One')], mediaBox: [0, 0, 3, 14400]);
    final PdfPicture(:width, :height) = drawPage(thread, 0, width: 2000);
    expect(width * height, lessThan(40 << 20));
    expect(width, greaterThan(50));
  });

  test('a page without text is a picture or blank', () {
    final [typedPage, scan, blank] = readPdf(pdf([typed('One  Two'), picture, '']));
    expect([for (final word in typedPage.words) word.text], ['One', 'Two']);
    expect((scan.words.isEmpty, scan.isBlank), (true, false));
    expect((blank.words.isEmpty, blank.isBlank), (true, true));
  });

  test('a file that can’t be opened says why', () {
    final locked = pdf([typed('One')], password: 'secret');
    // A kind of lock that PDFium doesn't know.
    final other = latin1.encode(latin1.decode(locked).replaceFirst('/Standard', '/Elsewhere'));
    for (final (file, problem) in [
      (locked, PdfProblem.needsPassword),
      (other, PdfProblem.unknownLock),
    ]) {
      expect(() => readPdf(file), unreadable(problem));
      expect(() => drawPage(file, 0, width: 100), unreadable(problem));
    }
    expect(() => readPdf(locked, password: 'Secret'), unreadable(PdfProblem.needsPassword));
    expect((opensWith(locked, 'secret'), opensWith(locked, 'Secret')), (true, false));
    final [page] = readPdf(locked, password: 'secret');
    expect(page.words.single.text, 'One');
    expect(pageSizes(locked, password: 'secret'), [(595, 842)]);
    expect(drawPage(locked, 0, width: 100, password: 'secret').width, 100);
    for (final text in ['', '%PDF-1.7', 'hello']) {
      expect(() => readPdf(utf8.encode(text)), unreadable(PdfProblem.damaged), reason: text);
    }
    expect(() => drawPage(pdf(['']), 1, width: 100), unreadable(PdfProblem.damaged));
  });
}
