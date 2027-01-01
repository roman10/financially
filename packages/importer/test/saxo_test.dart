/// The report of trades and the portfolio of Saxo, written here with invented rows. The account is that
/// of the CSV file in `fixtures/`.
library;

import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'pdf_portfolio_test.dart' show bytesFor, heldIn;
import 'pdf_test.dart' show changed;
import 'xls_writer.dart' show Shown;
import 'xlsx_writer.dart';

/// The columns of the first sheet. The one with the money has the currency in its name.
const _columns = [
  'Client ID', 'Trade Date', 'Value Date', 'Position ID', 'Trade ID', 'Corporate Action Id', //
  'Bk Record Id', 'Booking Id', 'Transaction Type', 'Event', 'Booked Amount (USD)', 'Currency',
  'Conversion Rate', 'Conversion\u00a0cost', 'Realized P/L', 'Total cost', 'Instrument',
  'Instrument Symbol', 'Instrument ISIN', 'Instrument currency', 'Type', 'Exchange Description',
  'Order ID', 'Adjusted Trade Date', 'Trade execution date', 'Trade Event Type', 'Trade Type',
  'Open/Close', 'Traded Quantity', 'Price', 'Traded Value', 'Spread cost', 'From Derivative',
  'Underlying asset type',
];

typedef Traded = (
  int day,
  String event,
  Object units,
  Object? money,
  String id,
  String isin,
  String name,
);

const bought = (1, 'Buy To Open', 10, -60.5, '7000000001', 'US0000000011', 'Example Kites Inc.');
const sold = (15, 'Sell To Close', -4, 30.25, '7000000002', 'US0000000011', 'Example Kites Inc.');
const rights = (
  20,
  'Transfer in To Open',
  3,
  null,
  '7000000003',
  'SG0000000022',
  'Kite R Assented',
);

/// The report of trades. Its newest row comes first, and its days are formatted by Excel.
Uint8List trades(
  List<Traded> all, {
  String sheet = 'Trades',
  String currency = 'USD',
  List<String> columns = _columns,
  List<String> accounts = const ['11111/222222'],
}) => zip(
  parts({
    sheet: [
      [for (final name in columns) name.replaceFirst('(USD)', '($currency)')],
      for (final (day, event, units, money, id, isin, name) in all.reversed)
        [
          for (final column in columns)
            switch (column) {
              'Trade Date' || 'Value Date' => Shown(
                DateTime.utc(2030, 3, day).difference(DateTime.utc(1899, 12, 30)).inDays,
                'dd-mmm-yyyy',
              ),
              'Trade ID' => id,
              'Transaction Type' => 'Trade',
              'Event' => event,
              'Booked Amount (USD)' => money,
              'Currency' => currency,
              'Instrument' => name,
              'Instrument ISIN' => isin,
              'Instrument currency' => 'HKD',
              'Traded Quantity' => units,
              'Price' => 47.5,
              _ => null,
            },
        ],
    ],
    'Bookings': [
      ['Account ID', 'Trade ID', 'Amount Type', 'Amount'],
      for (final account in accounts)
        for (final (_, _, _, money, id, _, _) in all) [account, id, 'Share Amount', money],
    ],
  }),
);

/// Two kinds of investments on two pages. The name of each goes on above and below its numbers.
const portfolio = [
  '''
Portfolio report
Everything you own
Page 1 of 3                   Account(s): 11111/222222       Generated at: 01-Apr-2030
''',
  '''
Holdings, USD
As of
31-Mar-2030
Summary
Product          Unrealized P/L   Market Value   % Market value weight
Stocks           -20.00           1,500.50       60.02 %
ETF              5.00             499.50         19.98 %
Cash             -                500.00         20.00 %
Total Accruals   -                0.00           0.00 %
Grand Total      -15.00           2,500.00       100.00
Stocks

~                         Instrument
~Instrument                            Quantity   Conversion Rate   Open price   Current price   % Price change   Unrealized P/L   Market Value   Market Value %
                         currency

~Example Kites Inc. - A
~                         HKD          6          0.16560           50.00        47.50           -5.00 %          -20.00           1,000.25       40.01 %
(ISIN: US0000000011)

Page 2 of 3                   Account(s): 11111/222222       Generated at: 01-Apr-2030
''',
  '''
~                         Instrument
~Instrument                            Quantity   Conversion Rate   Open price   Current price   % Price change   Unrealized P/L   Market Value   Market Value %
                         currency

~Kite Lines Ltd (ISIN:
~                         SGD          1,000      0.74000           0.70         0.68            -2.86 %          0.00             500.25         20.01 %
SG0000000022)

Total                    -            -          -                 -            -               -                -20.00           1,500.50       60.02 %
ETF

~                         Instrument
~Instrument                            Quantity   Conversion Rate   Open price   Current price   % Price change   Unrealized P/L   Market Value   Market Value %
                         currency

~Wind Index Fund
~                         USD          2.5        1.00000           198.00       199.80          0.91 %           5.00             499.50         19.98 %
(ISIN: IE0000000033)

Total                    -            -          -                 -            -               -                5.00             499.50         19.98 %
Cash
Account          Currency     Value       Market Value %
11111/222222     USD          500.00      20.00 %
Page 3 of 3                   Account(s): 11111/222222       Generated at: 01-Apr-2030
''',
];

