import 'dart:isolate';

import 'package:pdf_text/pdf_text.dart';
import 'package:test/test.dart';

import 'pdf_writer.dart';

/// Reads and draws the same file again and again, and gives what differs from the first time.
Future<int> _readOften(int isolate) => Isolate.run(() {
  final pages = [
    for (var page = 0; page < 3; page++)
      [for (var y = 60; y < 800; y += 12) drawn('ISOLATE $isolate PAGE $page', 60, y)].join(),
  ];
  final file = pdf(pages), locked = pdf(pages, password: 'open');
  String words() =>
      [for (final page in readPdf(file)) ...page.lines.map((line) => line.text)].join();
  final first = words(), picture = drawPage(file, 1, width: 300).pixels;
  var others = 0;
  for (var i = 0; i < 40; i++) {
    if (words() != first) others++;
    final PdfPicture(:pixels) = drawPage(file, 1, width: 300);
    if (pixels.length != picture.length) others++;
    if (opensWith(locked, 'wrong') || !opensWith(locked, 'open')) others++;
    if (pageSizes(file).length != 3) others++;
  }
  return others;
});

void main() {
  test('several isolates can read at once', () async {
    // PDFium itself can't, and takes the whole program with it.
    expect(await Future.wait([for (var i = 0; i < 6; i++) _readOften(i)]), everyElement(0));
  });

  test('a file that can’t be read holds up nobody', () async {
    for (var i = 0; i < 2; i++) {
      await Isolate.run(() {
        try {
          readPdf(pdf(['']).sublist(0, 20));
        } on PdfUnreadable {
          return;
        }
      });
    }
    expect(readPdf(pdf([''])), hasLength(1));
  });
}
