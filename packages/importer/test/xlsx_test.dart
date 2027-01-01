/// Excel files as they are from Excel 2007 on. That they are read like a CSV with the same rows is in
/// xls_test.dart. Here is what only these have, and that a damaged or hostile one never looks whole.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:importer/src/open.dart';
import 'package:importer/src/rows.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'xls_test.dart' show cantOpen, isDamaged, rowsOf, tryRows;
import 'xls_writer.dart' show ExcelError, Formula, Plain, Rich, Shown;
import 'xlsx_writer.dart';

String cell(Object? it, {bool from1904 = false}) =>
    rowsOf(
          xlsx([
            [it, 'x'],
          ], from1904: from1904),
        ).single[1]
        as String;

/// An invented account, as Saxo's XLSX files have it. It has the rows of `saxo.cash.usd.csv`.
Uint8List saxo({
  String first = 'Account Summary',
  Object opening = 0,
  Object closing = -10.25,
  Object change = -60.5,
}) => zip(
  parts({
    first: [
      [
        'Account ID', 'Currency', 'Start Cash Balance', 'Credited', 'Debited', 'End Cash Balance',
        'Account value', //
      ],
      ['11111/222222', 'USD', opening, 50.25, -60.5, closing, 999.0],
    ],
    'Transactions': [
      [
        'Account ID', 'Posting Date', 'Value Date', 'Event', 'Net Change', 'Cash Balance',
        'Comment', //
      ],
      ['11111/222222', '28-Mar-2030', '30-Mar-2030', 'Shares EXA:xnys 1', change, -10.25, null],
      [
        '11111/222222',
        '28-Mar-2030',
        '28-Mar-2030',
        'Corporate Actions EXA:xnys',
        0.25,
        50.25,
        null,
      ],
      ['11111/222222', '04-Mar-2030', '04-Mar-2030', 'DEPOSIT (0000000)', 50, 50, 'Invented'],
    ],
  }),
);

StatementFile read(Uint8List bytes, {String name = 'x.xlsx'}) =>
    readStatement(name, bytes, builtInFormats());

