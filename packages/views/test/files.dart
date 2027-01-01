import 'dart:convert';

import 'package:ledger/ledger.dart';

/// An invented file of a bank, with a day in 2030, an amount and a text for each row. Banks are
/// under `Assets:`, and cards under `Liabilities:`.
StatementFile bankFile(
  String bank,
  String number,
  List<(String day, String amount, String text)> rows, {
  String currency = 'SGD',
  bool isCard = false,
}) => StatementFile(
  name: '$bank $number $currency.csv',
  bytes: utf8.encode('$bank $number $currency ${rows.length}'),
  format: 'test',
  statements: [
    Statement(
      account: BankAccount(
        bank: bank,
        number: number,
        ledgerAccount: isCard ? 'Liabilities:$bank:Card' : 'Assets:$bank',
      ),
      currency: currency,
      proof: Proof.noBalance,
      rows: [
        for (final (i, (day, amount, text)) in rows.indexed)
          StatementRow(
            line: i + 2,
            day: Day.parse('2030-$day'),
            amount: Decimal.parse(amount),
            text: text,
          ),
      ],
    ),
  ],
);

/// An invented file of a broker that only shows trades: a day in 2030, a code, how many and the
/// price of one.
StatementFile tradesFile(
  String broker,
  List<(String day, String code, String units, String price)> trades, {
  String currency = 'USD',
}) => StatementFile(
  name: '$broker.csv',
  bytes: utf8.encode('$broker $currency ${trades.length}'),
  format: 'test',
  statements: [
    Statement(
      account: BankAccount(
        bank: broker,
        number: '',
        ledgerAccount: 'Assets:${broker.replaceAll(' ', '')}',
      ),
      currency: currency,
      proof: Proof.noBalance,
      rows: [
        for (final (i, (day, code, units, price)) in trades.indexed)
          StatementRow(
            line: i + 2,
            day: Day.parse('2030-$day'),
            amount: null,
            text: 'Release',
            trade: Trade(
              commodity: code,
              quantity: Decimal.parse(units),
              price: Decimal.parse(price),
            ),
          ),
      ],
    ),
  ],
);

/// An invented statement of a bank in 2030: what was owed for a loan at the end of [day], and what
/// was paid for it from an account, on a day each.
StatementFile loanFile(
  String day,
  String owed, {
  List<(String day, String amount)> paid = const [],
}) {
  const number = '580011110000';
  final end = Day.parse('2030-$day');
  return StatementFile(
    name: 'wren $day.pdf',
    bytes: utf8.encode('Wren $day $owed'),
    format: 'test',
    statements: [
      if (paid.isNotEmpty)
        Statement(
          account: const BankAccount(
            bank: 'Wren',
            number: '700004321',
            ledgerAccount: 'Assets:Wren',
          ),
          currency: 'SGD',
          proof: Proof.addsUp,
          rows: [
            for (final (i, (day, amount)) in paid.indexed)
              StatementRow(
                line: i + 2,
                day: Day.parse('2030-$day'),
                amount: -Decimal.parse(amount),
                text: 'LOAN PAYMENT $number',
              ),
          ],
        ),
      Statement(
        account: const BankAccount(
          bank: 'Wren',
          number: number,
          ledgerAccount: 'Liabilities:Wren:Loan',
        ),
        currency: 'SGD',
        proof: Proof.unproven,
        rows: const [],
        stated: [StatedBalance(end.addDays(1), -Decimal.parse(owed))],
        isLoan: true,
      ),
    ],
  );
}
