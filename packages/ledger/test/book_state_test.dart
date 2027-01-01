/// What a worked-out ledger answers: holdings, totals and prices on any day.
library;

import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/book.dart';
import 'package:ledger/src/day.dart';
import 'package:test/test.dart';

final _book = Book.of(
  parseBeancount('''
2026-01-01 open Assets:Cash
2026-01-01 open Assets:Broker "FIFO"
2026-01-01 open Equity:Opening

2026-01-02 * "Opening"
  Assets:Cash  100.00 USD
  Equity:Opening
2026-01-03 * "Buy"
  Assets:Broker  4 HOOL {10.00 USD, 2026-01-03}
  Assets:Cash
2026-01-04 * "Buy"
  Assets:Broker  4 HOOL {12.00 USD, 2025-12-01}
  Assets:Broker  1 BOND
  Equity:Opening  -1 BOND
  Assets:Cash
2026-01-05 * "Sell"
  Assets:Broker  -4 HOOL {10.00 USD}
  Assets:Cash

2026-01-02 price HOOL 10 USD
2026-01-04 price HOOL 11 USD
2026-01-04 price HOOL 12 USD
2026-01-04 price USD 0.8 EUR
2026-01-04 price ZERO 0 USD
''').entries.map((entry) => entry.value),
);

List<String> _holdings([String? on]) => [
  for (final Holding(:account, :number, :currency, :lot) in _book.holdings(
    on: on == null ? null : Day.parse(on),
  ))
    '$account $number $currency${lot == null ? '' : ' ${lot.cost} ${lot.day.iso}'}',
];

void main() {
  test('books without problems', () => expect(_book.problems, isEmpty));

  test('holdings at the end of a day, sorted by account, currency and lot day', () {
    expect(_holdings('2026-01-01'), isEmpty);
    expect(_holdings('2026-01-03'), [
      'Assets:Broker 4 HOOL 10.00 2026-01-03',
      'Assets:Cash 60.00 USD',
      'Equity:Opening -100.00 USD',
    ]);
    expect(_holdings('2026-01-04'), [
      'Assets:Broker 1 BOND',
      'Assets:Broker 4 HOOL 12.00 2025-12-01',
      'Assets:Broker 4 HOOL 10.00 2026-01-03',
      'Assets:Cash 12.00 USD',
      'Equity:Opening -1 BOND',
      'Equity:Opening -100.00 USD',
    ]);
  });

  test('lots that are sold disappear', () {
    expect(_holdings(), isNot(contains(contains('10.00 2026-01-03'))));
    expect(_holdings('2026-01-05'), _holdings());
    expect(_holdings('2030-01-01'), _holdings());
  });

  test('totals add up lots', () {
    final on = Day.parse('2026-01-04');
    expect('${_book.balances(on: on)['Assets:Broker']}', '{BOND: 1, HOOL: 8}');
    expect('${_book.balances()['Assets:Cash']}', '{USD: 52.00}');
    expect(_book.balances(on: Day.parse('2026-01-01')), isEmpty);
  });
}
