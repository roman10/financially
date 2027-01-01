/// Old Excel files: that they are read like a CSV with the same rows, and that a damaged one never
/// looks whole.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:importer/src/csv.dart';
import 'package:importer/src/open.dart';
import 'package:importer/src/rows.dart';
import 'package:importer/src/values.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'xls_writer.dart';
import 'xlsx_writer.dart' show xlsx;

/// The number and the cells of each row.
List<List<Object>> rowsOf(Uint8List file) => [
  for (final row in openFile(file).withoutFormat.$1) [row.line, ...row.cells],
];

/// What one cell is read as.
String cell(Object? it, {bool from1904 = false}) =>
    rowsOf(
          xls([
            [it, 'x'],
          ], from1904: from1904),
        ).single[1]
        as String;

/// The rows, or why there are none. Nothing else may happen.
Object tryRows(Uint8List file) {
  try {
    return jsonEncode(rowsOf(file));
  } on CantOpen catch (e) {
    return e;
  }
}

Matcher cantOpen(String why) =>
    throwsA(isA<CantOpen>().having((e) => e.reason, 'reason', contains(why)));
final isDamaged = cantOpen('damaged or only a part of it is here, so download it again');

void main() {
  group('the invented file of each format is read the same as Excel', () {
    // A row has its place in the sheet instead of the lines it's on.
    List<String> read(String name, Uint8List bytes) => [
      for (final line in describe(readStatement(name, bytes, builtInFormats())))
        line.replaceFirst(RegExp(r'^(line )?\d+(-\d+)? '), ''),
    ];
    for (final file in Directory('test/fixtures').listSync().cast<File>()) {
      final name = file.uri.pathSegments.last, bytes = file.readAsBytesSync();
      final rows = readCsv(decodeText(bytes)!);
      final format = builtInFormats().singleWhere(
        (f) => f.id == readStatement(name, bytes, builtInFormats()).format,
      );

      test('$name, with all of it as text', () {
        for (final write in [xls, xlsx]) {
          final sheet = write([for (final row in rows) row.cells]);
          expect(read(name, sheet), read(name, bytes));
        }
      });

      test('$name, with numbers and days', () {
        Object typed(String text) {
          final number = parseNumber(text), day = format.read.day.parse(text);
          if (day != null) return DateTime.parse('${day.iso}T00:00:00Z');
          // The number of an account or a trade can start with zeros.
          if (number == null || text.startsWith(RegExp('0[0-9]'))) return text;
          final cents = number.scale == 0 ? '' : '.${'0' * number.scale}';
          return Shown(double.parse('$number'), '#,##0$cents;[Red]-#,##0$cents');
        }

        final cells = [
          for (final row in rows) [for (final text in row.cells) typed(text)],
        ];
        expect(cells.expand((row) => row).whereType<DateTime>(), isNotEmpty);
        expect(cells.expand((row) => row).whereType<Shown>(), isNotEmpty);
        for (final write in [xls, xlsx]) {
          expect(read(name, write(cells)), read(name, bytes));
        }
      });
    }
  });

  test('every kind of cell', () {
    final kinds = {
      ' shared ': 'shared',
      const Rich('with fonts'): 'with fonts',
      const Plain('Café 中文'): 'Café 中文',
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
      // Whole, whole in hundredths, half of a double, and that in hundredths.
      const Short(-7 << 2 | 2): '-7',
      const Short(123456 << 2 | 3): '1234.56',
      const Short(0x3ff80000): '1.5',
      const Short(0x3ff80001): '0.015',
    };
    kinds.forEach((it, text) => expect(cell(it), text));
    // All of them at once, below two empty rows. The last four share a record.
    expect(
      rowsOf(
        xls([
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

  test('all rows are equally long, and empty ones are left out', () {
    expect(
      rowsOf(
        xls([
          ['a'],
          [],
          ['b', null, 'c'],
        ]),
      ),
      [
        [1, 'a', '', ''],
        [3, 'b', '', 'c'],
      ],
    );
    expect(() => readStatement('x.xls', xls([]), builtInFormats()), throwsA(isA<NotRecognised>()));
  });

  group('a number', () {
    test('is what Excel shows for money', () {
      const cases = [
        (0.1 + 0.2, '0.00', '0.30'), (0.1 + 0.2, 'General', '0.3'), //
        (1234.5, 4, '1234.50'), (-1234.5, '#,##0.00_);(#,##0.00)', '-1234.50'), //
        (1.005, '0.00', '1.01'), (-2.675, '0.00', '-2.68'), (8.299999999999999, 2, '8.30'), //
        // Cents that the format hides aren't lost.
        (12.34, '0', '12.34'), (12.34, '#,##0.0', '12.34'), //
        (0, '0.00;-0.00;-', ''), (0, 'General', '0'), (-0.0, '0.00', '0.00'), //
        (42, '000000', '000042'), (1111222233334444, '0', '1111222233334444'), //
        (20, r'0.00" DR"', '20.00 DR'), (20, r'[$S$-4809]#,##0.00', r'S$ 20.00'), //
        (20, r'"$"#,##0.00', '20.00'), (0.25, 20, '06:00'), //
      ];
      for (final (value, format, text) in cases) {
        expect(cell(Shown(value, format)), text, reason: '$value as $format');
      }
    });

    test('of cents is always exact', () {
      final random = Random(1);
      for (var i = 0; i < 20000; i++) {
        final cents =
            random.nextInt(1 << 32) * (random.nextBool() ? 1 : -1) ~/ pow(10, random.nextInt(9));
        // Added up from others, so that it's a little off.
        final part = random.nextInt(100000) / 100, value = cents / 100 - part + part;
        final sheet = xls([
          [Shown(value, '#,##0.00'), Shown(cents / 100, 'General')],
        ]);
        final [_, shown as String, plain as String] = rowsOf(sheet).single;
        final exact = Decimal(BigInt.from(cents), 2);
        expect(shown, '$exact');
        expect(parseNumber(plain), exact);
      }
    });

    test('is written with a comma if the format expects that', () {
      final format = testFormat(read: 'decimal_comma = true');
      final file = xls([
        ['Date', 'Details', 'Out', 'In'],
        ['2030-03-01', 'A 1.234', const Shown(1.234, 'General'), null],
        ['2030-03-02', 'B', '1.234,50', null],
      ]);
      expect(describe(readStatement('x.xls', file, [Format.parse(format)])).skip(1), [
        '2 2030-03-01 -1.234 | A 1.234',
        '3 2030-03-02 -1234.50 | B',
      ]);
    });
  });

  test('a day is counted from 1900 or 1904, and written as the format expects', () {
    String day(num value, Object format, {bool from1904 = false}) =>
        cell(Shown(value, format), from1904: from1904);
    for (final format in [14, 'dd/mm/yyyy', r'[$-409]d\-mmm\-yy;@', 'mmm d, yyyy h:mm AM/PM']) {
      expect(day(47543, format), '2030-03-01', reason: '$format');
      expect(day(47543.75 - 1462, format, from1904: true), '2030-03-01', reason: '$format');
    }
    // Excel has a day too many in 1900.
    expect([1, 59, 61].map((n) => day(n, 14)), ['1900-01-01', '1900-02-28', '1900-03-01']);
    expect([60, -1, 1e9].map((n) => day(n, 14)), ['60', '-1', '1000000000']);

    for (final pattern in ['%d/%m/%Y', '%m/%d/%y', '%d %b %Y', '%B %d, %Y', '%Y%m%d']) {
      final format = testFormat().replaceFirst('%Y-%m-%d', pattern);
      final file = xls([
        ['Date', 'Details', 'Out', 'In'],
        [DateTime.utc(2030, 9, 4), 'Lunch', 5, null],
      ]);
      expect(
        describe(readStatement('x.xls', file, [Format.parse(format)])).last,
        '2 2030-09-04 -5 | Lunch',
        reason: pattern,
      );
    }
  });

  test('shared text goes on in other records, with wide or narrow characters', () {
    final random = Random(2);
    String text() => [
      for (var i = random.nextInt(60); i > 0; i--)
        random.nextInt(8) == 0 ? '中文€😀'[random.nextInt(3)] : 'abc é'[random.nextInt(5)],
    ].join();
    for (var i = 0; i < 300; i++) {
      final rows = [
        for (var r = 0; r < 12; r++)
          [
            'row $r',
            for (var c = 0; c < 4; c++) random.nextInt(4) == 0 ? Rich('${text()}x') : text(),
          ],
      ];
      expect(
        [for (final row in rowsOf(xls(rows, longest: 20 + random.nextInt(80)))) row.skip(1)],
        [
          for (final row in rows)
            [for (final it in row) (it is Rich ? it.text : it as String).trim()],
        ],
      );
    }
  });

  group('the container', () {
    final rows = [
      for (var i = 0; i < 400; i++) ['Row $i', i],
    ];

    test('of a small file and of one that needs lists of its tables', () {
      final book = workbook({'Sheet1': rows});
      expect(book.length, greaterThan(4096));
      expect(rowsOf(container({'Workbook': book})), hasLength(400));
      // Beyond 7 MB there are more tables than the header has room for.
      final large = container({'Pictures': Uint8List(16 << 20), 'Workbook': book});
      expect(rowsOf(large).last, [400, 'Row 399', '399']);
      expect(
        rowsOf(
          xls([
            ['small'],
          ]),
        ),
        [
          [1, 'small'],
        ],
      );
    });

    test('of something else is named for what it is', () {
      final book = workbook({'Sheet1': rows});
      Uint8List only(String name) => container({name: Uint8List.fromList(List.filled(99, 1))});
      expect(() => openFile(only('WordDocument')), cantOpen('one from another Office app'));
      expect(() => openFile(only('Book')), cantOpen('of an older kind'));
      expect(() => openFile(only('EncryptedPackage')), cantOpen('protected with a password'));
      final locked = workbook({'Sheet1': rows}, global: record(0x2f, List.filled(54, 1)));
      expect(() => openFile(container({'Workbook': locked})), cantOpen('with a password'));
      final older = Uint8List.fromList(book)..[5] = 5;
      expect(() => openFile(container({'Workbook': older})), cantOpen('of an older kind'));
    });
  });

  test('a file that isn’t Excel is named for what it is, with what to do', () {
    final files = {
      'PK\x03\x04 xl/workbook.xml': 'damaged or only a part of it is here',
      'PK\x03\x04 march.csv': 'This is a ZIP file. Unpack it',
      '\ufeff\n <HTML><table>': 'This is a web page and not a CSV or Excel file',
      '<?xml version="1.0"?><Workbook>': 'This is a web page',
      'MIME-Version: 1.0\n': 'This is a web page',
      '\x09\x08\x08\x00\x00\x05\x05\x00': 'of an older kind',
      '\x00\x01\x02': 'This isn’t a CSV, Excel or PDF file.',
    };
    files.forEach((start, why) {
      expect(() => openFile(bytesOf(start)), cantOpen(why), reason: start);
    });
    // The name doesn't matter.
    final csv = 'Date,Details,Out,In\n2030-03-01,Lunch,5,\n';
    expect(readWith(testFormat(), csv, name: 'x.xls').last, '2 2030-03-01 -5 | Lunch');
  });

  test('rows in more than one sheet are never ignored', () {
    Uint8List file(Map<String, List<List<Object?>>> sheets) =>
        container({'Workbook': workbook(sheets)});
    final rows = [
      ['a', 1],
    ];
    expect(
      rowsOf(
        file({
          'Info': [],
          'März': rows,
          'Sheet3': [
            [null],
          ],
        }),
      ),
      [
        [1, 'a', '1'],
      ],
    );
    expect(
      () => readStatement('x', file({'2029': rows, 'Empty': [], '2030': rows}), builtInFormats()),
      throwsA(
        isA<NotRecognised>().having(
          (e) => e.reasons.single,
          'reason',
          contains('has rows in more than one sheet: “2029”, “2030”. Save each one as CSV'),
        ),
      ),
    );
  });

  group('a damaged file', () {
    final rows = [
      ['Date', 'Details', 'Sum'],
      for (var i = 0; i < 30; i++)
        [DateTime.utc(2030, 3, i + 1), 'Shop $i', Shown(i * 1.5, '0.00')],
    ];
    final small = xls(rows), whole = tryRows(small);
    // As a stream of its own, with other sectors than a small one.
    final book = workbook({'Sheet1': rows}, inSheets: record(0xec, List.filled(4000, 0)));
    final large = container({'Workbook': book});

    test('that is cut off anywhere is never read in part', () {
      expect(whole, isA<String>());
      expect(tryRows(large), whole);
      for (final file in [small, large]) {
        for (var end = 8; end < file.length; end += 7) {
          final cut = Uint8List.sublistView(file, 0, end);
          expect(tryRows(cut), anyOf(isA<CantOpen>(), whole), reason: '$end');
        }
      }
      expect(() => openFile(Uint8List.sublistView(large, 0, large.length ~/ 2)), isDamaged);
      // Also if the stream is shorter than its records say.
      for (var end = 1; end < book.length; end += 7) {
        final file = container({'Workbook': Uint8List.sublistView(book, 0, end)});
        expect(tryRows(file), isA<CantOpen>(), reason: '$end');
      }
    });

    test('with any number in it wrong ends in words', () {
      const values = [0, 1, 2, 3, 0x7fffffff, 0xfffffffe, 0xffffffff];
      for (final file in [small, large]) {
        // Chains that go round in a circle, counts of billions, and places outside the file.
        final sectors = 512 + (book.length / 512).ceil() * 512;
        for (var at = 24; at + 4 <= file.length; at += 4) {
          for (final value in values) {
            final wrong = Uint8List.fromList(file);
            ByteData.sublistView(wrong).setUint32(at, value, Endian.little);
            final read = tryRows(wrong);
            // What isn't about the cells themselves can't change what they hold.
            if (file == large && (at < 512 || at >= sectors)) {
              expect(read, anyOf(isA<CantOpen>(), whole), reason: '$value at $at');
            }
          }
        }
      }
    });

    test('at random places ends in words', () {
      final random = Random(3);
      for (var i = 0; i < 20000; i++) {
        final wrong = Uint8List.fromList(small);
        for (var n = 1 + random.nextInt(8); n > 0; n--) {
          wrong[random.nextInt(wrong.length)] = random.nextInt(256);
        }
        tryRows(wrong);
      }
    });

    test('with a chain of sectors in a circle', () {
      final table = ByteData.sublistView(large).getUint32(76, Endian.little);
      final circle = Uint8List.fromList(large), start = (table + 1) * 512;
      // Each sector is stored after the one that follows it, so 2 leads to 1.
      ByteData.sublistView(circle).setUint32(start + 4, 2, Endian.little);
      expect(() => openFile(circle), isDamaged);
    });

    test('with zeros where a part of it was lost', () {
      final lost = Uint8List.fromList(book)..fillRange(book.length ~/ 3, book.length ~/ 2, 0);
      expect(() => openFile(container({'Workbook': lost})), isDamaged);
    });

    test('with two values for one cell, or text that isn’t there', () {
      List<int> text(int number) => record(0xfd, [0, 0, 0, 0, 0, 0, number, 0, 0, 0]);
      // A formula that came to a text, which should be in the next record.
      final formula = record(0x06, [0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 0, 0]);
      for (final (extra, isFine) in [
        (text(0), true),
        (text(1), false),
        (text(9), false),
        (formula, false),
        // Zeros could be read as empty records.
        (List.filled(8, 0), false),
      ]) {
        final book = workbook({
          'Sheet1': [
            ['a', 'b'],
          ],
        }, inSheets: extra);
        expect(tryRows(container({'Workbook': book})), isFine ? isA<String>() : isA<CantOpen>());
      }
    });

    test('that repeats a long text in every cell doesn’t fill the memory', () {
      final text = 'long ' * 6000;
      final file = xls([
        for (var r = 0; r < 200; r++) [for (var c = 0; c < 200; c++) c == 0 && r == 0 ? text : 1],
      ]);
      expect(rowsOf(file), hasLength(200));
      final bomb = workbook(
        {
          'Sheet1': [
            [text],
          ],
        },
        inSheets: [
          for (var r = 1; r < 3000; r++)
            ...record(0xfd, [r & 0xff, r >> 8, 0, 0, 0, 0, 0, 0, 0, 0]),
        ],
      );
      expect(() => openFile(container({'Workbook': bomb})), cantOpen('far more in it'));
    });

    test('that names one sheet very often doesn’t take for ever', () {
      final book = workbook({'Sheet1': rows}), numbers = ByteData.sublistView(book);
      int length(int at) => 4 + numbers.getUint16(at + 2, Endian.little);
      // What names the sheet comes after the first records.
      var at = 0;
      while (numbers.getUint16(at, Endian.little) != 0x85) {
        at += length(at);
      }
      final end = at + length(at), start = numbers.getUint32(at + 4, Endian.little);
      numbers.setUint32(at + 4, start + 1999 * (end - at), Endian.little);
      final often = Uint8List.fromList([
        ...book.take(end),
        for (var i = 0; i < 1999; i++) ...book.getRange(at, end),
        ...book.skip(end),
      ]);
      expect(() => openFile(container({'Workbook': often})), isDamaged);
    });
  });
}
