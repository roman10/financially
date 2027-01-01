import 'dart:io';

import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Rows about money that stays with the same owner.
void main() {
  test('are what a payment service pays out, puts back and gets, but not its fees', () {
    final bytes = File('test/fixtures/stripe.balance.csv').readAsBytesSync();
    final file = readStatement('stripe.csv', bytes, builtInFormats());
    final rows = [for (final statement in file.statements) ...statement.rows];
    expect(
      [
        for (final row in rows)
          if (row.isOwnMoney) '${row.amount} ${row.text}',
      ],
      ['-60.00 Payout to your bank', '60.00 Payout that failed', '-40.00 Payout to your bank'],
    );
  });

  test('are found by any pattern, wherever it says so', () {
    final format = Format.parse(
      testFormat(
        columns: 'amount = "In"',
        tables: "[own_money]\nrows = ['Withdrawal,', 'Top-up,']",
      ),
    );
    expect(format.ownMoney, hasLength(2));
  });
}
