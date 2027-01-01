import 'package:test/test.dart';

import 'helpers.dart';

/// A format whose amounts have the fee in them, except on lines about a refund.
final format = testFormat(
  header: '"Date", "Details", "Amount", "Fee", "Balance"',
  columns: 'amount = "Amount"\nbalance = "Balance"',
  tables: "[fee]\ncolumn = \"Fee\"\nunless = [',Refund']",
);

const header = 'Date,Details,Amount,Fee,Balance\n';

void main() {
  group('a fee that is part of an amount', () {
    test('is a row of its own, and the bank’s balances still prove the rows', () {
      const rows =
          '2030-03-02,Received,99.50,0.50,99.50\n'
          '2030-03-03,Coffee,-10.10,0.10,89.40\n'
          '2030-03-04,Coffee,-5.00,0.00,84.40\n'
          '2030-03-05,Refund of coffee,10.00,0.10,94.40\n';
      const read = [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-02: 0.00',
        'start of 2030-03-05: 84.40',
        '2 2030-03-02 100.00 | Received',
        '2 2030-03-02 -0.50 | Fee for: Received',
        '3 2030-03-03 -10.00 | Coffee',
        '3 2030-03-03 -0.10 | Fee for: Coffee',
        '4 2030-03-04 -5.00 | Coffee',
        '5 2030-03-05 10.00 | Refund of coffee',
      ];
      expect(readWith(format, '$header$rows'), read);
      // Newest first, the amount still comes before its fee.
      final reversed = '${rows.trim().split('\n').reversed.join('\n')}\n';
      String plain(String line) => line.replaceFirst(RegExp(r'^\d+ '), '');
      expect(readWith(format, '$header$reversed').map(plain), read.map(plain));
    });

    test('is found missing by the bank’s balances like any other money', () {
      const csv = '2030-03-02,Coffee,-10.10,0.10,89.90\n2030-03-03,Tea,-3.20,0.20,86.60\n';
      expect(readWith(format, '$header$csv').first, endsWith('doesNotAddUp missing -0.10'));
    });

    test('that is all of an amount stays one row', () {
      expect(readWith(format, '${header}2030-03-02,Account fee,-2.00,2.00,98.00\n').skip(1), [
        'start of 2030-03-02: 100.00',
        '2 2030-03-02 -2.00 | Account fee',
      ]);
    });

    test('that can’t be part of the amount is reported', () {
      for (final fee in ['10.11', '-0.10']) {
        expect(
          readWith(format, '${header}2030-03-02,Coffee,-10.10,$fee,89.90\n').last,
          'line 2 unreadable-row: This line has a fee that can’t be part of its amount.',
        );
      }
      expect(
        readWith(format, '${header}2030-03-02,Coffee,-10.10,free,89.90\n').last,
        'line 2 unreadable-row: “free” isn’t a number.',
      );
    });
  });

  group('a file that isn’t needed', () {
    final other = format.replaceFirst(
      'currency = "SGD"',
      'currency = "SGD"\nnot_needed = "See A."',
    );
    const row = '2030-03-02,Coffee,-10.10,,89.90\n';

    test('gives no rows, and says so', () {
      expect(readWith(other, '$header$row'), [
        'line null not-needed: See A. The 1 row here was left out.',
      ]);
    });

    test('still reports a line that isn’t understood', () {
      expect(readWith(other, '$header${row}Coffee,,,,\n'), [
        'line null not-needed: See A. The 1 row here was left out.',
        'line 3 unreadable-row: “Coffee” isn’t a day.',
      ]);
    });
  });
}
