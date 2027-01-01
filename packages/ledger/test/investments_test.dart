/// What became of investments, read from the postings of any transaction, whoever wrote it.
library;

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

void main() {
  const accounts = '''
2026-01-01 open Assets:Cash
2026-01-01 open Assets:Broker "FIFO"
2026-01-01 open Assets:Other "FIFO"
2026-01-01 open Expenses:Fees
2026-01-01 open Expenses:Tax
2026-01-01 open Expenses:Gifts
2026-01-01 open Income:Gains
2026-01-01 open Income:Salary
2026-01-01 open Income:Dividends
2026-01-01 open Equity:Opening
2026-01-01 open Expenses:To-Review
2026-01-01 open Income:To-Review
''';
  const bought = '''
2026-01-05 * "Buy"
  Assets:Broker  10 KITE {100.00 USD}
  Expenses:Fees  5.00 USD
  Assets:Cash  -1005.00 USD
''';

  Investments read(String text, {String? on}) {
    final book = Book.of(parseBeancount('$accounts$text').entries.map((entry) => entry.value));
    expect(book.problems.map((problem) => problem.message), isEmpty);
    return Investments.of(book, on: on == null ? null : Day.parse(on));
  }

  Position only(String text) => read(text).positions.single;
  String? cents(Decimal? number) => number == null ? null : '${number.withScale(2)}';

  /// `sold -4 -400.00 +20.00 fees {USD: 1.00}`
  String said(Dealing dealing) => [
    dealing.kind.name,
    '${dealing.units}',
    cents(dealing.cost),
    if (dealing.isOut) 'gain ${cents(dealing.gain)}',
    if (dealing.fees.isNotEmpty)
      'fees ${dealing.fees.map((currency, fee) => MapEntry(currency, cents(fee)))}',
  ].join(' ');
  List<String> all(Position position) => position.dealings.map(said).toList();

  test('a purchase and a sale, with fees apart from the gain', () {
    final position = only('''
$bought
2026-02-05 * "Sell"
  Assets:Broker  -4 KITE {} @ 120.00 USD
  Expenses:Fees  2.00 USD
  Assets:Cash  478.00 USD
  Income:Gains
''');
    expect(all(position), [
      'bought 10 1000.00 fees {USD: 5.00}',
      'sold -4 -400.00 gain 80.00 fees {USD: 2.00}',
    ]);
    expect((position.units, cents(position.cost)), (d('6'), '600.00'));
    expect(
      (position.account, position.commodity, position.currency),
      ('Assets:Broker', 'KITE', 'USD'),
    );
  });

  test('what is left after fees is the same whether a file has a price or not', () {
    String sale(String price, String fees) =>
        '''
$bought
2026-02-05 * "Sell"
  Assets:Broker  -4 KITE {} $price
$fees  Assets:Cash  478.00 USD
  Income:Gains
''';
    Decimal net(String text) {
      final sold = only(text).dealings.last;
      return sold.gain! - (sold.fees['USD'] ?? Decimal.zero);
    }

    expect(net(sale('@ 120.00 USD', '  Expenses:Fees  2.00 USD\n')), d('78'));
    expect(net(sale('', '')), d('78'));
    // The price alone would say that nothing was lost on the way.
    expect(net(sale('@ 120.00 USD', '')), d('78'));
  });

  test('until a day, only what happened by then counts', () {
    const text =
        '''
$bought
2026-02-05 * "Sell"
  Assets:Broker  -10 KITE {}
  Assets:Cash  900.00 USD
  Income:Gains
''';
    expect(read(text, on: '2026-01-04').positions, isEmpty);
    expect(read(text, on: '2026-02-04').positions.single.units, d('10'));
    final position = read(text, on: '2026-02-05').positions.single;
    expect((position.isHeld, position.units, cents(position.cost)), (false, d('0'), '0.00'));
    expect(position.dealings.last.gain, d('-100'));
  });

  test('money on its way to a review, as a file with trades alone leaves it', () {
    // The loss is more than the money, so the largest amount isn't always that.
    final position = only('''
2026-01-05 * "Buy"
  Assets:Broker  10 KITE {300.00 USD}
  Expenses:To-Review  7.00 USD
  Income:To-Review  -3007.00 USD
2026-02-05 * "Sell"
  Assets:Broker  -10 KITE {} @ 100.00 USD
  Expenses:To-Review  990.00 USD
  Expenses:To-Review  10.00 USD
  Income:To-Review
''');
    expect(all(position), [
      'bought 10 3000.00 fees {USD: 7.00}',
      'sold -10 -3000.00 gain -2000.00 fees {USD: 10.00}',
    ]);
  });

  test('units from an employer or a dividend came without money, and tax on them is no fee', () {
    final position = only('''
2026-01-05 * "Vest"
  Assets:Broker  10 KITE {100.00 USD}
  Expenses:Tax  300.00 USD
  Assets:Cash  -300.00 USD
  Income:Salary  -1000.00 USD
2026-01-06 * "Dividend"
  Assets:Broker  1 KITE {90.00 USD}
  Income:Dividends
2026-01-07 * "From before"
  Assets:Broker  2 KITE {80.00 USD}
  Equity:Opening
2026-01-08 * "For Mei"
  Assets:Broker  -3 KITE {100.00 USD}
  Expenses:Gifts  300.00 USD
''');
    expect(all(position), [
      'received 10 1000.00',
      'received 1 90.00',
      'received 2 160.00',
      'given -3 -300.00 gain 0.00',
    ]);
  });

  test('a split and a move to another account are no sales', () {
    final [broker, other] = read('''
$bought
2026-02-01 * "Three for one"
  Assets:Broker  -10 KITE {100.00 USD, 2026-01-05}
  Assets:Broker  30 KITE {33.333333333333333333333333333 USD, 2026-01-05}
2026-02-02 * "Move"
  Assets:Broker  -30 KITE {}
  Assets:Other  30 KITE {33.333333333333333333333333333 USD, 2026-01-05}
  Expenses:Fees  4.00 USD
  Assets:Cash  -4.00 USD
''').positions;
    expect(all(broker), [
      'bought 10 1000.00 fees {USD: 5.00}',
      'moved -10 -1000.00',
      'moved 30 1000.00',
      startsWith('moved -30 -1000.00 fees'),
    ]);
    expect(broker.isHeld, isFalse);
    expect((other.units, cents(other.cost)), (d('30'), '1000.00'));
    final fees = [broker, other].map((position) => position.dealings.last.fees['USD']!);
    expect(fees.reduce((a, b) => a + b), d('4'));
  });

  test('several investments sold at once share the fee, and need a price each', () {
    String sale(String price) =>
        '''
$bought
2026-01-06 * "Buy"
  Assets:Broker  10 HERON {300.00 USD}
  Assets:Cash
2026-02-05 * "Sell both"
  Assets:Broker  -10 KITE {} @ 110.00 USD
  Assets:Broker  -10 HERON {} $price
  Expenses:Fees  8.00 USD
  Assets:Cash  4392.00 USD
  Income:Gains
''';
    List<String> sales(String text) => [
      for (final Position(:dealings) in read(text).positions) said(dealings.last),
    ];
    expect(sales(sale('@ 330.00 USD')), [
      'sold -10 -3000.00 gain 300.00 fees {USD: 6.00}',
      'sold -10 -1000.00 gain 100.00 fees {USD: 2.00}',
    ]);
    expect(sales(sale('')), [
      'sold -10 -3000.00 gain null fees {USD: 6.00}',
      'sold -10 -1000.00 gain 100.00 fees {USD: 2.00}',
    ]);
  });

  test('a dividend is of the investment that its transaction names', () {
    const text =
        '''
$bought
2026-01-05 open Income:Broker:HERON:Dividends
2026-01-05 commodity KITE
  name: "Kite Fund"
2026-01-06 * "Buy"
  Assets:Broker  10 HERON {300.00 USD}
  Assets:Broker  10 WREN {300.00 USD}
  Assets:Cash
2026-03-01 * "KITE FUND (ASIA) DIV"
  Assets:Cash  7.00 USD
  Expenses:Tax  3.00 USD
  Income:Dividends
2026-03-02 * "Payout"
  Assets:Cash  4.00 SGD
  Income:Broker:HERON:Dividends
2026-03-03 * "Kite Fund Asia and Heron"
  Assets:Cash  5.00 USD
  Income:Dividends
2026-03-04 * "WREN more"
  Assets:Broker  1 WREN {310.00 USD}
  Income:Dividends
2026-03-05 * "Kitesurfing"
  Assets:Cash  1.00 USD
  Income:Dividends
2026-03-06 * "Kite Fund salary"
  Assets:Cash  9.00 USD
  Income:Salary
''';
    Map<String, List<String>> paid(Map<String, String> names) {
      final book = Book.of(parseBeancount('$accounts$text').entries.map((entry) => entry.value));
      expect(book.problems.map((problem) => problem.message), isEmpty);
      final Investments(:positions, :dividendsApart) = Investments.of(book, names: names);
      List<String> said(List<Dividend> all) => [
        for (final Dividend(:amount, :currency) in all) '${cents(amount)} $currency',
      ];
      return {
        for (final Position(:commodity, :dividends) in positions) commodity: said(dividends),
        '': said(dividendsApart),
      };
    }

    // Before the tax on it. A longer name counts before a shorter one.
    expect(paid({'KITE': 'Kite Fund', 'WREN': 'Kite Fund Asia'}), {
      'KITE': <String>[],
      'HERON': ['4.00 SGD'],
      'WREN': ['10.00 USD', '5.00 USD', '310.00 USD'],
      '': ['1.00 USD'],
    });
    // Two that it can be are one too many.
    expect(paid({'KITE': 'Kite Fund', 'WREN': 'Kite Fund'})[''], [
      '10.00 USD',
      '5.00 USD',
      '1.00 USD',
    ]);
  });

  test('one that is exchanged for another was sold for what that cost', () {
    final [other, kite] = read('''
$bought
2026-02-05 * "Merger"
  Assets:Broker  -10 KITE {}
  Assets:Broker  5 HERON {210.00 USD}
  Assets:Cash  50.00 USD
  Income:Gains
''').positions;
    expect(all(other), ['bought 5 1050.00']);
    expect(all(kite).last, 'sold -10 -1000.00 gain 100.00');
  });

  test('money in another currency needs a rate in the transaction', () {
    String sale(String price) =>
        '''
$bought
2026-02-05 * "Sell"
  Assets:Broker  -10 KITE {}
  Assets:Cash  1500.00 SGD $price
  Income:Gains  -200.00 USD
  Equity:Opening
''';
    expect(only(sale('@@ 1200.00 USD')).dealings.last.gain, d('200'));
    final fee = only('''
2026-01-05 * "Buy"
  Assets:Broker  10 KITE {100.00 USD}
  Assets:Cash  -1000.00 USD
  Expenses:Fees  7.00 SGD
  Assets:Cash  -7.00 SGD
''');
    expect(all(fee), ['bought 10 1000.00 fees {SGD: 7.00}']);
  });

  test('more sold than there was says that nothing can be told', () {
    final position = only('''
2026-01-05 * "Sell first"
  Assets:Broker  -10 KITE {150.00 USD}
  Assets:Cash  1500.00 USD
2026-01-06 * "Buy back"
  Assets:Broker  10 KITE {150.00 USD, 2026-01-05} @ 100.00 USD
  Assets:Cash  -1000.00 USD
  Income:Gains
''');
    expect((position.wasShort, position.isHeld), (true, false));
    expect(only(bought).wasShort, isFalse);
  });

  test('units without a cost, and those that are nobody’s, aren’t in it', () {
    expect(
      read('''
2026-01-05 * "From before"
  Assets:Broker  10 KITE
  Equity:Opening
''').positions,
      isEmpty,
    );
  });

  test('a broker’s file gives the same as one that is written by hand', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    StatementRow trade(String day, String money, String units, String? price) => row(
      day,
      money,
      'Kites Inc.',
      trade: Trade(
        commodity: 'KITE',
        quantity: d(units),
        price: price == null ? null : d(price),
        isPaidHere: true,
      ),
    );
    ledger.importStatements([
      file('trades.csv', [
        statement([
          trade('2026-01-05', '-1005.00', '10', '100.00'),
          trade('2026-01-20', '-600.00', '5', null),
          trade('2026-02-05', '1190.00', '-10', '120.00'),
          trade('2026-02-06', '590.00', '-5', null),
        ]),
      ]),
    ]);
    final position = Investments.of(ledger.book).positions.single;
    expect(all(position), [
      'bought 10 1000.00 fees {SGD: 5.00}',
      'bought 5 600.00',
      'sold -10 -1000.00 gain 200.00 fees {SGD: 10.00}',
      'sold -5 -600.00 gain -10.00',
    ]);
  });
}
