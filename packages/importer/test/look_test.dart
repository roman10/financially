/// What the app shows beside the rows it read: the lines of the file, and how they add up.
library;

import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers.dart';
import 'pdf_test.dart' show cards, drawnFrom;
import 'xls_writer.dart';

FileLook look(String name, List<int> bytes) {
  final format = readStatement(name, .fromList(bytes), builtInFormats()).format;
  return lookAt(name, .fromList(bytes), builtInFormats().singleWhere((f) => f.id == format))!;
}

void main() {
  test('every row stands on a line that is shown, and the names of the columns above it', () {
    for (final file in Directory('test/fixtures').listSync().whereType<File>()) {
      final name = p.basename(file.path);
      final FileLook(:lines, :header, :read) = look(name, file.readAsBytesSync());
      final shown = {for (final line in lines) line.line: line};
      expect(shown, hasLength(lines.length), reason: name);
      expect(lines.where((line) => line.isBlank), isEmpty, reason: name);
      for (final statement in read!.statements) {
        for (final row in statement.rows) {
          expect(
            shown[row.line]?.joined(' '),
            contains(RegExp(r'\d')),
            reason: '$name ${row.line}',
          );
          expect(row.line, greaterThan(header ?? 0), reason: name);
        }
      }
    }
  });

  test('cells are those of the file, also where a format cuts one into pieces', () {
    final file = File('test/fixtures/sg.hsbc.card.csv').readAsBytesSync();
    final FileLook(:lines, :header) = look('hsbc.csv', file);
    expect(lines.map((line) => line.cells.length).toSet(), {3});
    expect(header, null);
  });

  test('a page has its lines with their places, and rows count the same way', () {
    final FileLook(:lines, :header, :read) = look('cards.pdf', drawnFrom(cards));
    expect(header, null);
    final row = read!.statements.first.rows.first;
    expect(lines[row.line - 1].cells, ['16 DEC', '14 DEC', 'KITE CAFE', 'SINGAPORE', '12.50']);
    expect(lines[row.line - 1].places.single.toJson(), row.places.first.toJson());
  });

  test('an Excel file has days as the bank’s own files write them', () {
    final file = xls([
      ['Date', 'Details', 'Out', 'In'],
      [DateTime.utc(2030, 3, 1), 'Kite Cafe', 12.5, null],
    ]);
    final format = Format.parse(
      testFormat(read: 'day = "%d/%m/%Y"').replaceFirst('day = "%Y-%m-%d"\n', ''),
    );
    expect(lookAt('a.xls', file, format)!.lines.last.cells.take(3), [
      '01/03/2030',
      'Kite Cafe',
      '12.5',
    ]);
  });

  test('without its format a file still has its lines, and no rows', () {
    final csv = bytesOf('Date;Details\n\n2030-03-01;Kite\n');
    for (final format in [null, Format.parse(testFormat())]) {
      final FileLook(:lines, :header, :read) = lookAt('a.csv', csv, format)!;
      expect(
        [for (final line in lines) '${line.line} ${line.cells}'],
        ['1 [Date, Details]', '3 [2030-03-01, Kite]'],
      );
      expect((header, read), (null, null));
    }
    expect(lookAt('a.pdf', bytesOf('%PDF-1.4'), null), null);
  });

  test('a file says from which balance to which its rows lead', () {
    var both = 0;
    void check(String name, StatementFile file) {
      for (final Statement(:opening, :closing, :rows, :missing) in file.statements) {
        if (opening == null || closing == null) continue;
        both++;
        final sum = rows.fold(missing ?? Decimal.zero, (sum, row) => sum + row.amount!);
        expect(opening + sum, closing, reason: name);
      }
    }

    for (final file in Directory('test/fixtures').listSync().whereType<File>()) {
      check(p.basename(file.path), look(p.basename(file.path), file.readAsBytesSync()).read!);
    }
    expect(both, greaterThan(5));

    final [first, _] = look('cards.pdf', drawnFrom(cards)).read!.statements;
    expect(('${first.opening}', '${first.closing}', first.missing), ('-200.00', '-185.30', null));
    // Without one of its rows.
    final short = [cards.first.replaceFirst(RegExp('02 JAN.*\n.*\n'), '\n'), cards.last];
    final off = look('cards.pdf', drawnFrom(short)).read!.statements.first;
    expect(
      ('${off.opening}', '${off.closing}', '${off.missing}'),
      ('-200.00', '-185.30', '-72.80'),
    );
    check('cards.pdf', look('cards.pdf', drawnFrom(short)).read!);
  });
}
