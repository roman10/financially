import 'dart:io';
import 'dart:math';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'other_layouts.dart';

const csv = '''
Example Person,1 Invented Road
Account Number:,111-222222-3,SGD
Statement date,31 Mar 2030
Closing Balance:,"SGD 1,161.00"

Date,Details,Reference,Out,In,Balance
01/03/2030,SALARY of Zoë 陳大文,REF1234,,"1,200.00","1,200.00"
28/03/2030,EXAMPLE CAFE 28MAR,REF1234,30.00,,"1,170.00"
30/03/2030,"TAXI, ""late"" on 29/03/2030",REF5678,9.00,,"1,161.00"
''';

String scramble(String text, {int seed = 1}) => scrambled(bytesOf(text), random: Random(seed))!;

final _words = RegExp(r'[\p{L}\p{N}]{3,}', unicode: true);

void main() {
  test('nothing of what was in the file is left', () {
    final made = scramble(csv);
    for (final real in [
      'Person', 'Invented', 'Road', '222222', '161', 'SALARY', 'Zoë', '陳', 'CAFE', 'REF1234', //
      'TAXI', 'late', '28MAR', '2030-03', '31 Mar',
    ]) {
      expect(made, isNot(contains(real)));
    }
  });

  test('the layout and the words that any bank uses stay', () {
    final lines = scramble(csv).split('\n');
    expect(lines, hasLength(csv.split('\n').length));
    expect(lines[1], startsWith('Account Number:,'));
    expect(lines[1], endsWith(',SGD'));
    expect(lines[1], matches(RegExp(r',\d{3}-\d{6}-\d,')));
    expect(lines[3], startsWith('Closing Balance:,"SGD '));
    expect(lines[4], isEmpty);
    expect(lines[5], 'Date,Details,Reference,Out,In,Balance');
  });

  test('the rows still add up, and what was the same still is', () {
    final made = scramble(csv), table = tableToLabel(bytesOf(made))!;
    final labels = guessLabels(table).labels(bank: 'Made Up', isOwed: false);
    final read = readLabelled('made.csv', bytesOf(made), labels, id: 'own.x').read!;
    expect(read.problems, isEmpty);
    expect(read.statements.single.proof, Proof.addsUp);
    expect(read.statements.single.rows, hasLength(3));

    final rows = table.lines.sublist(table.lines.length - 3);
    expect(rows[0][2], rows[1][2]);
    expect(rows[0][2], isNot(rows[2][2]));
    // The balance above the rows is still the last one, and the days are as far apart.
    expect(table.lines[3][1], 'SGD ${rows[2][5]}');
    final days = [for (final row in read.statements.single.rows) row.day];
    expect(days.first.addDays(27), days[1]);
    expect(days.last.start.year, 2030);
  });

  test('each time it is another one', () {
    expect(scramble(csv), isNot(scramble(csv, seed: 2)));
  });

  test('a line of words above rows without names isn’t taken for the names', () {
    final made = scramble('''
Example Person,Invented Road,Singapore
01/03/2030,SALARY,1200.00
28/03/2030,EXAMPLE CAFE,-30.00
''');
    expect(made, isNot(contains('Person')));
    expect(made, isNot(contains('Road')));
  });

  test('a day above the rows doesn’t make its line a row', () {
    final made = scramble('''
Statement Date:,12 Mar 2030
Details,Date,Amount
SALARY,01 Mar 2030,1200.00
EXAMPLE CAFE,28 Mar 2030,-30.00
''');
    expect(made, matches(RegExp(r'^Statement Date:,\d{2} [A-Z][a-z]{2} 20\d\d\n')));
  });

  test('a PDF can’t be scrambled', () {
    expect(scrambled(bytesOf('%PDF-1.4 and nothing else')), isNull);
  });

  group('the files that the app knows', () {
    for (final file in Directory('test/fixtures').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      test(name, () {
        final bytes = file.readAsBytesSync(), before = tableToLabel(bytes)!;
        final kept = {for (final name in guessLabels(before).names) ...name.split(RegExp(r'\W+'))};
        for (var seed = 0; seed < 20; seed++) {
          final after = tableToLabel(bytesOf(scrambled(bytes, random: Random(seed))!))!;
          expect(
            [for (final row in after.lines) row.cells.length],
            [for (final row in before.lines) row.cells.length],
          );
          // The same columns are recognised, so a format made from it reads the real file.
          expect(guessLabels(after).header, guessLabels(before).header);
          expect(guessLabels(after).columns, guessLabels(before).columns);
          for (final (i, row) in before.lines.indexed) {
            for (final (at, cell) in row.cells.indexed) {
              final still = _words
                  .allMatches(cell)
                  .map((word) => word[0]!)
                  .toSet()
                  .intersection({for (final m in _words.allMatches(after.lines[i][at])) m[0]!})
                  .difference(kept);
              final odd = still.where((word) => !_usual.hasMatch(word)).toList();
              expect(odd, isEmpty, reason: 'line ${row.line}, column ${at + 1}, seed $seed');
            }
          }
        }
      });
    }
  });

  group('other ways to write numbers and days stay as they are', () {
    for (final MapEntry(key: name, value: (:csv, rows: _, sum: _, last: _))
        in otherLayouts.entries) {
      test(name, () {
        final before = guessLabels(tableToLabel(bytesOf(csv))!);
        for (var seed = 0; seed < 20; seed++) {
          final made = scramble(csv, seed: seed);
          final after = guessLabels(tableToLabel(bytesOf(made))!);
          expect(after.columns, before.columns, reason: made);
          expect(after.style, before.style, reason: made);
          expect(after.days.map((day) => day.pattern), contains(before.days.first.pattern));
        }
      });
    }
  });
}

/// What can still be in the same place: words that any bank uses, a currency, and the month or the
/// year of a day that moved, all of which are made up in the files here.
final _usual = RegExp(
  r'^(2030|2029|2031|000+|[A-Z]{3}|jan\w*|feb\w*|mar\w*|apr\w*|may|jun\w*|jul\w*|aug\w*|sep\w*|oct\w*'
  r'|nov\w*|dec\w*|account|activity|amount|available|balance|bank|card|code|credit|date|debit'
  r'|deposits?|description|details|for|from|history|ledger|limit|number|opening|previous|savings'
  r'|statement|status|settled|pending|total|transactions?|type|value|withdrawals?|completed'
  r'|current|currency|period|posted|reference|outstanding|interest|transfer|payment|success)$',
  caseSensitive: false,
);
