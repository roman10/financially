import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Why [bytes] can't be read.
List<String> reasons(Uint8List bytes, List<Format> formats, {String name = 'x.csv'}) {
  try {
    readStatement(name, bytes, formats);
  } on NotRecognised catch (e) {
    expect(e.name, name);
    return e.reasons;
  }
  fail('This file should not be recognised.');
}

void main() {
  final one = [Format.parse(testFormat())];
  List<String> why(String csv, {List<Format>? formats, String name = 'x.csv'}) =>
      reasons(bytesOf(csv), formats ?? one, name: name);

  test('a header can have other spaces and capitals', () {
    expect(readWith(testFormat(), 'DATE, details ,"O ut",In,,\n2030-03-01,Lunch,5,\n'), [
      'Test Bank Assets:Test  SGD noBalance',
      '2 2030-03-01 -5 | Lunch',
    ]);
  });

  test('none fits, and the header is shown', () {
    expect(why('Our Bank\n\nWhen,What,How much,Left\n01/02/2030,Lunch,5,10\n'), [
      'No format fits this file.',
      'Line 3 looks like its header, with these columns: “When”, “What”, “How much”, “Left”.',
      'No known format is close to it.',
    ]);
  });

  test('none fits, and another separator is pointed out', () {
    expect(why('When;What;How much\n01/02/2030;Lunch;5,20\n'), [
      'No format fits this file.',
      'Line 1 looks like its header, with these columns: “When”, “What”, “How much”.',
      'The columns seem to be separated by “;”.',
      'No known format is close to it.',
    ]);
  });

  test('none fits, and rows aren’t shown as if they were a header', () {
    expect(why('01/02/2030,Lunch with Example Person,5\n'), [
      'No format fits this file.',
      'No line in it looks like a header. Its first line, line 1, has 3 columns.',
      'No known format is close to it.',
    ]);
  });

  test('close to a known header, with what differs', () {
    expect(why('Bank\nDate,Details,Out,Into,Notes\n'), [
      'No format fits this file.',
      'Line 2 has these columns: “Date”, “Details”, “Out”, “Into”, “Notes”.',
      'That is close to format test, but “In” is missing and “Into”, “Notes” are new.',
    ]);
    expect(why('Date,Details,In,Out\n').last, contains('the columns are in another order'));
    expect(why('Date,Details,Out,In,Balance\n').last, endsWith('“Balance” is new.'));
  });

  test('the same header without the text above it', () {
    final formats = [Format.parse(testFormat(match: 'contains = "Test Bank"'))];
    expect(
      why('Date,Details,Out,In\n', formats: formats).last,
      'Format test has the same columns, but it also needs “Test Bank” above the table, and '
      'that isn’t there.',
    );
    expect(
      readStatement('x.csv', bytesOf('Test Bank Ltd\nDate,Details,Out,In\n'), formats).format,
      'test',
    );
  });

  test('more columns only where the format allows them', () {
    final csv = 'Date,Details,Out,In,Notes\n2030-03-01,Lunch,5,,yum\n';
    expect(why(csv).last, contains('“Notes” is new'));
    expect(readWith(testFormat(match: 'more_columns = true'), csv).last, '2 2030-03-01 -5 | Lunch');
  });

  test('more than one fits', () {
    final formats = [Format.parse(testFormat(id: 'a')), Format.parse(testFormat(id: 'b'))];
    expect(why('Date,Details,Out,In\n', formats: formats), [
      'More than one format fits this file: a, b.',
      'To use a format of your own in place of a built-in one, give it the same id.',
    ]);
  });

  test('files that aren’t CSV, or have nothing in them', () {
    expect(reasons(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0, 0]), one), [
      'This isn’t a CSV, Excel or PDF file.',
    ]);
    expect(why(''), ['The file is empty.']);
    expect(why(' \n,,"",\n'), ['The file is empty.']);
  });

  test('without a header, most rows must have the shape', () {
    final citi = File('test/fixtures/sg.citi.card.csv').readAsStringSync();
    final file = readStatement('x.csv', bytesOf('$citi${citi * 3}odd line\n'), builtInFormats());
    expect(file.format, 'sg.citi.card');
    expect(file.problems, hasLength(1));
    expect(why('${citi}odd line\n', formats: builtInFormats()).first, 'No format fits this file.');
  });

  test('two kinds of file with the same header are told apart by a line above it', () {
    final formats = [
      Format.parse(testFormat(id: 'day', match: r"contains = 'As at:,\d+(,|$)'")),
      Format.parse(testFormat(id: 'days', match: r"contains = 'As at:,\d+ to '")),
    ];
    String format(String above) =>
        readStatement('x.csv', bytesOf('$above\nDate,Details,Out,In\n'), formats).format;
    expect(format('As at:,5'), 'day');
    expect(format('As at:,5 to 9'), 'days');
  });

  test('a fact above the table that isn’t there', () {
    final formats = [Format.parse(testFormat(find: r"account = 'Account:,(\d+)'"))];
    expect(why('Account:,\nDate,Details,Out,In\n', formats: formats), [
      'This file fits format test, but its account number isn’t where the format looks for it.',
    ]);
  });

  test('a currency that is only in the name of the file', () {
    final formats = [Format.parse(testFormat(top: 'currency_in_name = ["SGD", "USD"]'))];
    final csv = bytesOf('Date,Details,Out,In\n2030-03-01,Lunch,5,\n');
    String currency(String name) => readStatement(name, csv, formats).statements.single.currency;
    expect(currency('Statement_usd_2030.csv'), 'USD');
    expect(currency('SGD.csv'), 'SGD');
    expect(currency('usd/sgd.csv'), 'SGD');
    // The name that a person is told to use has to work.
    for (final (name, better) in [
      ('x.csv', 'x.SGD.csv'),
      ('usdollar (1).csv', 'usdollar (1).SGD.csv'),
      ('usd/x.csv', 'x.SGD.csv'),
      (r'usd\x.csv', 'x.SGD.csv'),
    ]) {
      expect(reasons(csv, formats, name: name), [
        'Files from Test Bank don’t say which currency they are in, so the name of the file has to.',
        'If the amounts in it are in SGD, rename it to “$better” and try again.',
        'If not, put the right one in place of SGD: USD.',
      ]);
      expect(currency(better), 'SGD');
    }
    expect(reasons(csv, formats, name: 'sgd-usd.csv'), [
      'The name of this file has more than one currency in it: SGD, USD.',
      'Leave only the one that the amounts in it are in, and try again.',
    ]);
  });
}
