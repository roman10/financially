import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:test/test.dart';

import 'support.dart';

const opens = '''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Broker
2030-01-01 open Equity:Opening
''';

void main() {
  /// What one [of] is worth, with the days that say so, and whether that is old.
  String worth(Ledger ledger, String of, String on, {String currency = 'SGD'}) =>
      switch (Prices.of(ledger).of(of, currency: currency, on: Day.parse(on))) {
        null => 'unknown',
        Quote(:final number, :final steps, :final isOld) => [
          '${number.withScale(4).trimmed}',
          for (final step in steps) step.day.iso.substring(2),
          if (isOld) 'old',
        ].join(' '),
      };

  test(
    'newer prices through another currency count before an old one that leads there at once',
    () {
      final ledger = ledgerOf('''
${opens}2030-01-05 * "Bought in Singapore dollars, long ago"
  Assets:Broker  10 ACME {20.00 SGD}
  Assets:Cash
2032-11-30 price ACME 100 USD
2032-11-30 price USD 1.30 SGD
''');
      expect(worth(ledger, 'ACME', '2032-12-01'), '130 32-11-30 32-11-30');
      // Before that there was only what they cost.
      expect(worth(ledger, 'ACME', '2030-02-01'), '20 30-01-05');
      expect(worth(ledger, 'ACME', '2031-02-01'), '20 30-01-05 old');
    },
  );

  group('a share split that the ledger doesn’t know', () {
    /// Shares bought at each of [costs], and what one was worth on those days, in January 2030 and on.
    String bought(List<(String day, String cost, String worth)> all) => [
      opens,
      for (final (day, cost, worth) in all)
        '$day * "Bought"\n  Assets:Broker  20 ACME {$cost USD}\n  Assets:Cash\n'
            '${Day.parse(day).addDays(-1).iso} price ACME $worth USD\n',
    ].join();
    List<String> doubts(String text) => [
      for (final SplitDoubt(:code, :times, :trade, :price) in Prices.of(ledgerOf(text)).splitDoubts)
        '$code $times: ${trade.number} on ${trade.day.iso}, not ${price.number}',
    ];

    test('is noticed by trades that cost as many times less than the price then', () {
      expect(
        doubts(
          bought([
            ('2030-01-05', '4.10', '80'),
            ('2030-02-05', '4.60', '92.10'),
            ('2030-03-05', '4.70', '4.71'),
          ]),
        ),
        ['ACME 20: 4.60 on 2030-02-05, not 92.10'],
      );
    });

    test('is noticed when units came together too, and by one trade alone', () {
      expect(doubts(bought([('2030-01-05', '50', '5.1')])), ['ACME 10: 50 on 2030-01-05, not 5.1']);
    });

    test('is of the size that fits best, and the same for most trades', () {
      expect(doubts(bought([('2030-01-05', '10', '76')])), ['ACME 8: 10 on 2030-01-05, not 76']);
      // Bought at a price that was agreed on long before.
      expect(
        doubts(
          bought([
            ('2030-01-05', '10', '30'),
            ('2030-02-05', '10', '50'),
            ('2030-03-05', '10', '70'),
          ]),
        ),
        isEmpty,
      );
    });

    test('isn’t one trade among others that fit, or a price that is only different', () {
      expect(
        doubts(
          bought([
            ('2030-01-05', '80', '80'),
            ('2030-02-05', '92', '92'),
            ('2030-03-05', '4.70', '94'),
          ]),
        ),
        isEmpty,
      );
      expect(doubts(bought([('2030-01-05', '60', '80')])), isEmpty);
    });

    test('isn’t there once the ledger has it', () {
      final text = bought([('2030-01-05', '80', '80')]);
      expect(
        doubts('''
$text
2030-02-10 * "Split"
  Assets:Broker  -20 ACME {80 USD}
  Assets:Broker  400 ACME {4 USD, 2030-01-05}
2030-02-10 price ACME 4 USD
2030-02-11 * "Bought"
  Assets:Broker  20 ACME {4 USD}
  Assets:Cash
'''),
        isEmpty,
      );
    });
  });

  test('a price from the other side of a share split is put in the units of the day', () {
    final ledger = ledgerOf('''
${opens}2030-01-05 * "Bought"
  Assets:Broker  2 ACME {30.00 SGD}
  Assets:Cash
2030-02-01 price ACME 40 SGD
2030-02-10 * "Split"
  Assets:Broker  -2 ACME {30.00 SGD}
  Assets:Broker  20 ACME {3.00 SGD, 2030-01-05}
''');
    expect(worth(ledger, 'ACME', '2030-02-09'), '40 30-02-01');
    expect(worth(ledger, 'ACME', '2030-02-10'), '4 30-02-01');
    // What the new units had cost isn't a price from the day they were bought.
    expect(worth(ledger, 'ACME', '2030-01-05'), '30 30-01-05');

    final later = ledgerOf('${ledger.exportBeancount()}\n2030-02-12 price ACME 5 SGD\n');
    expect(worth(later, 'ACME', '2030-02-12'), '5 30-02-12');
    expect(worth(later, 'ACME', '2030-02-11'), '4 30-02-01');
  });

  test('the shorter way counts if the longer one is no newer', () {
    final ledger = ledgerOf('''
${opens}2030-03-01 price ACME 25 SGD
2030-03-01 price ACME 20 USD
2030-03-01 price USD 1.30 SGD
''');
    expect(worth(ledger, 'ACME', '2030-03-05'), '25 30-03-01');
  });

  test('what is said about a day counts before what somebody paid on it', () {
    final ledger = ledgerOf('''
${opens}2030-03-01 price ACME 60 USD
2030-03-01 * "Bought in the morning"
  Assets:Broker  10 ACME {50 USD}
  Assets:Cash
''');
    expect(worth(ledger, 'ACME', '2030-03-01', currency: 'USD'), '60 30-03-01');
  });

  test('a price from before a day counts before a nearer one from after it', () {
    final ledger = ledgerOf(
      '${opens}2030-02-01 price USD 1.20 SGD\n2030-05-01 price USD 1.40 SGD\n',
    );
    expect(worth(ledger, 'USD', '2030-04-30'), startsWith('1.2 '));
    expect(worth(ledger, 'USD', '2030-01-02'), startsWith('1.2 '));
  });

  test('prices lead back too, but not in circles, and unrelated ones lead nowhere', () {
    final ledger = ledgerOf('''
${opens}2030-02-01 price SGD 0.80 USD
2030-02-01 price EUR 1.10 USD
2030-02-01 price YEN 5 KITE
''');
    expect(worth(ledger, 'USD', '2030-02-01'), '1.25 30-02-01');
    expect(worth(ledger, 'EUR', '2030-02-01'), '1.375 30-02-01 30-02-01');
    expect(worth(ledger, 'YEN', '2030-02-01'), 'unknown');
    expect(worth(ledger, 'SGD', '2030-02-01'), '1');
  });

  test('a home stays good for a year, and a share for a month', () {
    final ledger = ledgerOf('''
${opens}2030-01-01 commodity FLAT
  name: "Our flat"
  type: "property"
2030-01-01 commodity ACME
  type: "share"
2030-02-01 price FLAT 500000 SGD
2030-02-01 price ACME 5 SGD
''');
    expect(worth(ledger, 'FLAT', '2030-12-31'), '500000 30-02-01');
    expect(worth(ledger, 'FLAT', '2031-12-31'), endsWith('old'));
    expect(worth(ledger, 'ACME', '2030-03-01'), '5 30-02-01');
    expect(worth(ledger, 'ACME', '2030-12-31'), endsWith('old'));
  });

  test('three letters are only money if they are a currency, or the ledger says so', () {
    final assets = Assets.of(
      ledgerOf('''
${opens}2030-01-01 commodity ALL
  type: "share"
2030-01-01 commodity ZZZ
  type: "currency"
2030-01-01 commodity ODD
  type: "of a kind from a newer version"
''').entries,
    );
    expect(
      {
        for (final code in ['SGD', 'IBM', 'ALL', 'ZZZ', 'ODD', 'TOP']) code: assets.isMoney(code),
      },
      {'SGD': true, 'IBM': false, 'ALL': false, 'ZZZ': true, 'ODD': false, 'TOP': true},
    );
    expect(assets['ODD'].kind, AssetKind.other);
  });

  test('what is said about something keeps everything else that its entry has', () {
    final ledger = ledgerOf('''
$opens; Mine
2030-01-01 commodity ACME ; since then
  isin: "XX0000000000"
  price: "USD:other/ACM"
''');
    final assets = Assets.of(ledger.entries);
    final entry = assets.entryWith('ACME', {
      Asset.nameKey: 'Acme',
      Asset.refKey: null,
    }, day: Day(2031, 1, 1));
    ledger.save('Named it', [entry]);
    final text = ledger.exportBeancount(ids: false);
    expect(
      text,
      contains('; Mine\n2030-01-01 commodity ACME ; since then\n  isin: "XX0000000000"'),
    );
    expect(text, contains('name: "Acme"'));
    expect(text, isNot(contains('price:')));
    expect('commodity'.allMatches(text), hasLength(1));
  });

  test('where to fetch a price is read as Beancount’s own tools write it', () {
    List<String> read(String text) => [for (final ref in PriceRef.parse(text)) '$ref'];
    expect(read('USD:twelvedata/ACME'), ['USD:twelvedata/ACME']);
    expect(read('USD:a/ACME:NYSE,b.c/ACM SGD:d/X'), ['USD:a/ACME:NYSE', 'USD:b.c/ACM', 'SGD:d/X']);
    for (final wrong in ['', 'ACME', 'USD:ACME', 'usd:a/B', 'USD:a/']) {
      expect(read(wrong), isEmpty, reason: wrong);
    }
  });

  group('of several ways', () {
    final on = Day(2030, 3, 31);
    PricePoint point(String of, String number, String currency, Day day, PriceOrigin origin) =>
        PricePoint(of, Decimal.parse(number), currency, day, origin: origin);
    Quote? worth(List<PricePoint> points, String of) => Prices(
      points,
      assets: Assets.of(const []),
      splits: Splits.of(Book.of(const [])),
    ).of(of, currency: 'SGD', on: on);
    final rate = point('USD', '1.35', 'SGD', Day(2030, 3, 29), PriceOrigin.fetched);

    test('a share says nothing about a currency', () {
      final quote = worth([
        rate,
        point('ACME', '135', 'SGD', on, PriceOrigin.statement),
        point('ACME', '85', 'USD', on, PriceOrigin.trade),
      ], 'USD');
      expect(quote!.number, Decimal.parse('1.35'));
    });

    test('what a person typed counts, also in another currency', () {
      final quote = worth([
        rate,
        point('ACME', '200', 'SGD', on, PriceOrigin.statement),
        point('ACME', '100', 'USD', on, PriceOrigin.entered),
      ], 'ACME');
      expect(quote!.number, Decimal.parse('135'));
    });

    test('a share can be worth nothing any more, but not because it was a gift', () {
      final before = point('ACME', '50', 'SGD', Day(2030, 3, 1), PriceOrigin.statement);
      Decimal after(PriceOrigin origin) =>
          worth([before, point('ACME', '0', 'SGD', on, origin)], 'ACME')!.number;
      expect(after(PriceOrigin.statement).isZero, isTrue);
      expect(after(PriceOrigin.trade), Decimal.parse('50'));
    });
  });
}
