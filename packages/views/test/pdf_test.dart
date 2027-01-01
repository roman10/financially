import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:pdf_text/pdf_text.dart' as read;
import 'package:test/test.dart';
import 'package:views/src/shared/pdf.dart';

/// The PDF files that the app writes, read again with PDFium.
void main() {
  PdfFont font(String weight) =>
      PdfFont(File('../../app/fonts/Figtree-$weight.ttf').readAsBytesSync());
  final plain = font('Regular'), strong = font('SemiBold');
  PdfFile file() => PdfFile(title: 'A “title”', on: Day(2030, 11, 3), fonts: [plain, strong]);

  test('has text that can be read again, on every page', () {
    final made = file();
    made.addPage(width: 842, height: 595)
      ..text('Eating out −1,234', 36, 50, font: plain, size: 9)
      ..text(r'Total S$5 é', 36, 90, font: strong, size: 9, color: 0x6F1D4D)
      ..rule(36, 95, 100, color: 0xDAD6D8);
    made.addPage(width: 842, height: 595).text('Second', 36, 50, font: plain, size: 9);
    final pages = read.readPdf(made.bytes);
    final texts = [
      for (final page in pages) [for (final word in page.words) word.text].join(' '),
    ];
    expect(texts, [r'Eating out −1,234 Total S$5 é', 'Second']);
  });

  test('has pictures, each only once', () {
    final made = file(), page = made.addPage(width: 100, height: 100);
    final picture = PdfPicture(Uint8List(2 * 3 * 3), width: 2, height: 3);
    page
      ..picture(picture, 0, 0, width: 20, height: 30)
      ..picture(picture, 50, 0, width: 20, height: 30);
    final text = String.fromCharCodes(made.bytes);
    expect('/Subtype/Image'.allMatches(text), hasLength(1));
    expect(read.readPdf(made.bytes), hasLength(1));
  });

  test('knows what its fonts can write, and how wide that is', () {
    expect(plain.writes(r'Rent, S$1,234 – “a” ••••'), isTrue);
    expect(plain.writes('陈'), isFalse);
    // Digits are all as wide as each other, so that columns line up.
    expect({for (final digit in '0123456789'.split('')) plain.widthOf(digit, 9)}, hasLength(1));
    expect(strong.widthOf('Total', 9), greaterThan(plain.widthOf('Total', 9)));
    expect(plain.lines('one two three', 10, plain.widthOf('one two', 10) + 0.1), [
      'one two',
      'three',
    ]);
    expect(plain.lines('unbreakable', 10, 5), ['unbreakable']);
  });
}
