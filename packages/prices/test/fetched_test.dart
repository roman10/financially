import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final today = Day(2030, 6, 10);
  late Ledger ledger;
  setUp(() {
    ledger = ledgerOf('''
2029-03-01 open Assets:Cash
2029-03-01 open Equity:Opening
2029-03-01 commodity ACME
  type: "share"
  price: "USD:keyed/ACME"
2029-03-01 * "Start"
  Assets:Cash  100 EUR
  Assets:Cash  3 ACME
  Assets:Cash  3 IBM
  Assets:Cash  100 SGD
  Equity:Opening
''');
  });

  List<Wanted> wanted({Set<String> sources = const {'keyed'}}) =>
      wantedFor(ledger, mainCurrency: 'SGD', today: today, sources: sources);
  String said(Wanted wanted) => '${wanted.key} ${wanted.from.iso} ${wanted.to.iso}';

  test(
    'each currency is wanted, and what a person chose a source for, from the start of a year',
    () {
      expect(wanted().map(said), [
        'EUR SGD 2029-01-01 2030-06-10',
        // What the price of the share will be in.
        'USD SGD 2029-01-01 2030-06-10',
        'ACME USD:keyed/ACME 2029-01-01 2030-06-10',
      ]);
      // Without a key, nothing about the share.
      expect(wanted(sources: {}).map((one) => one.of), ['EUR']);
    },
  );

  test('without exchange rates, only what a person chose is wanted', () {
    FetchedPrices(ledger.local).isOn = false;
    expect(wanted().map((one) => one.of), ['ACME']);
  });

  test('what was fetched counts, and only what is newer is asked for the next day', () {
    final fetched = FetchedPrices(ledger.local), asked = fetched.missingOf(wanted(), today: today);
    expect(asked, hasLength(3));
    final [eur, usd, acme] = asked;
    fetched.keep(
      asked,
      Fetched(
        prices: [
          FoundPrice('EUR', Decimal.parse('1.45'), 'SGD', Day(2030, 6, 7), source: 'bank'),
          FoundPrice('EUR', Decimal.parse('1.40'), 'SGD', Day(2029, 6, 7), source: 'bank'),
          FoundPrice('ACME', Decimal.parse('10'), 'USD', Day(2030, 6, 7), source: 'keyed'),
        ],
        done: [eur, acme],
        troubles: {usd.key: 'The bank is closed.'},
      ),
      today: today,
    );
    final prices = Prices.of(ledger);
    expect(prices.of('EUR', currency: 'SGD', on: today)!.number, Decimal.parse('1.45'));
    expect(prices.of('EUR', currency: 'SGD', on: Day(2029, 7, 1))!.number, Decimal.parse('1.4'));
    expect(fetched.troubles, {'USD SGD': 'The bank is closed.'});
    expect(fetched.newest, today);

    expect(fetched.missingOf(wanted(), today: today), isEmpty);
    expect(fetched.missingOf(wanted(), today: today, isAgain: true), hasLength(3));
    expect(fetched.missingOf(wanted(), today: today.addDays(1)).map(said), [
      'EUR SGD 2030-06-03 2030-06-10',
      'USD SGD 2029-01-01 2030-06-10',
      'ACME USD:keyed/ACME 2030-06-03 2030-06-10',
    ]);

    // The next day adds to it, and what went wrong is forgotten once it worked.
    fetched.keep(
      [usd, eur],
      Fetched(
        prices: [FoundPrice('EUR', Decimal.parse('1.46'), 'SGD', Day(2030, 6, 10), source: 'bank')],
        done: [usd, eur],
      ),
      today: today.addDays(1),
    );
    expect(
      fetched.pointsFor(Assets.of(ledger.entries)).where((point) => point.of == 'EUR'),
      hasLength(3),
    );
    expect(fetched.troubles, isEmpty);
  });

  test('nothing of it is a change to the ledger, but an export has a price for each month', () {
    final before = ledger.exportBeancount(), changes = ledger.changes.log().length;
    final fetched = FetchedPrices(ledger.local);
    fetched.keep(
      wanted(),
      Fetched(
        prices: [
          for (final (day, rate) in [
            ('2030-05-02', '1.41'),
            ('2030-05-30', '1.43'),
            ('2030-06-03', '1.44'),
          ])
            FoundPrice('EUR', Decimal.parse(rate), 'SGD', Day.parse(day), source: 'bank'),
        ],
      ),
      today: today,
    );
    expect(ledger.changes.log(), hasLength(changes));
    expect(ledger.exportBeancount(), before);
    final text = ledger.exportBeancount(also: fetched.entriesFor(Assets.of(ledger.entries)));
    expect(
      RegExp('price EUR.*')
          .allMatches(text)
          .map((match) => match[0]!.replaceAll(RegExp(' +'), ' ')),
      ['price EUR 1.43 SGD', 'price EUR 1.44 SGD'],
    );
    ledgerOf(text);
  });

  test('days from before what was tried today are asked for at once', () {
    final fetched = FetchedPrices(ledger.local);
    Wanted from(String day) => Wanted.rate('USD', 'SGD', from: Day.parse(day), to: today);
    final late = from('2030-01-01'), early = from('2020-01-01');
    fetched.keep([late], Fetched(done: [late]), today: today);
    expect(fetched.missingOf([late], today: today), isEmpty);
    expect(fetched.missingOf([early], today: today), [early]);
    fetched.keep([early], Fetched(troubles: {early.key: 'No.'}), today: today);
    expect(fetched.missingOf([early], today: today), isEmpty);
  });

  test('prices of shares from before they were for the units of their day are fetched again', () {
    final fetched = FetchedPrices(ledger.local), ref = PriceRef.parse('USD:keyed/ACME').single;
    final all = Wanted.asset('ACME', ref, from: Day(2030, 1, 1), to: today);
    // As an older version saved them.
    ledger.local
      ..put('fetched-price', {
        'ACME $ref USD keyed 2030': {
          'of': 'ACME',
          'ref': '$ref',
          'currency': 'USD',
          'source': 'keyed',
          'days': {'2030-01-02': '9', '2030-01-03': '9.1'},
        },
      })
      ..put('fetched-until', {
        all.key: {
          'from': '2030-01-01',
          'to': today.iso,
          'tried': today.iso,
          'triedFrom': '2030-01-01',
        },
      });
    List<String> known() => [
      for (final PricePoint(:day, :number) in fetched.pointsFor(Assets.of(ledger.entries)))
        '${day.iso} $number',
    ];
    expect(known(), isEmpty);
    expect(fetched.missingOf([all], today: today), [all]);
    fetched.keep(
      [all],
      Fetched(
        prices: [FoundPrice('ACME', Decimal.parse('90'), 'USD', Day(2030, 1, 2), source: 'keyed')],
        done: [all],
      ),
      today: today,
    );
    expect(known(), ['2030-01-02 90']);
    expect(fetched.missingOf([all], today: today), isEmpty);
    // Asking again by hand gets all of it.
    expect(fetched.missingOf([all], today: today, isAgain: true), [all]);
  });
}
