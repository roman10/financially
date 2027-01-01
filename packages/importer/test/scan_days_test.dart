import 'package:importer/src/format.dart';
import 'package:importer/src/recognise.dart';
import 'package:importer/src/rows.dart';
import 'package:importer/src/scan_days.dart';
import 'package:test/test.dart';

import 'package:importer/importer.dart' show builtInFormats;

final Format _format = builtInFormats().singleWhere((one) => one.id == 'sg.uob.loan.statement');

/// The days after [withDaysBetween], on two pages.
List<String> _after(List<String> first, List<String> second, {String account = '700-0001234'}) {
  Part part(String number, List<String> days, int line) => Part(
    [
      Row(['ACCOUNT NO.', ': $number'], line),
    ],
    const Row(['Date', 'Description', 'Debit', 'Credit', 'Outstanding Balance'], 0),
    [
      for (final (i, day) in days.indexed) Row([day, 'KITE', '1.00', '', '1.00DR'], line + i + 1),
    ],
  );
  final file = Recognised(_format, [part('700-0001234', first, 1), part(account, second, 100)]);
  return [for (final row in withDaysBetween(file).$1.table) row[0]];
}

void main() {
  test('a day that isn’t clear is worked out if only one is possible', () {
    expect(_after(['9NOV30', '�NOV30', '9NOV30'], ['9NOV30']), [
      '9NOV30',
      '9NOV30',
      '9NOV30',
      '9NOV30',
    ]);
    // The next one is on the next page.
    expect(_after(['29JUN30', '3JU�30'], ['4JUL30']), ['29JUN30', '3JUL30', '4JUL30']);
  });

  test('a day that isn’t clear stays so', () {
    for (final (first, second) in [
      // Several are possible.
      (['3NOV30', '�NOV30'], ['9NOV30']),
      // There is no row on one side.
      (['�NOV30'], ['1NOV30']),
      (['9NOV30'], ['�NOV30']),
      // The rows aren't in order.
      (['9NOV30', '�NOV30', '9NOV30'], ['8NOV30']),
      // None is possible.
      (['9NOV30', '�DEC30'], ['9NOV30']),
    ]) {
      expect(_after(first, second), [...first, ...second]);
    }
    expect(_after(['9NOV30', '�NOV30'], ['9NOV30'], account: '700-0005678'), contains('�NOV30'));
  });

  test('the likeliest day is used if several are possible, and has to be checked', () {
    (String, int) after(String likely) {
      Row row(String day, int line, [List<String>? likely]) =>
          Row([day, 'KITE', '1.00', '', '1.00DR'], line, line, const [], likely);
      final file = Recognised(_format, [
        Part(const [], null, [
          row('3NOV30', 1),
          row('�NOV30', 2, [likely, 'KITE', '1.00', '', '1.00DR']),
          row('9NOV30', 3),
        ]),
      ]);
      final (read, toCheck) = withDaysBetween(file);
      return (read.table.elementAt(1)[0], toCheck.length);
    }

    expect(after('5NOV30'), ('5NOV30', 1));
    // It isn't between the two.
    expect(after('1NOV30'), ('�NOV30', 0));
  });
}
