import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/ledger.dart';

const home = 'Assets:Property:Kite-Lodge', later = 'Liabilities:Property:Kite-Lodge';
const loan = 'Liabilities:Wren:Loan:0000';

/// A ledger with a home that is being built, for 800,000 of which half isn't due yet, and with a loan
/// that rose in November. Nobody has said what the loan is for.
Ledger ledgerWithHome() {
  final folder = Directory.systemTemp.createTempSync('debts');
  addTearDown(() => folder.deleteSync(recursive: true));
  final file = File('${folder.path}/a.beancount')
    ..writeAsStringSync('''
2030-09-01 open Equity:Opening
2030-09-01 open Assets:Cash
2030-09-01 open $home
  name: "Kite Lodge"
2030-09-01 open $later
  pays-for: $home
  not-due: TRUE
2030-09-01 commodity KITE-LODGE
  name: "Kite Lodge"
  type: "property"
2030-09-01 * "What there was"
  Assets:Cash  410000.00 SGD
  Equity:Opening
2030-09-02 * "Bought from the plan"
  $home  1 KITE-LODGE {800000.00 SGD}
  $later  -400000.00 SGD
  Assets:Cash  -400000.00 SGD
2030-11-30 price KITE-LODGE 820000 SGD
''');
  return Ledger.inMemory()
    ..importBeancount(file.path)
    ..importStatements([
      _owedAfter('2030-09-30', '5000.00'),
      _owedAfter('2030-10-31', '5008.49'),
      _owedAfter('2030-11-30', '45051.25'),
    ]);
}

StatementFile _owedAfter(String day, String owed) => StatementFile(
  name: 'wren $day.pdf',
  bytes: utf8.encode('Wren $day $owed'),
  format: 'test',
  statements: [
    Statement(
      account: const BankAccount(
        bank: 'Wren',
        number: '580011110000',
        ledgerAccount: 'Liabilities:Wren:Loan',
      ),
      currency: 'SGD',
      proof: Proof.unproven,
      rows: const [],
      stated: [StatedBalance(Day.parse(day).addDays(1), -Decimal.parse(owed))],
      isLoan: true,
    ),
  ],
);
