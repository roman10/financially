import 'dart:convert';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/src/reports/flows.dart';
import 'package:views/views.dart';

/// Airwallex has one statement for each currency, under one account number. Money that was changed is a
/// row in both, and each names what the other one has.
void main() {
  Decimal d(String text) => Decimal.parse(text);

  StatementFile file(String currency, String amount, String text, AmountValue? foreign) =>
      StatementFile(
        name: '$currency.pdf',
        bytes: utf8.encode('$currency ${foreign == null}'),
        format: 'airwallex.statement',
        statements: [
          Statement(
            account: const BankAccount(
              bank: 'Airwallex',
              number: '1234567890',
              ledgerAccount: 'Assets:Airwallex',
            ),
            currency: currency,
            proof: Proof.noBalance,
            rows: [
              StatementRow(
                line: 2,
                day: Day(2030, 3, 4),
                amount: d(amount),
                text: text,
                foreign: foreign,
              ),
            ],
          ),
        ],
      );
  List<StatementFile> both({required bool areNamed}) => [
    file(
      'USD',
      '-100.00',
      'Conversion Buy SGD 130.00 1 USD = 1.300000 SGD',
      areNamed ? AmountValue(d('-130.00'), 'SGD') : null,
    ),
    file(
      'SGD',
      '130.00',
      'Conversion Sell USD 100.00 1 USD = 1.300000 SGD',
      areNamed ? AmountValue(d('100.00'), 'USD') : null,
    ),
  ];
  Ledger holding(List<StatementFile> files) {
    final ledger = Ledger.inMemory()..importStatements(files);
    addTearDown(ledger.close);
    return ledger;
  }

  test('is asked about twice if nothing says that the two belong together', () {
    final ledger = holding(both(areNamed: false));
    expect(ledger.transfers, isEmpty);
    expect(ledger.questions, hasLength(2));
  });

  test('is one transfer, and neither income nor spending', () {
    final ledger = holding(both(areNamed: true));
    expect(ledger.transfers.single.reason, MatchReason.amount);
    expect(ledger.questions, isEmpty);
    final sums = Flows.of(LedgerNow(ledger), const Everyone()).sumsIn(Month(2030, 3));
    expect((sums.cameIn, sums.wentOut), (Decimal.zero, Decimal.zero));
  });
}
