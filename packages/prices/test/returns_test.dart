import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What the time that money was invested makes of a gain.
void main() {
  const opens = '''
2020-01-01 open Assets:Cash
2020-01-01 open Assets:Broker "FIFO"
2020-01-01 open Assets:Other "FIFO"
2020-01-01 open Expenses:Fees
2020-01-01 open Income:Gains
2020-01-01 open Income:Salary
2020-01-01 open Income:Dividends
2020-01-01 open Equity:Opening
''';
  const bought = '''
2021-01-01 * "Buy"
  Assets:Broker  10 KITE {100.00 SGD}
  Assets:Cash
''';

  /// Of each investment, and of all together as `all`, such as `10.00% a year` or `5.00% in 30`.
  Map<String, String?> returns(Ledger ledger, String on) {
    final day = Day.parse(on), prices = Prices.of(ledger);
    final byCode = <String, List<Position>>{};
    for (final position in Investments.of(ledger.book, on: day).positions) {
      (byCode[position.commodity] ??= []).add(position);
    }
    final gains = byCode.map((code, some) => MapEntry(code, Gains.of(some, prices, on: day)));
    String? said(Iterable<Gains> some) => switch (Return.of(some, prices, on: day)) {
      null => null,
      Return(:final rate, :final days, :final isYearly) =>
        '${(rate * 100).toStringAsFixed(2)}% ${isYearly ? 'a year' : 'in $days'}',
    };
    return {
      for (final MapEntry(:key, :value) in gains.entries) key: said([value]),
      'all': said(gains.values),
    };
  }

  String? of(String text, String on) => returns(ledgerOf('$opens$text'), on)['KITE'];

  test('money that grew by a tenth in each of two years', () {
    const priced = '${bought}2023-01-01 price KITE 121.00 SGD\n';
    expect(of(priced, '2023-01-01'), '10.00% a year');
    // Before a year is over, it is what came so far.
    expect(of('${bought}2021-03-02 price KITE 105.00 SGD\n', '2021-03-02'), '5.00% in 60');
    expect(of('${bought}2021-12-31 price KITE 105.00 SGD\n', '2021-12-31'), '5.00% in 364');
    expect(of('${bought}2021-12-31 price KITE 105.00 SGD\n', '2022-01-01'), '5.00% a year');
    expect(of(bought, '2021-01-01'), isNull);
  });

  test('is the same as what a spreadsheet’s XIRR says', () {
    // The example in the documentation of Excel, whose answer is 37.34%.
    const text = '''
2008-01-01 open Assets:Cash
2008-01-01 open Assets:Broker "FIFO"
2008-01-01 open Income:Dividends
2008-01-01 * "Buy"
  Assets:Broker  100 KITE {100.00 SGD}
  Assets:Cash
2008-03-01 * "KITE"
  Assets:Cash  2750.00 SGD
  Income:Dividends
2008-10-30 * "KITE"
  Assets:Cash  4250.00 SGD
  Income:Dividends
2009-02-15 * "KITE"
  Assets:Cash  3250.00 SGD
  Income:Dividends
2009-04-01 * "KITE"
  Assets:Cash  2750.00 SGD
  Income:Dividends
2009-04-01 price KITE 0 SGD
''';
    final ledger = ledgerOf(text);
    final position = Investments.of(ledger.book).positions.single;
    expect(position.dividends, hasLength(4));
    expect(returns(ledger, '2009-04-01')['KITE'], '37.34% a year');
  });

  test('fees and later purchases count from their days', () {
    // 1,000 for two years and 1,000 for one, at a tenth a year: 1,210 and 1,100.
    expect(
      of('''
${bought}2022-01-01 * "Buy"
  Assets:Broker  10 KITE {95.00 SGD}
  Expenses:Fees  50.00 SGD
  Assets:Cash
2023-01-01 price KITE 115.50 SGD
''', '2023-01-01'),
      '10.00% a year',
    );
    // A fee in another currency takes the rate of its day.
    expect(
      of('''
2021-01-01 price USD 1.25 SGD
2021-01-01 * "Buy"
  Assets:Broker  10 KITE {95.00 SGD}
  Assets:Cash  -950.00 SGD
  Expenses:Fees  40.00 USD
  Assets:Cash  -40.00 USD
2023-01-01 price USD 5.00 SGD
2023-01-01 price KITE 121.00 SGD
''', '2023-01-01'),
      '10.00% a year',
    );
  });

  test('what was sold ends with the sale', () {
    const sold =
        '''
${bought}2022-01-01 * "Sell"
  Assets:Broker  -10 KITE {}
  Assets:Cash  1100.00 SGD
  Income:Gains
''';
    expect(of(sold, '2026-01-01'), '10.00% a year');
  });

  test('all of it can be lost, and what nobody paid for has no return', () {
    expect(of('${bought}2023-01-01 price KITE 0 SGD\n', '2023-01-01'), '-100.00% a year');
    expect(
      of('''
2021-01-01 * "Given"
  Assets:Broker  10 KITE {0 SGD}
  Equity:Opening
2023-01-01 price KITE 5 SGD
''', '2023-01-01'),
      isNull,
    );
    // Sold before it was there.
    expect(
      of('''
2021-01-01 * "Sell"
  Assets:Broker  -10 KITE {100.00 SGD}
  Assets:Cash
2023-01-01 price KITE 5 SGD
''', '2023-01-01'),
      isNull,
    );
  });

  test('what became worthless was there until then, also if it had paid something', () {
    const paid =
        '''
${bought}2021-01-31 * "KITE"
  Assets:Cash  10.00 SGD
  Income:Dividends
''';
    expect(of('${paid}2023-01-01 price KITE 0 SGD\n', '2023-01-01'), '-100.00% a year');
    final ledger = ledgerOf('$opens$paid')
      ..record(
        'Gone',
        UnitsExpired('KITE', Day(2021, 3, 2), Decimal.parse('10'), account: 'Assets:Broker'),
      );
    expect(returns(ledger, '2026-01-01')['KITE'], endsWith('in 60'));
  });

  test('something that is dated after the day still counts from its own', () {
    final prices = ledgerOf('''
$opens${bought}2021-12-01 price KITE 100.00 SGD
2022-01-01 * "Buy"
  Assets:Broker  10 KITE {100.00 SGD}
  Assets:Cash
''');
    final all = Prices.of(prices), later = Day(9999, 12, 31);
    final gains = Gains.of(Investments.of(prices.book).positions, all, on: later);
    expect(Return.of([gains], all, on: Day(2021, 6, 1))!.rate, closeTo(0, 1e-9));
  });

  test('units that cost nothing can become others that did', () {
    expect(
      returns(
        ledgerOf('''
$opens
2021-01-01 * "Given"
  Assets:Broker  10 KITE {0 SGD}
  Equity:Opening
2022-01-01 * "Exchanged"
  Assets:Broker  -10 KITE {}
  Assets:Broker  10 OWL {100.00 SGD, 2021-01-01}
  Assets:Cash  100.00 SGD
  Income:Gains
2023-01-01 price OWL 121.00 SGD
'''),
        '2023-01-01',
      ),
      // Nobody had paid for them.
      {'KITE': null, 'OWL': '10.00% a year', 'all': null},
    );
  });

  test('units that an employer or a dividend gave count as money for what they were worth', () {
    expect(
      of('''
2021-01-01 * "Vest"
  Assets:Broker  10 KITE {100.00 SGD}
  Income:Salary
2023-01-01 price KITE 121.00 SGD
''', '2023-01-01'),
      '10.00% a year',
    );
    expect(
      of('''
${bought}2022-01-01 * "Dividend"
  Assets:Broker  1 KITE {100.00 SGD}
  Income:Dividends
2023-01-01 price KITE 110.00 SGD
''', '2023-01-01'),
      '10.00% a year',
    );
  });

  test('units that came with what they had cost long ago count from then', () {
    expect(
      of('''
2022-12-01 * "From another broker"
  Assets:Broker  10 KITE {100.00 SGD, 2021-01-01}
  Equity:Opening
2023-01-01 price KITE 121.00 SGD
''', '2023-01-01'),
      '10.00% a year',
    );
  });

  test('a split and a move change nothing, also if a person left out the days', () {
    for (final lost in ['', ', 2021-01-01']) {
      expect(
        of('''
${bought}2022-02-01 * "Split"
  Assets:Broker  -10 KITE {100.00 SGD, 2021-01-01}
  Assets:Broker  20 KITE {50.00 SGD$lost}
2022-04-01 * "Move"
  Assets:Broker  -20 KITE {}
  Assets:Other  20 KITE {50.00 SGD$lost}
2023-01-01 price KITE 60.50 SGD
''', '2023-01-01'),
        '10.00% a year',
        reason: lost,
      );
    }
  });

  group('a company that became another', () {
    Decimal n(String number) => Decimal.parse(number);

    test('goes on with the days of the old one', () {
      final ledger = ledgerOf('$opens${bought}2023-01-01 price OWL 242.00 SGD\n')
        ..record(
          'Merger',
          Merger('KITE', Day(2022, 12, 1), into: 'OWL', now: n('1'), before: n('2')),
        );
      expect(returns(ledger, '2023-01-01'), {
        'KITE': null,
        'OWL': '10.00% a year',
        'all': '10.00% a year',
      });
    });

    test('does so after a split by hand without days, and another merger', () {
      final ledger = ledgerOf('''
$opens${bought}2022-02-01 * "Split"
  Assets:Broker  -10 KITE {}
  Assets:Broker  20 KITE {50.00 SGD}
2022-04-01 * "Move"
  Assets:Broker  -20 KITE {}
  Assets:Other  20 KITE {50.00 SGD, 2022-02-01}
2023-01-01 price WREN 242.00 SGD
''');
      for (final (from, into, month) in [('KITE', 'OWL', 10), ('OWL', 'WREN', 12)]) {
        ledger.record(
          'Merger',
          Merger(from, Day(2022, month, 1), into: into, now: n('1'), before: n('2')),
        );
      }
      expect(returns(ledger, '2023-01-01'), {
        'KITE': null,
        'OWL': null,
        'WREN': '10.00% a year',
        'all': '10.00% a year',
      });
    });

    test('by hand and without days does so too', () {
      final ledger = ledgerOf('''
$opens${bought}2022-12-01 * "Merger"
  Assets:Broker  -10 KITE {}
  Assets:Broker  5 OWL {200.00 SGD}
2023-01-01 price OWL 242.00 SGD
''');
      expect(returns(ledger, '2023-01-01'), {
        'KITE': null,
        'OWL': '10.00% a year',
        'all': '10.00% a year',
      });
    });

    test('with money counts that as a sale', () {
      // 5 OWL at 220 are 1,100 of 1,210 after exactly two years, and 110 is money.
      final ledger = ledgerOf('$opens${bought}2024-12-31 price OWL 266.20 SGD\n')
        ..record(
          'Merger',
          Merger(
            'KITE',
            Day(2023, 1, 1),
            into: 'OWL',
            now: n('1'),
            before: n('2'),
            cash: MergerCash(AmountValue(n('110'), 'SGD'), to: 'Assets:Cash', newPrice: n('220')),
          ),
        );
      expect(returns(ledger, '2024-12-31'), {
        'KITE': '10.00% a year',
        'OWL': '10.00% a year',
        'all': '10.00% a year',
      });
    });

    test('that gave shares of a new one splits what was paid, from the first day', () {
      final ledger =
          ledgerOf('''
$opens${bought}2023-01-01 price KITE 96.80 SGD
2023-01-01 price WREN 24.20 SGD
''')..record(
            'Spin-off',
            SpinOff(
              'KITE',
              Day(2022, 12, 1),
              into: 'WREN',
              now: n('1'),
              before: n('1'),
              costPart: n('0.2'),
            ),
          );
      expect(returns(ledger, '2023-01-01'), {
        'KITE': '10.00% a year',
        'WREN': '10.00% a year',
        'all': '10.00% a year',
      });
    });
  });
}
