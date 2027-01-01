import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

/// What the screen about investments says.
void main() {
  final today = Day(2030, 6, 10);
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  void add(String text) {
    final folder = Directory.systemTemp.createTempSync('gains');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')
      ..writeAsStringSync('''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Broker "FIFO"
2030-01-01 open Assets:Other "FIFO"
2030-01-01 open Expenses:Fees
2030-01-01 open Income:Gains
2030-01-01 open Income:Dividends
2030-01-01 open Equity:Opening
$text''');
    ledger.importBeancount(file.path);
    expect(ledger.book.problems, isEmpty);
  }

  InvestmentsShown shown({Day? on}) =>
      InvestmentsQuery(today: on ?? today).answer(LedgerNow(ledger));
  List<String?> gain(GainShown gain) => [
    for (final money in [gain.onHeld, gain.onSold, gain.dividends, gain.fees, gain.afterFees])
      money?.signed,
  ];
  List<String> dealings(InvestmentShown one) => [
    for (final DealingShown(:text, :gain) in one.dealings)
      gain == null ? text : '$text ${gain.signed}',
  ];

  const kites = '''
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {100.00 SGD}
  Expenses:Fees  5.00 SGD
  Assets:Cash
2030-02-07 * "Buy more elsewhere"
  Assets:Other  10 KITE {110.00 SGD}
  Assets:Cash
2030-03-07 * "Sell"
  Assets:Broker  -4 KITE {} @ 130.00 SGD
  Expenses:Fees  3.00 SGD
  Assets:Cash
  Income:Gains  -120.00 SGD
2030-06-01 price KITE 120.00 SGD
''';

  test('a purchase with a detail of its own called investment still gives a price', () {
    add('''
2030-01-07 * "Buy"
  investment: "long-term"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
''');
    expect(shown().held.single.worth?.text, r'S$900.00');
  });

  test('one investment in two accounts is one, with all that happened to it', () {
    add(kites);
    final InvestmentsShown(:held, :sold, :totals, :withoutCost) = shown();
    final one = held.single;
    expect([...sold, ...withoutCost], isEmpty);
    expect(
      (one.units, one.cost.text, one.worth?.text),
      (Decimal.parse('16'), r'S$1,700.00', r'S$1,920.00'),
    );
    final all = [r'+S$220.00', r'+S$120.00', r'S$0.00', r'−S$8.00', r'+S$332.00'];
    expect(gain(one.gain), all);
    expect(gain(totals.single.gain), all);
    expect(dealings(one), [
      r'Sold 4 for S$520.00 +S$120.00',
      r'Bought 10 for S$1,100.00',
      r'Bought 10 for S$1,000.00',
    ]);
    final opened = (one.dealings.first.opens as TransactionsPlace).entryId!;
    expect(ledger.entry(opened)!.day, Day(2030, 3, 7));
    expect((one.price?.text, one.isPaidPrice, one.isOldPrice), (r'S$120.00', false, false));
    expect(one.averageCost?.text, r'S$106.25');
    final early = 'Return in 154 days';
    expect((one.returned?.label, totals.single.returned?.label), (early, early));
    expect((one.returned?.text, one.returned?.isGain), (totals.single.returned?.text, true));
    final later = shown(on: Day(2031, 6, 10)).held.single.returned!;
    expect(later.label, 'Return a year');
    expect(shown(on: Day(2029, 12, 31)).isEmpty, isTrue);
  });

  test('a return is written like an amount, and a cost isn’t cut off', () {
    expect(
      [
        for (final rate in [0.0841, -0.05, 12.5, -0.0001]) percent(rate),
      ],
      ['+8.4%', '−5.0%', '+1,250.0%', '0.0%'],
    );
    add('''
2030-01-07 * "Buy"
  Assets:Broker  3 KITE @@ 10.00 SGD
  Equity:Opening
2030-01-07 * "Buy"
  Assets:Broker  2 WREN {1.23456 SGD}
  Assets:Cash
''');
    expect(shown().held.single.averageCost?.text, r'S$1.2346');
    add('''
2030-01-07 * "Buy"
  Assets:Broker  1000000 PLUME {0.00001234 SGD}
  Assets:Cash
''');
    final plume = shown().held.singleWhere((one) => one.code == 'PLUME');
    expect(plume.averageCost?.text, r'S$0.00001234');
  });

  test('without a price of its own, what was paid last counts, and it says so', () {
    add(kites.substring(0, kites.indexOf('2030-06-01')));
    final one = shown().held.single;
    expect((one.price?.text, one.isPaidPrice, one.isOldPrice), (r'S$130.00', true, true));
  });

  test('nothing in another currency is added up, and a fee in one takes the rate of its day', () {
    add('''
$kites
2030-01-08 * "Buy"
  Assets:Broker  10 HERON {50.00 USD}
  Assets:Cash  -500.00 USD
  Expenses:Fees  13.00 SGD
  Assets:Cash  -13.00 SGD
2030-01-08 price USD 1.30 SGD
2030-06-01 price USD 1.00 SGD
2030-06-01 price HERON 51.00 USD
''');
    final InvestmentsShown(:held, :totals) = shown();
    expect(held.map((one) => one.name), ['KITE', 'HERON']);
    expect(totals.map((total) => total.currency).toSet(), {'SGD', 'USD'});
    expect(gain(held.last.gain), [r'+US$10.00', r'US$0.00', r'US$0.00', r'−US$10.00', r'US$0.00']);
  });

  test('a split, a move and a dividend in shares are told, and only the dividend is a gain', () {
    add('''
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
2030-02-07 * "Three for one"
  Assets:Broker  -10 KITE {90.00 SGD, 2030-01-07}
  Assets:Broker  30 KITE {30.00 SGD, 2030-01-07}
2030-03-07 * "Move"
  Assets:Broker  -30 KITE {}
  Assets:Other  30 KITE {30.00 SGD, 2030-01-07}
2030-04-07 * "Dividend"
  Assets:Other  1 KITE {31.00 SGD}
  Income:Dividends
2030-06-01 price KITE 30.00 SGD
''');
    final one = shown().held.single;
    expect(dealings(one), [
      r'Got 1, worth S$31.00, as a dividend',
      '30 moved from Broker to Other',
      '10 became 30',
      r'Bought 10 for S$900.00',
    ]);
    expect(gain(one.gain), [r'−S$1.00', r'S$0.00', r'+S$31.00', r'S$0.00', r'+S$30.00']);
  });

  test('a dividend counts for the investment that it names, at the rate of its day', () {
    add('''
2030-01-02 commodity XK0000000001
  name: "Heron Fund"
2030-01-08 * "Buy"
  Assets:Broker  10 XK0000000001 {50.00 USD}
  Assets:Cash
2030-02-08 * "DIVIDEND HERON FUND 10 UNITS"
  Assets:Cash  13.00 SGD
  Income:Dividends
2030-03-08 * "Dividend"
  Assets:Cash  4.00 SGD
  Income:Dividends
2030-02-08 price USD 1.30 SGD
2030-06-01 price XK0000000001 50.00 USD
''');
    final InvestmentsShown(:held, :dividendsApart) = shown();
    expect(gain(held.single.gain), [
      r'US$0.00',
      r'US$0.00',
      r'+US$10.00',
      r'US$0.00',
      r'+US$10.00',
    ]);
    expect(dealings(held.single), [r'Dividend of S$13.00', r'Bought 10 for US$500.00']);
    // Nobody can tell what paid the other.
    expect(dividendsApart.map((money) => money.text), [r'S$4.00']);
  });

  test('what isn’t known is said, and left out of the total', () {
    add('''
$kites
2030-05-07 * "Sell first"
  Assets:Broker  -5 WREN {40.00 SGD}
  Assets:Cash
2030-05-08 * "From before"
  Assets:Broker  3 KITE
  Equity:Opening
''');
    final InvestmentsShown(:held, :totals, :withoutCost) = shown();
    final wren = held.singleWhere((one) => one.code == 'WREN');
    expect((wren.wasShort, wren.gain.afterFees), (true, null));
    expect(totals.single.without, ['WREN']);
    expect(totals.single.gain.afterFees!.signed, r'+S$332.00');
    // Three of them came without a cost.
    expect(withoutCost, ['KITE']);
  });

  test('a home and money aren’t investments', () {
    AddAsset(
      name: 'Bedok flat',
      kind: AssetKind.property,
      units: '1',
      worth: '850000',
      day: '3 Mar 2030',
      currency: 'SGD',
      today: today,
    ).make(LedgerNow(ledger), (_) {});
    expect(shown().isEmpty, isTrue);
  });

  test('the demo’s broker file gives the gains that its trades have', () {
    final demo = Demo()..fill(ledger);
    final InvestmentsShown(:held, :totals) = shown(on: demo.today);
    final kite = held.single;
    expect(kite.dealings.where((one) => one.text.startsWith('Sold')), hasLength(1));
    final GainShown(:onHeld, :onSold, :dividends, :fees, :afterFees) = kite.gain;
    expect(dividends!.amount, Decimal.zero);
    expect(afterFees!.amount, onHeld!.amount + onSold!.amount + fees!.amount);
    // All the money that moved, and what is left.
    final position = Investments.of(ledger.book).positions.single;
    final proceeds = position.dealings
        .where((one) => one.isOut)
        .fold(Decimal.zero, (sum, one) => sum + one.gain! - one.cost);
    final paid = position.dealings
        .where((one) => !one.isOut)
        .fold(Decimal.zero, (sum, one) => sum + one.cost);
    expect(afterFees.amount, kite.worth!.amount + proceeds - paid + fees.amount);
    expect(totals.single.without, isEmpty);
  });

  test('a merger, a spin-off and rights are told once each, with what was gained', () {
    add('''
2030-01-01 commodity HERON
  name: "Heron Group"
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
''');
    void record(LedgerChange<Message> change, String said) => expect(
      change.make(LedgerNow(ledger), (_) {}),
      isA<Message>().having((message) => message.text, 'text', said),
    );
    record(
      RecordSpinOff(
        'KITE',
        into: 'kite-r',
        units: '1',
        before: '2',
        percent: '0',
        day: '1 Feb 2030',
        today: today,
      ),
      'KITE gave KITE-R',
    );
    record(
      RecordRightsUsed(
        'KITE-R',
        units: '4',
        into: 'KITE',
        got: '2',
        paid: '100.00',
        currency: 'SGD',
        account: 'Assets:Broker',
        from: 'Assets:Other',
        day: '1 Mar 2030',
        today: today,
      ),
      '2\u00a0KITE bought with KITE-R',
    );
    record(
      RecordExpiry('KITE-R', units: '1', account: 'Assets:Broker', day: '2 Mar 2030', today: today),
      '1\u00a0KITE-R gone',
    );
    // 6 of Heron are worth 600, so that 200 is a quarter.
    record(
      RecordMerger(
        'KITE',
        into: 'heron group',
        units: '1',
        before: '2',
        cash: '200',
        price: '100',
        currency: 'SGD',
        to: 'Assets:Other',
        day: '1 May 2030',
        today: today,
      ),
      'KITE became Heron Group',
    );
    final InvestmentsShown(:held, :sold) = shown();
    expect(
      {for (final one in held) one.code: dealings(one)},
      {
        'HERON': ['Merger, 1 HERON for 2 KITE'],
      },
    );
    expect(
      {for (final one in sold) one.code: dealings(one)},
      {
        'KITE': [
          r'Merger, 1 HERON for 2 KITE −S$50.00',
          '2 KITE bought with 4 KITE-R',
          r'Bought 10 for S$900.00',
        ],
        'KITE-R': [
          '1 KITE-R gone, worth nothing',
          '2 KITE bought with 4 KITE-R',
          '1 KITE-R given for 2 KITE',
        ],
      },
    );
    // A quarter of 1,000 is what the money was for.
    expect(held.single.cost.text, r'S$750.00');
    expect(ledger.book.problems, isEmpty);
    final rows = TransactionsQuery(
      const TransactionFilter(),
      today: today,
    ).answer(LedgerNow(ledger)).rows;
    expect(
      rows.map((row) => row.purpose),
      containsAll(['Merger', 'Used rights', 'Worthless', 'Spin-off']),
    );
    expect(
      () => RecordExpiry(
        'HERON',
        units: '50',
        account: 'Assets:Broker',
        day: '2 May 2030',
        today: today,
      ).make(LedgerNow(ledger), (_) {}),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          startsWith('Only 6 of the 50 Heron Group that are gone were in Broker on 2 May 2030'),
        ),
      ),
    );
  });

  test('a merger is listed too if nothing says what it was', () {
    add('''
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
2030-05-01 *
  investment: "merger"
  Assets:Broker  -10 KITE {90.00 SGD}
  Assets:Broker  10 HERON {90.00 SGD, 2030-01-07}
''');
    expect(dealings(shown().held.single), ['Merger']);
  });

  test('a merger that somebody wrote without saying so is told in words that are true', () {
    add('''
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
2030-05-01 * "Became"
  Assets:Broker  -10 KITE {90.00 SGD}
  Assets:Broker  5 HERON {180.00 SGD}
''');
    final InvestmentsShown(:held, :sold) = shown();
    expect(dealings(held.single), ['5 came for another investment']);
    expect(dealings(sold.single).first, '10 became another investment');
  });

  test('what new shares were worth isn’t left out silently without the money', () {
    add('''
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {90.00 SGD}
  Assets:Cash
''');
    expect(
      () => RecordMerger(
        'KITE',
        into: 'HERON',
        units: '1',
        before: '2',
        price: '100',
        currency: 'SGD',
        to: 'Assets:Other',
        day: '1 May 2030',
        today: today,
      ).make(LedgerNow(ledger), (_) {}),
      throwsFormatException,
    );
  });

  test('a reason names an investment with a short code, and changes no other word', () {
    add('''
2030-01-01 commodity T
  name: "Tern Foods"
2030-02-07 * "Buy"
  Assets:Broker  10 T {10.00 SGD}
  Assets:Cash
''');
    expect(
      () => RecordSplit(
        'T',
        units: '2',
        before: '1',
        day: '1 Feb 2030',
        today: today,
      ).make(LedgerNow(ledger), (_) {}),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          'The ledger has no Tern Foods from before 1 Feb 2030.',
        ),
      ),
    );
  });
}