StatementFile _read(Uint8List bytes) => readStatement('x', bytes, builtInFormats());

void main() {
  group('the report of trades', () {
    test('is read with units, money and names, and the account from the other sheet', () {
      final file = _read(trades([bought, sold]));
      expect(file.format, 'saxo.trades');
      expect(describe(file), [
        'Saxo Assets:Saxo 11111222222 USD noBalance',
        '3 2030-03-01 -60.5 [10 US0000000011] #7000000001 | Example Kites Inc.',
        '2 2030-03-15 30.25 [-4 US0000000011] #7000000002 | Example Kites Inc.',
      ]);
      final trade = file.statements.single.rows.first.trade!;
      expect((trade.name, trade.isPaidHere), ('Example Kites Inc.', true));
    });

    test('can be of an account in another currency', () {
      expect(describe(_read(trades([bought], currency: 'SGD'))).first, contains(' SGD '));
    });

    test('leaves out units that moved without money, and says so once', () {
      final file = _read(trades([bought, rights, rights, sold]));
      expect(file.statements.single.rows, hasLength(2));
      expect(file.problems.map((problem) => '${problem.code} ${problem.message}'), [
        'units-moved 2 rows are about units that came or went without money, such as in a rights '
            'issue or a merger, so they were left out. Check how many units there are now, and add '
            'what is missing yourself. This is about Kite R Assented.',
      ]);
      expect(
        _read(trades([rights, bought])).problems.single.message,
        startsWith('One row is about units that came or went without money'),
      );
    });

    test('reports what it doesn’t know', () {
      const other = (3, 'Exercised', 1, -5, '7000000004', 'US0000000011', 'Example Kites Inc.');
      expect(_read(trades([bought, other])).problems.single.code, 'unreadable-row');
    });

    test('is refused if it is about two accounts, or laid out in another way', () {
      for (final (file, why) in [
        (
          trades([bought], accounts: ['11111/222222', '11111/333333']),
          'This file has rows of more than one account',
        ),
        (trades([bought], sheet: 'Orders'), 'rows in more than one sheet: “Orders”, “Bookings”'),
        (trades([bought], columns: [..._columns.skip(1), 'Client ID']), 'No format fits this file'),
      ]) {
        expect(
          () => _read(file),
          throwsA(isA<NotRecognised>().having((e) => '$e', 'reasons', contains(why))),
        );
      }
    });
  });

  group('the portfolio', () {
    test('is read as what the account holds, with names and what it is worth', () {
      final file = _read(bytesFor(portfolio));
      expect(file.format, 'saxo.portfolio');
      expect(describe(file), ['Saxo Assets:Saxo 11111222222 USD noBalance']);
      expect(heldIn(file.statements.single), [
        '2030-03-31',
        '6 US0000000011 for 1000.25: Example Kites Inc. - A',
        '1000 SG0000000022 for 500.25: Kite Lines Ltd',
        '2.5 IE0000000033 for 499.50: Wind Index Fund',
      ]);
    });

    test('that is misread is always noticed', () {
      for (final (from, to, code) in [
        // Not all that the summary counts is there.
        ('1,000.25 ', '1,100.25 ', 'balance-not-found'),
        (
          'ETF              5.00             499.50',
          'ETF              5.00             599.50',
          'balance-not-found',
        ),
        ('SG0000000022)', 'SG00000022)', 'unreadable-row'),
        ('1,000      0.74', 'many       0.74', 'unreadable-row'),
        ('500.25   ', 'n/a      ', 'balance-not-found'),
      ]) {
        final file = _read(bytesFor(changed(portfolio, from, to)));
        expect(file.problems.map((p) => p.code), contains(code), reason: '“$from” as “$to”');
        expect(file.statements.single.holdings!.isComplete, isFalse, reason: from);
      }
      final cut = _read(bytesFor(portfolio.sublist(0, 2)));
      expect(cut.problems.map((p) => p.code), ['page-missing', 'balance-not-found']);
      expect(cut.statements.single.holdings!.isComplete, isFalse);
    });

    test('is refused if its tables are laid out in another way', () {
      for (final (from, to) in [
        ('Holdings, USD', 'Positions, USD'),
        ('Open price   Current price', 'Current price   Open price'),
        ('Account(s): 11111/222222 ', 'Account(s): 11111/222222, 11111/3'),
      ]) {
        expect(
          () => _read(bytesFor([for (final page in portfolio) page.replaceAll(from, to)])),
          throwsA(isA<NotRecognised>()),
          reason: '“$from” as “$to”',
        );
      }
      for (final (from, to, why) in [
        (
          'Page 3 of 3                   Account(s): 11111/222222',
          'Page 3 of 3                   Account(s): 11111/333333',
          'more than one account',
        ),
        ('Cash\nAccount', 'Holdings, SGD\nAccount', 'in more than one currency: USD, SGD'),
      ]) {
        expect(
          () => _read(bytesFor(changed(portfolio, from, to))),
          throwsA(isA<NotRecognised>().having((e) => '$e', 'reasons', contains(why))),
        );
      }
    });
  });
}
