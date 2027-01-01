/// Damaged files, files that aren't what they seem, and mistakes in formats. Whatever a file holds,
/// it must be read right, or a person must be told. Nothing may be wrong or missing silently.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const header = 'Date,Details,Out,In\n';

String fixture(String name) => File('test/fixtures/$name.csv').readAsStringSync();

/// What is read, or one line that starts with "refused".
List<String> readBytes(List<int> bytes, {List<Format>? formats, String name = 'x.csv'}) {
  try {
    return describe(readStatement(name, Uint8List.fromList(bytes), formats ?? builtInFormats()));
  } on NotRecognised catch (e) {
    return ['refused: ${e.reasons.join(' ')}'];
  }
}

List<String> readBuiltIn(String csv) => readBytes(utf8.encode(csv));

Matcher refuses(String because) =>
    throwsA(isA<NotRecognised>().having((e) => e.reasons.join(' '), 'reasons', contains(because)));
Matcher refusesFormat(String because) =>
    throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(because)));

void main() {
  group('a damaged file', () {
    test('that is cut off inside an amount', () {
      final card = [
        'Account details for:,OCBC Example Credit Card 1111-2222-3333-4444',
        'Credit limit,1',
        'Transaction date,Description,Withdrawals (SGD),Deposits (SGD)',
        '21/03/2030,EXAMPLE CAFE,6.40,',
        '18/03/2030,EXAMPLE TOYS,845.00,',
      ].join('\n');
      final cut = card.substring(0, card.indexOf('845.00') + 2);
      expect(readBuiltIn(cut).skip(1), [
        '4 2030-03-21 -6.40 | EXAMPLE CAFE',
        'line 5 unreadable-row: The file ends in the middle of this line, so download it again.',
      ]);
      // The line is whole here, although nothing ends it.
      expect(readBuiltIn(card).last, '4 2030-03-21 -6.40 | EXAMPLE CAFE');
    });

    test('that is cut off anywhere never stops the app', () {
      for (final file in Directory('test/fixtures').listSync().cast<File>()) {
        final bytes = file.readAsBytesSync(), name = file.uri.pathSegments.last;
        for (var end = 0; end < bytes.length; end += 13) {
          expect(() => readBytes(bytes.sublist(0, end), name: name), returnsNormally);
        }
      }
    });

    test('with a quote that opens in one row and closes in a later one', () {
      final read = readWith(
        testFormat(),
        '${header}2030-03-01,"BIG SHOP,5.00,\n2030-03-02,Lunch,6.00,\n2030-03-03,TV 55",300.00,\n',
      );
      expect(read.skip(1), [
        '2 2030-03-01 -5.00 | "BIG SHOP',
        '3 2030-03-02 -6.00 | Lunch',
        '4 2030-03-03 -300.00 | TV 55"',
      ]);
      // A day in a text doesn't make a row of it.
      expect(
        readWith(testFormat(), '${header}2030-03-01,"Ticket\n2030-03-02 to Oslo",5.00,\n').last,
        '2-3 2030-03-01 -5.00 | Ticket 2030-03-02 to Oslo',
      );
    });

    test('with a line break missing between two rows', () {
      final csv = fixture('sg.dbs.account').replaceFirst('PERSON,,\n', 'PERSON,,');
      expect(
        readBuiltIn(csv).last,
        endsWith(
          'unreadable-row: This line looks like two rows without a line break between them.',
        ),
      );
    });

    test('whose header has been sorted to the bottom', () {
      final [first, ...rows] = fixture('saxo.cash.usd').trim().split('\n');
      final read = readBytes(utf8.encode([...rows, first].join('\n')), name: 'saxo.usd.csv');
      expect(read, [
        for (final (i, _) in rows.indexed)
          'line ${i + 1} unreadable-row: This row is above the header.',
      ]);
    });
  });

  group('a file that isn’t what its name says', () {
    test('is refused', () {
      List<int> utf16(String text) => [
        0xff,
        0xfe,
        for (final c in text.codeUnits) ...[c, 0],
      ];
      final files = {
        'UTF-16': utf16(fixture('sg.ocbc.srs')),
        'a ZIP file': [0x50, 0x4b, 3, 4, 20, 0, 0, 0],
        'a web page': utf8.encode('<html><table><tr><td>Date</td><td>In</td></tr></table></html>'),
        'nothing': <int>[],
        'one line break': [10],
        'a ledger': utf8.encode('SQLite format 3\u0000'),
      };
      files.forEach(
        (what, bytes) => expect(readBytes(bytes).single, startsWith('refused'), reason: what),
      );
    });
  });

  group('a bank that changes its layout', () {
    test('by adding, dropping, renaming or moving a column isn’t misread', () {
      const names = ['Transaction Date', 'Transaction Description', 'Withdrawal', 'Deposit'];
      final csv = fixture('sg.uob.savings'), line = '${names.join(',')},Available Balance';
      for (final other in [
        'Branch,$line',
        '$line,Branch',
        names.join(','),
        line.replaceFirst('Deposit', 'Credit'),
        line.replaceFirst('Withdrawal,Deposit', 'Deposit,Withdrawal'),
      ]) {
        expect(readBuiltIn(csv.replaceFirst(line, other)).single, startsWith('refused'));
      }
    });

    test('by writing its balance with commas', () {
      final dbs = fixture('sg.dbs.account.v2')
          .replaceFirst('Ledger Balance:,500.00', 'Ledger Balance:,"1,500.00"');
      expect(readBuiltIn(dbs), contains('start of 2030-03-20: 1500.00'));

      final uob = fixture('sg.uob.card.v3').replaceFirst(':,55.25', ':,"2,055.25"');
      // 40.00 - 4.75 was spent that day.
      expect(readBuiltIn(uob), contains('start of 2030-03-12: -2020.00'));
    });

    test('by writing DR after a balance that is owed', () {
      final csv = fixture('sg.dbs.srs').replaceFirst('Balance:,80.00', 'Balance:,80.00 DR');
      expect(readBuiltIn(csv).last, contains('balance-not-found'));
    });

    test('by writing the account number with spaces', () {
      for (final name in ['sg.ocbc.srs', 'sg.dbs.srs']) {
        final csv = fixture(name);
        final spaced = csv.replaceFirstMapped(
          RegExp(r'SRS Account ([\d-]+)'),
          (m) => 'SRS Account ${m[1]!.replaceAll('-', ' ')}',
        );
        expect(readBuiltIn(spaced), readBuiltIn(csv));
      }
    });

    test('by writing the month before the day', () {
      const above =
          'Account details for:,OCBC Example Credit Card 1111-2222-3333-4444\nCredit limit,1\n'
          'Transaction date,Description,Withdrawals (SGD),Deposits (SGD)\n';
      // The second row shows that these are 4 and 25 March, so the first can't be kept as 3 April.
      expect(readBuiltIn('${above}03/04/2030,A,7.00,\n03/25/2030,B,6.40,\n'), [
        'refused: It has the day “03/25/2030”, so its days and months are the other way round from '
            'what format sg.ocbc.card expects.',
      ]);
    });
  });

  group('text that looks like something else', () {
    test('digits after a comma without quotes', () {
      final format = testFormat(
        header: '"Date", "Details", "Sum", "Ref"',
        columns: 'amount = "Sum"\nreference = "Ref"',
      );
      const row = '2030-03-01,CAR PARK, 2,-5.00,\n';
      expect(readWith(format, 'Date,Details,Sum,Ref\n$row').skip(1), [
        'line 2 unreadable-row: This line has more columns than the header.',
      ]);
      // Here every row ends with a comma, so an extra one isn't the last.
      const others = '2030-03-01,A,1,,\n2030-03-01,B,1,,\n';
      expect(
        readWith(format, 'Date,Details,Sum,Ref\n$others${row.trim()},\n').last,
        'line 4 unreadable-row: This line has more columns than the header.',
      );
    });

    test('digits after a comma in a text that comes before the amount', () {
      // The last column is text too, so an extra comma could be in either text.
      const row = '01 Mar 2030,CAR PARK, 2,,5.00,,,';
      final csv = '${fixture('sg.dbs.account.v2').trimRight()}\n$row\n';
      expect(
        readBuiltIn(csv).last,
        contains('A comma in the text makes it unclear which number is the amount.'),
      );
    });

    test('a name for the account with years in it', () {
      final csv = fixture('sg.dbs.account.v2').replaceFirst('POSB Example', 'Holiday 2029-2030');
      expect(readBuiltIn(csv).first, startsWith('DBS Assets:DBS 111222223 SGD'));
    });

    test('an amount in brackets on a line without a day', () {
      final csv = '${fixture('sg.ocbc.account')}\n,,SERVICE CHARGE,(20.00),\n';
      expect(readBuiltIn(csv).last, contains('This line has a number but no day'));
    });

    test('ways to write an amount that aren’t understood are reported', () {
      const amounts = [
        '(5.00)', '5.00 CR', '5.00DR', '5.00-', '€5', r'S$5', r'$-5', r'$', '5.', '1e3', //
        "1'234.50", '1 234.50', '1\u00a0234.50', '="5.00"', '٥', '"1,2345"', '"5,20"', '#####',
      ];
      for (final amount in amounts) {
        final read = readWith(testFormat(), '${header}2030-03-01,Lunch,$amount,\n');
        expect(read.last, contains('isn’t a number'), reason: amount);
      }
    });

    test('days that don’t exist are reported', () {
      for (final day in ['2030-02-29', '2030-13-01', '2030-00-10', '2030-03-00', '2030-3-1 9:00']) {
        final read = readWith(testFormat(), '$header$day,Lunch,5,\n');
        expect(read.last, contains('isn’t a day'), reason: day);
      }
      for (final day in ['0001-01-01', '1899-12-31', '9999-12-31']) {
        final read = readWith(testFormat(), '$header$day,Lunch,5,\n');
        expect(read.last, contains('can’t be the right day'), reason: day);
      }
    });

    test('a day without separators that has lost its zero', () {
      final format = testFormat().replaceFirst('%Y-%m-%d', '%d%m%Y');
      // A spreadsheet drops the zero of 01122030, and 1 December must not become 11 February.
      expect(readWith(format, '${header}1122030,Lunch,5,\n').last, contains('isn’t a day'));
      expect(readWith(format, '${header}01122030,Lunch,5,\n').last, '2 2030-12-01 -5 | Lunch');
    });
  });

  group('two accounts in one file', () {
    test('one after another aren’t taken for one', () {
      final format = testFormat(find: r"account = 'Account:,(\d+)'");
      const first = 'Account:,11111111\n${header}2030-03-01,Lunch,5,\n\n';
      expect(
        () => readWith(format, '${first}Account:,22222222\n${header}2030-03-02,Rent,500,\n'),
        refuses('Line 5 starts another account'),
      );
      // Two downloads about one account can be joined.
      expect(
        readWith(format, '$first${header}2030-03-02,Rent,500,\n'),
        contains('6 2030-03-02 -500 | Rent'),
      );
    });

    test('and a row that names none', () {
      final format = testFormat(
        header: '"Date", "Details", "Sum", "Account"',
        columns: 'amount = "Sum"\naccount = "Account"',
      );
      const rows = '2030-03-01,A,5,1-1\n2030-03-02,B,6,\n';
      final read = readWith(format, 'Date,Details,Sum,Account\n$rows');
      expect(read, hasLength(3));
      expect(
        read.last,
        'line 3 unreadable-row: This line doesn’t say which account it belongs to.',
      );
    });
  });

  test('a balance after each row still counts when one day is out of order', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum", "Left"',
      columns: 'amount = "Sum"\nbalance = "Left"',
    );
    final read = readWith(
      format,
      'Date,Details,Sum,Left\n2030-03-02,A,5,15\n2030-03-01,B,3,18\n2030-03-03,C,1,19\n',
    );
    // It held 10 before all of these.
    expect(read.take(3), [
      'Test Bank Assets:Test  SGD addsUp',
      'start of 2030-03-01: 10',
      'start of 2030-03-03: 18',
    ]);
  });

  group('large files', () {
    // Ten times as much can take ten times as long, and more on a busy computer, but not a hundred
    // times.
    void expectSteady(String Function(int size) csvOf, int size) {
      Duration best(int size) {
        final csv = csvOf(size);
        final times = <Duration>[];
        for (var i = 0; i < 3; i++) {
          final time = Stopwatch()..start();
          readWith(testFormat(), '$header$csv');
          times.add(time.elapsed);
        }
        return times.reduce((a, b) => a < b ? a : b);
      }

      expect(best(size), lessThan(best(size ~/ 10) * 40));
    }

    test('with many rows are read quickly', () {
      expectSteady((size) => '2030-03-01,"SHOP ""1"", SINGAPORE",1.25,\n' * size, 20000);
    });

    test('with a very long cell are read quickly', () {
      expectSteady((size) => '2030-03-01,"${'long text ' * size}",5,\n', 100000);
    });

    test('with many stray quotes are read quickly', () {
      expectSteady((size) => '2030-03-01,"SHOP,five,\n' * size, 20000);
    });

    test('keep every digit of an amount', () {
      final digits = '9' * 40, small = '0.${'0' * 30}1';
      final read = readWith(
        testFormat(),
        '${header}2030-03-01,A,$digits.99,\n2030-03-02,B,$small,\n',
      );
      expect(read.join(), allOf(contains('-$digits.99'), contains('-$small')));
    });
  });

  group('a mistake in a format', () {
    test('is told in one line, whatever it is', () {
      const bits = [
        '"', "'", '[', ']', '{', '=', '\n', r'\', '1', '-', '2030-13-45', '1e999', '0x', 'true', //
        '#', '"""', '\u0000', '😀', '1.5', 'nan', '99999999999999999999999', '[[match]]\n', r'\u12',
      ];
      final random = Random(7);
      final sources = [
        for (final file in Directory('formats').listSync().whereType<File>())
          if (file.path.endsWith('.toml')) file.readAsStringSync(),
      ];
      for (var i = 0; i < 2000; i++) {
        final source = sources[random.nextInt(sources.length)], at = random.nextInt(source.length);
        final damaged = source.replaceRange(
          at,
          min(source.length, at + random.nextInt(12)),
          bits[random.nextInt(bits.length)],
        );
        try {
          Format.parse(damaged, source: 'own.toml');
        } on FormatException catch (e) {
          expect(e.message, startsWith('own.toml: '));
        }
      }
    });

    test('doesn’t leave out every row', () {
      // A pattern that fits nothing at all fits every line.
      for (final skip in ["'(Page)?'", "'^Total|'"]) {
        expect(
          () => Format.parse(testFormat(tables: '[rows]\nskip = [$skip]')),
          refusesFormat('fits an empty line, and so every line'),
        );
      }
      final read = readWith(
        testFormat(tables: "[rows]\nskip = ['A']"),
        '${header}2030-03-01,A,5,\nAll,,5,\n',
      );
      expect(read.skip(1), [
        'line 2 row-skipped: The format leaves this line out, although it has a day and an amount.',
      ]);
    });

    test('doesn’t make the app wait for ever', () {
      for (final pattern in [r'^(.*,)*Total$', r'^((\w+ )+,?){2,}$', r'(?:[^)]+)+$']) {
        expect(
          () => Format.parse(testFormat(tables: "[rows]\nskip = ['$pattern']")),
          refusesFormat('can take for ever'),
          reason: pattern,
        );
      }
      for (final pattern in [r'^(\d+) (of|\(all\)) \d+$', r'^(Page [(*+] )+\d', r'(ab){2}c+']) {
        Format.parse(testFormat(tables: "[rows]\nskip = ['$pattern']"));
      }
    });

    test('is told if a key would do nothing', () {
      for (final key in ["contains = 'Kestrel'", 'more_columns = true']) {
        final toml = testFormat(columns: 'amount = 3')
            .replaceFirst(RegExp(r'header = .*'), "shape = ['.*', '.*', '.*']\n$key")
            .replaceFirst('[find]\n', '')
            .replaceFirst('"Date"', '1')
            .replaceFirst('"Details"', '2');
        expect(() => Format.parse(toml), refusesFormat('is about a header'));
      }
    });
  });

  group('a column that says which way money went', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum", "DR/CR"',
      columns: 'amount = "Sum"',
      tables: '[direction]\ncolumn = "DR/CR"\nmoney_in = ["CR"]\nmoney_out = ["DR", "D"]',
    );
    const header = 'Date,Details,Sum,DR/CR\n';

    test('gives an amount its sign', () {
      const rows = '2030-03-01,A,5.00,DR\n2030-03-02,B,7.00,CR\n2030-03-03,C,1.00,D\n';
      expect(readWith(format, '$header$rows').skip(1), [
        '2 2030-03-01 -5.00 | A',
        '3 2030-03-02 7.00 | B',
        '4 2030-03-03 -1.00 | C',
      ]);
    });

    test('gives an opening balance its sign', () {
      final withOpening = testFormat(
        header: '"Date", "Details", "Sum", "DR/CR"',
        find: r"balance = 'Balance:,([-\d.]+)'",
        columns: 'amount = "Sum"',
        tables:
            "[rows]\nopening_balance = 'Brought forward'\n"
            '[direction]\ncolumn = "DR/CR"\nmoney_in = ["CR"]\nmoney_out = ["DR"]',
      );
      const rows = ',Brought forward,50.00,DR\n2030-03-01,A,5.00,DR\n';
      final read = readWith(withOpening, 'Balance:,-55.00\n$header$rows');
      expect(read, contains('Test Bank Assets:Test  SGD addsUp'));
      expect(read, contains('start of 2030-03-01: -50.00'));
    });

    test('has to say something known, about an amount that isn’t below zero', () {
      const rows = '2030-03-01,A,5.00,\n2030-03-02,B,-7.00,CR\n';
      expect(readWith(format, '$header$rows').skip(1), [
        'line 2 unreadable-row: This line has “” where it should say which way the money went.',
        'line 3 unreadable-row: This line has an amount below zero, so its direction isn’t clear.',
      ]);
    });

    test('needs one column of amounts', () {
      expect(
        () => Format.parse(
          testFormat(tables: '[direction]\ncolumn = "In"\nmoney_in = ["CR"]\nmoney_out = ["DR"]'),
        ),
        refusesFormat('[direction] needs “columns.amount”'),
      );
    });
  });

  group('the README is right that', () {
    test('a column that is there twice can be named by its number everywhere', () {
      final expects = testFormat(
        header: '"Date", "Details", "Sum", "Kind", "Kind"',
        columns: 'amount = "Sum"',
        tables: '[expect]\n5 = ["ok"]',
      );
      final trades = testFormat(
        header: '"Date", "Details", "Units", "Kind", "Kind"',
        columns: '',
        tables: '[trades]\naction = "Details"\narrived = ["Buy"]\nunits = 3\ncommodity = "{5}"',
      );
      expect(() => Format.parse(expects), returnsNormally);
      expect(() => Format.parse(trades), returnsNormally);
    });

    test('a pattern in [find] is looked for in one line at a time', () {
      final format = testFormat(
        find: r"""balance = 'Balance:,\s*(-?[\d.,]+)'
balance_day = 'As at:,(\S+)'""",
      );
      const above = 'As at:,2030-03-05\nBalance:,\n12 branches\n';
      final read = readWith(format, '$above${header}2030-03-01,A,5,\n');
      expect(read.last, contains('balance-not-found'));
    });

    test('N/A counts as empty', () {
      final format = testFormat(
        header: '"Date", "Details", "Sum", "Foreign", "Of"',
        columns: 'amount = "Sum"\nforeign_amount = "Foreign"\nforeign_currency = "Of"',
      );
      const rows = '2030-03-01,A,-5,0.00,N/A\n';
      expect(readWith(format, 'Date,Details,Sum,Foreign,Of\n$rows').last, '2 2030-03-01 -5 | A');
    });

    test('it is enough to write a format for a new bank', () {
      const csv = '''
Harbour Credit Union;;;;;
Konto;NL 00 1234 5678 90;;;;
;;;;;
Booked;Purchased;What;Amount;Currency;Balance after
03.03.30;01.03.30;"Cafe ""Zur Post""; Bonn";-1.234,50;EUR;765,50
02.03.30;-;Salary;2.000,00;EUR;2.000,00
Total;;;765,50;;
''';
      const toml = r'''
id = "xx.harbour.account"
bank = "Harbour"
account = "Assets:Harbour"
[match]
header = ["Booked", "Purchased", "What", "Amount", "Currency", "Balance after"]
[find]
account = '^Konto;([\w ]+)'
[columns]
day = "Booked"
purchased = "Purchased"
text = "What"
amount = "Amount"
currency = "Currency"
balance = "Balance after"
[read]
day = "%d.%m.%y"
separator = ";"
decimal_comma = true
[rows]
skip = ['^Total;']
''';
      expect(readWith(toml, csv), [
        'Harbour Assets:Harbour NL001234567890 EUR addsUp',
        'start of 2030-03-02: 0.00',
        'start of 2030-03-03: 2000.00',
        '6 2030-03-02 2000.00 | Salary',
        '5 2030-03-03 (2030-03-01) -1234.50 | Cafe "Zur Post"; Bonn',
      ]);
    });
  });
}
