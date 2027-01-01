import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import '../../pdf_text/test/pdf_writer.dart';
import 'helpers.dart';
import 'pdf_statements_test.dart' show srs;
import 'pdf_test.dart' show cards, drawnFrom, homeLoan, savings;

StatementFile _read(Uint8List bytes) => readStatement('x.pdf', bytes, builtInFormats());

void main() {
  for (final (name, pages) in [
    ('cards', cards),
    ('savings', savings),
    ('SRS', srs),
    ('a home loan', homeLoan),
  ]) {
    test('a scan of $name says the same as the PDF it was printed from', () {
      final printed = _read(drawnFrom(pages)),
          scanned = _read(pdfOfScans(scansOf(drawnFrom(pages))));
      expect(
        describe(scanned).where((line) => !line.contains('-scan: ')),
        describe(printed).map((line) => line),
      );
      final note = scanned.problems.singleWhere((one) => one.code.endsWith('-scan'));
      final areProven = printed.statements.every((one) => one.proof == Proof.addsUp);
      expect(note.code, areProven ? 'read-from-scan' : 'check-scan');
      expect(onlyToKnow.contains(note.code), areProven);
    });
  }

  test('a few wrong letters in the names of the columns or in a day don’t matter in a scan', () {
    final last = homeLoan.last
        .replaceFirst('CREDIT     OUTSTANDING', 'CRFDIT     OUTSTANOING')
        .replaceFirst('5DEC30', 'SDEC30');
    final right = _read(pdfOfScans(scansOf(drawnFrom(homeLoan))));
    final wrong = _read(pdfOfScans(scansOf(drawnFrom([...homeLoan.take(2), last]))));
    expect(describe(wrong), describe(right));
    // Without another page, nothing says that they are wrong.
    expect(() => _read(pdfOfScans(scansOf(drawnFrom([last])))), throwsA(isA<NotRecognised>()));
  });

  test('a row of a tilted scan is marked where it is on the page', () {
    final page = [cards.first], tilted = scansOf(drawnFrom(page), tilt: 0.02);
    final row = _read(drawnFrom(page)).statements.first.rows.first.places.first;
    final scanned = _read(pdfOfScans(tilted)).statements.first.rows.first.places.first;
    expect(scanned.text, row.text);
    // It stands above the middle and to the left, so it was turned to the right and up.
    final middle = (row.left + row.right) / 2, down = (row.top + row.bottom) / 2;
    final up = (middle - 0.5) * 595 / 842 * 0.02;
    expect((scanned.top + scanned.bottom) / 2, closeTo(down + up, 0.004));
  });

  test('a page number typed on a scan doesn’t hide that it is one', () {
    final scan = pdfOfScans(scansOf(drawnFrom([cards.first])), on: drawn('Page 1 of 1', 300, 20));
    expect(_read(scan).statements, isNotEmpty);
  });

  test('a scan that is hard to read is never said to be right when it isn’t', () {
    final printed = describe(_read(drawnFrom(savings)));
    for (final across in [800, 600]) {
      final StatementFile scanned;
      try {
        scanned = _read(pdfOfScans(scansOf(drawnFrom(savings), across: across)));
      } on NotRecognised {
        continue;
      }
      if (scanned.statements.any((one) => one.proof != Proof.addsUp)) continue;
      String amounts(Iterable<String> lines) => lines
          .where((line) => line.contains(' | '))
          .map((line) => line.split(' | ').first)
          .join('\n');
      expect(amounts(describe(scanned)), amounts(printed), reason: '$across');
    }
  });
}