void main() {
  test('every kind of cell', () {
    final kinds = {
      ' shared ': 'shared',
      const Rich('with fonts'): 'with fonts',
      const Plain('Café 中文 & <b>'): 'Café 中文 & <b>',
      'zeros\u0000': 'zeros',
      true: 'TRUE',
      false: 'FALSE',
      const ExcelError(0x07): '#DIV/0!',
      const Formula(12.5): '12.5',
      const Formula('of text'): 'of text',
      const Formula(true): 'TRUE',
      const Formula(ExcelError(0x2a)): '#N/A',
      const Formula(null): '',
      null: '',
      const Shown(1234.5, 4): '1234.50',
      const Shown(20, r'0.00" DR"'): '20.00 DR',
      // The usual format, named again without a code.
      const Shown(7, ''): '7',
      1e-7: '0.0000001',
    };
    kinds.forEach((it, text) => expect(cell(it), text));
    expect(
      rowsOf(
        xlsx([
          [],
          [null],
          [...kinds.keys],
        ]),
      ),
      [
        [3, ...kinds.values],
      ],
    );
  });

  test('a day is counted from 1900 or 1904, or written out', () {
    String read(Uint8List file) =>
        describe(readStatement('x', file, [Format.parse(testFormat())])).last;
    for (final from1904 in [false, true]) {
      final file = xlsx([
        ['Date', 'Details', 'Out', 'In'],
        [DateTime.utc(2030, 3), 'Lunch', 5, null],
      ], from1904: from1904);
      expect(read(file), '2 2030-03-01 -5 | Lunch');
    }
    final written = parts({
      'S': [
        ['Date', 'Details', 'Out', 'In'],
        [12345, 'Lunch', 5, null],
      ],
    });
    written['xl/worksheets/sheet1.xml'] = '${written['xl/worksheets/sheet1.xml']}'.replaceFirst(
      's="0"><v>12345<',
      's="0" t="d"><v>2030-03-01T00:00:00<',
    );
    expect(read(zip(written)), '2 2030-03-01 -5 | Lunch');
  });

  test('rows and cells without a place come after the one before', () {
    final file = parts({
      'S': [
        ['a', 1],
        ['b', 2],
      ],
    });
    file['xl/worksheets/sheet1.xml'] = '${file['xl/worksheets/sheet1.xml']}'.replaceAll(
      RegExp(' r="[A-Z]*[0-9]+"'),
      '',
    );
    expect(rowsOf(zip(file)), [
      [1, 'a', '1'],
      [2, 'b', '2'],
    ]);
    expect(rowsOf(zip(file, isPacked: false)), hasLength(2));
  });

  group('Saxo’s file with two sheets', () {
    const rows = [
      '2030-03-04 50 | DEPOSIT (0000000) Invented',
      '2030-03-28 0.25 | Corporate Actions EXA:xnys',
      '2030-03-28 -60.5 | Shares EXA:xnys 1',
    ];
    List<String> described(StatementFile file) => [
      for (final line in describe(file))
        if (!line.contains('format-note')) line.replaceFirst(RegExp(r'^\d+ (?=2030)'), ''),
    ];

    test('is read with the balances of the first', () {
      final file = read(saxo());
      expect(file.format, 'saxo.cash.v2');
      expect(described(file).first, 'Saxo Assets:Saxo 11111222222 USD addsUp');
      expect(described(file).where((line) => line.startsWith('2030')), rows);
      expect(file.problems.single.message, contains('The report of your trades'));
    });

    test('that doesn’t add up says how much is missing', () {
      for (final (file, missing) in [
        (saxo(opening: -0.25), '0.25'),
        (saxo(closing: -9.8), '0.45'),
      ]) {
        final read = describe(readStatement('x.xlsx', file, builtInFormats()));
        expect(read.first, endsWith('doesNotAddUp missing $missing'));
      }
      expect(describe(read(saxo(change: 'much'))).join('\n'), contains('unreadable-row'));
      expect(describe(read(saxo(opening: 'n/a'))).join('\n'), contains('balance-not-found'));
    });

    test('is refused if it is laid out in another way', () {
      expect(
        () => read(saxo(first: 'Summary')),
        throwsA(
          isA<NotRecognised>().having(
            (e) => e.reasons.single,
            'reason',
            contains('rows in more than one sheet: “Summary”, “Transactions”'),
          ),
        ),
      );
    });
  });

  test('rows in more than one sheet are never ignored', () {
    final rows = [
      ['a', 1],
    ];
    expect(rowsOf(zip(parts({'Info': [], 'März': rows}))), [
      [1, 'a', '1'],
    ]);
    final csv = [
      ['Date', 'Details', 'Out', 'In'],
      ['2030-03-01', 'Lunch', 5, null],
    ];
    for (final rows in [rows, csv]) {
      expect(
        () => readStatement('x', zip(parts({'2029': rows, '2030': rows, '2031': rows})), [
          Format.parse(testFormat()),
        ]),
        throwsA(
          isA<NotRecognised>().having(
            (e) => e.reasons.single,
            'reason',
            contains('has rows in more than one sheet: “2029”, “2030”, “2031”.'),
          ),
        ),
      );
    }
  });

  group('a damaged or hostile file', () {
    final rows = [
      ['Date', 'Details', 'Sum'],
      for (var i = 0; i < 30; i++)
        [DateTime.utc(2030, 3, i + 1), 'Shop $i', Shown(i * 1.5, '0.00')],
    ];
    final files = parts({'Sheet1': rows}), whole = xlsx(rows);

    /// The file with one part changed, or without it.
    Uint8List having(String name, Object? part) => zip(
      {...files}
        ..remove(name)
        ..addAll({name: ?part}),
    );
    String text(String name) => files[name]! as String;
    const sheet = 'xl/worksheets/sheet1.xml';

    test('that is cut off anywhere is refused', () {
      expect(rowsOf(whole), hasLength(31));
      for (var end = 4; end < whole.length; end++) {
        expect(tryRows(Uint8List.sublistView(whole, 0, end)), isA<CantOpen>(), reason: '$end');
      }
    });

    test('with any byte wrong is refused, or read the same', () {
      final same = jsonEncode(rowsOf(whole));
      final random = Random(5);
      for (var i = 0; i < 3000; i++) {
        final wrong = Uint8List.fromList(whole);
        wrong[random.nextInt(wrong.length)] ^= 1 + random.nextInt(255);
        expect(tryRows(wrong), anyOf(isA<CantOpen>(), same));
      }
    });

    test('with a part missing or cut short', () {
      for (final name in ['xl/sharedStrings.xml', 'xl/styles.xml', sheet, 'xl/workbook.xml']) {
        expect(() => openFile(having(name, null)), throwsA(isA<CantOpen>()), reason: name);
        final cut = text(name).substring(0, text(name).length ~/ 2);
        expect(() => openFile(having(name, cut)), isDamaged, reason: name);
      }
    });

    test('with tags that don’t close in order', () {
      final crossed = text(sheet).replaceFirst('</c></row>', '</row></c>');
      expect(() => openFile(having(sheet, crossed)), isDamaged);
    });

    test('with cells that can’t be', () {
      for (final (from, to) in [
        ('r="B2"', 'r="B3"'),
        ('r="B2"', 'r="A2"'),
        ('<row r="2">', '<row r="0">'),
        ('<row r="2">', '<row r="99999999">'),
        ('t="s"><v>5<', 't="s"><v>999<'),
        ('t="s"><v>5<', 't="z"><v>5<'),
        ('s="1"', 's="77"'),
      ]) {
        expect(text(sheet), contains(from));
        expect(
          () => openFile(having(sheet, text(sheet).replaceFirst(from, to))),
          isDamaged,
          reason: to,
        );
      }
    });

    test('that unpacks to far more than it is', () {
      final bomb = having(
        'xl/sharedStrings.xml',
        '${text('xl/sharedStrings.xml')}${' ' * (65 << 20)}',
      );
      expect(bomb.length, lessThan(100 << 10));
      expect(() => openFile(bomb), cantOpen('far more in it than a bank’s file would'));
      // What it says about its own size isn't believed.
      final lies = zip({...files, sheet: '${text(sheet)}${' ' * 1000}'}, sizes: {sheet: 10});
      expect(() => openFile(lies), isDamaged);
    });

    test('with cells far to the right or a text in very many cells', () {
      final wide = text(sheet).replaceFirst('</row>', '<c r="ZZZ1"><v>1</v></c></row>');
      expect(() => openFile(having(sheet, wide)), cantOpen('far more in it'));
    });

    test('with a DOCTYPE or an entity of its own', () {
      final body = text(sheet).substring(text(sheet).indexOf('<worksheet'));
      for (final entity in [
        '<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;">',
        '<!ENTITY b SYSTEM "file:///etc/hosts">',
      ]) {
        final file = '<!DOCTYPE x [$entity]>${body.replaceFirst('<v>1<', '<v>&b;<')}';
        expect(() => openFile(having(sheet, file)), isDamaged);
      }
      expect(() => openFile(having(sheet, body.replaceFirst('<v>', '<v>&b;'))), isDamaged);
    });

    test('with a part in another file or on a website', () {
      const name = 'xl/_rels/workbook.xml.rels';
      for (final target in ['https://example.com/s.xml', 'file:///etc/hosts']) {
        final file = having(
          name,
          links({'rId1': ('worksheet', target)}, mode: ' TargetMode="External"'),
        );
        expect(() => openFile(file), cantOpen('is in another file, so not all of it can be read'));
      }
      // A path can't leave the ZIP file either.
      final outside = having(name, links({'rId1': ('worksheet', '../../../../etc/hosts')}));
      expect(() => openFile(outside), isDamaged);
    });

    test('with formulas that were never worked out', () {
      final file = text(sheet).replaceFirst('</row>', '<c r="D1"><f>SUM(C2:C31)</f></c></row>');
      expect(() => openFile(having(sheet, file)), cantOpen('formulas without what they come to'));
    });

    test('of a kind that isn’t XML, or that isn’t Excel at all', () {
      expect(
        () => openFile(having('xl/workbook.bin', 'x')),
        cantOpen('of a kind that can’t be read'),
      );
      expect(() => openFile(zip({'march.csv': 'a,b'})), cantOpen('This is a ZIP file. Unpack it'));
      // The words can be in it anyway.
      expect(() => openFile(zip({'xl/workbook.csv': 'a,b'})), cantOpen('This is a ZIP file.'));
    });
  });
}
