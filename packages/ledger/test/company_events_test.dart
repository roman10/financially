/// Mergers, spin-offs, rights to buy more shares, and units that are gone.
library;

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _broker = 'Assets:Kestrel:1234', _bank = 'Assets:Osprey:7777';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  StatementRow buy(String day, String money, String units, String price, {String of = 'KITE'}) =>
      row(day, money, 'Buy', trade: trade(units, of, price));
  final january = file('january.csv', [
    statement([
      buy('2026-01-05', '-100.00', '10', '10.00'),
      buy('2026-01-06', '-60.00', '5', '12.00'),
    ]),
  ]);

  Merger merger({
    String day = '2026-02-02',
    String? cash,
    String price = '30',
    String to = _bank,
  }) => Merger(
    'KITE',
    Day.parse(day),
    into: 'HERON',
    now: d('1'),
    before: d('3'),
    cash: cash == null ? null : MergerCash(AmountValue(d(cash), 'SGD'), to: to, newPrice: d(price)),
  );
  SpinOff spinOff({String day = '2026-02-02', String part = '0.2', String into = 'WREN'}) =>
      SpinOff('KITE', Day.parse(day), into: into, now: d('1'), before: d('5'), costPart: d(part));

  List<String> lots([Ledger? of]) => [
    for (final Holding(:account, :number, :currency, :lot) in (of ?? ledger).book.holdings())
      if (lot != null)
        '$account ${number.trimmed} $currency {${lot.cost.withScale(2)} from ${lot.day.iso}}',
  ];
  Decimal? balance(String account, [String currency = 'SGD']) =>
      ledger.book.balances()[account]?[currency];
  Map<String, String> gains() => {
    for (final Position(:commodity, :dealings) in Investments.of(ledger.book).positions)
      commodity:
          '${dealings.where((one) => one.isOut).fold(Decimal.zero, (sum, one) => sum + one.gain!).withScale(2)}',
  };
  void expectSound([Ledger? of]) {
    expect((of ?? ledger).book.problems.map((problem) => problem.message), isEmpty);
    expect((of ?? ledger).fileProblems.map((problem) => problem.message), isEmpty);
    expect((of ?? ledger).settle(), isNull);
  }

  Matcher refuses(String text) =>
      throwsA(isA<ArgumentError>().having((e) => '${e.message}', 'message', contains(text)));
  Transaction made(String type) =>
      ledger.entries.whereType<Transaction>().singleWhere((entry) => eventIn(entry) == type);

  group('A merger', () {
    setUp(() => ledger.importStatements([january]));

    test('gives units of the other company for the same cost and day, and is no gain', () {
      ledger.record('Merger', merger());
      expect(lots(), [
        '$_broker 3.33333333 HERON {30.00 from 2026-01-05}',
        '$_broker 1.66666667 HERON {36.00 from 2026-01-06}',
      ]);
      final positions = Investments.of(ledger.book).positions;
      expect(positions.expand((one) => one.dealings).map((one) => one.kind).toSet(), {
        DealingKind.bought,
        DealingKind.moved,
      });
      final heron = positions.singleWhere((one) => one.commodity == 'HERON');
      expect(heron.cost.withScale(2), d('160.00'));
      expect(gains(), {'KITE': '0.00', 'HERON': '0.00'});
      expectSound();
    });

    test('with money is a sale of the part that the money was for', () {
      // 5 HERON at 30 are worth 150, so that 50 is a quarter of everything.
      ledger.record('Merger', merger(cash: '50.00'));
      expect(lots(), [
        '$_broker 3.33333333 HERON {22.50 from 2026-01-05}',
        '$_broker 1.66666667 HERON {27.00 from 2026-01-06}',
      ]);
      expect(gains(), {'KITE': '10.00', 'HERON': '0.00'});
      expect(balance(_bank), d('50.00'));
      expect(balance('Assets:In-Transit') ?? Decimal.zero, Decimal.zero);
      expect(balance('Income:Capital-Gains')!.withScale(2), d('-10.00'));
      expectSound();
    });

    test('has the money once when the bank shows it, before or after', () {
      final bank = file('bank.csv', [
        statement(
          [row('2026-02-04', '50.00', 'KESTREL PAYOUT')],
          number: '900007777',
          bank: 'Osprey',
          ledgerAccount: 'Assets:Osprey',
        ),
      ]);
      ledger.importStatements([bank]);
      ledger.record('Merger', merger(cash: '50.00'));
      expect(balance(_bank), d('50.00'));
      expect(ledger.typedMatches, hasLength(1));
      expectSound();

      final later = Ledger.inMemory();
      addTearDown(later.close);
      later.importStatements([january]);
      later.record('Merger', merger(cash: '50.00'));
      later.importStatements([bank]);
      expect(later.typedMatches, hasLength(1));
      expect(later.book.balances()[_bank]?['SGD'], d('50.00'));
      expectSound(later);

      // The row stays, and is to review again.
      ledger.delete('Deleted', [made(Merger.kind).id!]);
      ledger.settle();
      expect(ledger.typedMatches, isEmpty);
      expect(balance(_bank), d('50.00'));
      // With the 160 for both purchases, which no bank has shown.
      expect(balance('Income:To-Review'), d('-210.00'));
      expect(lots(), hasLength(2));
      expect(lots().first, contains('KITE'));
    });

    test('is worked out again when an older purchase comes, and gone when undone', () {
      final batch = ledger.record('Merger', merger(cash: '50.00'))!;
      ledger.importStatements([
        file('december.csv', [
          statement([buy('2025-12-05', '-27.00', '3', '9.00')]),
        ]),
      ]);
      expect(lots(), hasLength(3));
      expect(balance(_bank), d('50.00'));
      expectSound();
      ledger
        ..undo(batch.id)
        ..settle();
      expect(lots().every((lot) => lot.contains('KITE')), isTrue);
      expect(balance(_bank), isNull);
      expect(balance('Assets:In-Transit') ?? Decimal.zero, Decimal.zero);
    });

    test('keeps its money when a person gives it other lots, and loses it when deleted', () {
      ledger.record('Merger', merger(cash: '50.00'));
      final Transaction(:id, :head, :flag, :narration, :postings) = made(Merger.kind);
      ledger.save('Changed', [
        Transaction(
          head,
          flag: flag,
          narration: narration,
          postings: [
            for (final posting in postings)
              if (posting.currency == 'HERON')
                Posting(
                  posting.account,
                  number: posting.number,
                  currency: 'OWL',
                  cost: posting.cost,
                )
              else
                posting,
          ],
        ),
      ]);
      ledger.settle();
      expect(balance(_bank), d('50.00'));
      ledger
        ..delete('Deleted', [id!])
        ..settle();
      expect(balance(_bank), isNull);
    });

    test('has its money again when a person deletes it and records it once more', () {
      ledger.record('Merger', merger(cash: '50.00'));
      ledger
        ..delete('Deleted', [made(Merger.kind).id!])
        ..settle()
        ..record('Merger', merger(cash: '60.00'));
      expect(balance(_bank), d('60.00'));
      expect(balance('Assets:In-Transit') ?? Decimal.zero, Decimal.zero);
      expectSound();
    });

    test('with money can follow units that left without saying what they had cost', () {
      ledger.save('Given', [
        Transaction(
          Head(Day.parse('2026-01-20')),
          narration: 'Gift',
          postings: [
            Posting(_broker, number: d('-3'), currency: 'KITE', cost: const CostSpec()),
            const Posting('Expenses:Gifts'),
          ],
        ),
      ]);
      ledger
        ..settle()
        ..record('Merger', merger(cash: '50.00'));
      expect(balance(_bank), d('50.00'));
      expect(balance(_broker, 'HERON'), d('4'));
      expectSound();
    });

    test('has money that nobody is asked about, also once the bank shows it', () {
      ledger.importStatements([
        file('bank.csv', [
          statement(
            [row('2026-02-04', '50.00', 'KESTREL PAYOUT')],
            number: '900007777',
            bank: 'Osprey',
            ledgerAccount: 'Assets:Osprey',
          ),
        ]),
      ]);
      ledger.record('Merger', merger(cash: '50.00'));
      expect(ledger.typedMatches, hasLength(1));
      expect(ledger.questions, isEmpty);
      final later = Ledger.inMemory();
      addTearDown(later.close);
      later
        ..importStatements([january])
        ..record('Merger', merger(cash: '50.00'));
      expect(later.questions, isEmpty);
    });

    test('that makes no sense is refused', () {
      expect(() => ledger.record('Merger', merger(day: '2026-01-02')), refuses('has no KITE'));
      expect(
        () => ledger.record(
          'Merger',
          Merger(
            'KITE',
            Day.parse('2026-02-02'),
            into: 'HERON',
            now: d('1'),
            before: d('3'),
            cash: MergerCash(AmountValue(d('5'), 'USD'), to: _bank, newPrice: d('1')),
          ),
        ),
        refuses('has its cost in SGD'),
      );
      expect(
        () => Merger('KITE', Day(2026, 2, 2), into: 'KITE', now: d('1'), before: d('2')),
        refuses('Say which other'),
      );
      expect(
        () => Merger('KITE', Day(2026, 2, 2), into: 'my co', now: d('1'), before: d('2')),
        refuses('can’t be a code'),
      );
      ledger.record('Merger', merger());
      expect(() => ledger.record('Merger', merger(day: '2026-02-04')), refuses('this merger of'));
    });
  });

  group('A spin-off', () {
    setUp(() => ledger.importStatements([january]));

    test('takes its part of the cost along, and the old units stay', () {
      ledger.record('Spin-off', spinOff());
      expect(lots(), [
        '$_broker 10 KITE {8.00 from 2026-01-05}',
        '$_broker 5 KITE {9.60 from 2026-01-06}',
        '$_broker 2 WREN {10.00 from 2026-01-05}',
        '$_broker 1 WREN {12.00 from 2026-01-06}',
      ]);
      expect(gains(), {'KITE': '0.00', 'WREN': '0.00'});
      expect(Splits.of(ledger.book).ofCommodity('KITE'), isEmpty);
      expectSound();
      ledger.importStatements([
        file('march.csv', [
          statement([row('2026-03-05', '30.00', 'Sell', trade: trade('-2', 'WREN', '15.00'))]),
        ]),
      ]);
      expect(gains(), {'KITE': '0.00', 'WREN': '10.00'});
      expectSound();
    });

    test('leaves units with many digits as they are', () {
      ledger
        ..importStatements([
          file('coins.csv', [
            statement([buy('2026-01-05', '-11.11', '0.123456789012', '90.00', of: 'COIN')]),
          ]),
        ])
        ..record(
          'Spin-off',
          SpinOff(
            'COIN',
            Day.parse('2026-02-02'),
            into: 'WREN',
            now: d('1'),
            before: d('1'),
            costPart: d('0.1'),
          ),
        );
      expect(balance(_broker, 'COIN'), d('0.123456789012'));
      expect(Splits.of(ledger.book).ofCommodity('COIN'), isEmpty);
    });

    test('counts once if two devices were told of it with different days', () {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      exchange(ledger, other);
      ledger.record('Spin-off', spinOff());
      other.record('Spin-off', spinOff(day: '2026-01-30'));
      exchange(ledger, other);
      ledger.settle();
      exchange(ledger, other);
      other.settle();
      for (final one in [ledger, other]) {
        expect(lots(one).where((lot) => lot.contains('WREN')), hasLength(2));
        expectSound(one);
      }
    });

    test('needs a part of the cost that can be', () {
      expect(() => spinOff(part: '1'), refuses('less than 100%'));
      expect(() => spinOff(part: '-0.1'), refuses('at least 0%'));
    });
  });

  group('Rights', () {
    RightsUsed used({String units = '3', String currency = 'SGD'}) => RightsUsed(
      'KITE-R',
      Day.parse('2026-02-20'),
      d(units),
      account: _broker,
      into: 'KITE',
      got: d('3'),
      paid: AmountValue(d('24.00'), currency),
      from: _bank,
    );
    setUp(() => ledger.importStatements([january]));

    test('that were given cost nothing, and shares bought with them what was paid', () {
      ledger.record('Rights', spinOff(part: '0', into: 'KITE-R'));
      expect(lots(), hasLength(4));
      expect(lots().where((lot) => lot.contains('KITE-R')), [
        '$_broker 2 KITE-R {0.00 from 2026-01-05}',
        '$_broker 1 KITE-R {0.00 from 2026-01-06}',
      ]);
      expectSound();
      ledger.record('Used', used());
      expect(lots(), [
        '$_broker 10 KITE {10.00 from 2026-01-05}',
        '$_broker 5 KITE {12.00 from 2026-01-06}',
        '$_broker 3 KITE {8.00 from 2026-02-20}',
      ]);
      expect(balance(_bank), d('-24.00'));
      expect(balance('Assets:In-Transit') ?? Decimal.zero, Decimal.zero);
      expect(gains().values.toSet(), {'0.00'});
      expectSound();
    });

    test('that were bought are a part of what the shares cost', () {
      ledger.importStatements([
        file('february.csv', [
          statement([buy('2026-02-10', '-6.00', '3', '2.00', of: 'KITE-R')]),
        ]),
      ]);
      ledger.record('Used', used());
      expect(lots().last, '$_broker 3 KITE {10.00 from 2026-02-20}');
      expect(gains().values.toSet(), {'0.00'});
      expectSound();
    });

    test('have to be there, and in the currency that was paid', () {
      expect(() => ledger.record('Used', used()), refuses('None of the 3 KITE-R that were used'));
      ledger.record('Rights', spinOff(part: '0', into: 'KITE-R'));
      expect(() => ledger.record('Used', used(units: '4')), refuses('Only 3 of the 4 KITE-R'));
      expect(() => ledger.record('Used', used(currency: 'USD')), refuses('has its cost in SGD'));
    });

    test('can’t be used if some of them left without saying which', () {
      ledger
        ..record('Rights', spinOff(part: '0', into: 'KITE-R'))
        ..save('Given', [
          Transaction(
            Head(Day.parse('2026-02-10')),
            narration: 'Gift',
            postings: [
              Posting(_broker, number: d('-2'), currency: 'KITE-R', cost: const CostSpec()),
              const Posting('Expenses:Gifts'),
            ],
          ),
        ])
        ..settle();
      expect(() => ledger.record('Used', used()), refuses('Only 1 of the 3 KITE-R'));
      expect(balance(_bank), isNull);
    });

    test('that nobody used are gone without a loss if they cost nothing', () {
      ledger.record('Rights', spinOff(part: '0', into: 'KITE-R'));
      ledger.record(
        'Gone',
        UnitsExpired('KITE-R', Day.parse('2026-03-01'), d('3'), account: _broker),
      );
      expect(lots(), hasLength(2));
      expect(gains(), {'KITE': '0.00', 'KITE-R': '0.00'});
      expectSound();
    });
  });

  test('Units that are gone lose what they had cost', () {
    ledger.importStatements([january]);
    ledger.record('Gone', UnitsExpired('KITE', Day.parse('2026-03-01'), d('12'), account: _broker));
    expect(lots(), ['$_broker 3 KITE {12.00 from 2026-01-06}']);
    expect(gains(), {'KITE': '-124.00'});
    expect(balance('Income:Capital-Gains'), d('124.00'));
    expectSound();
  });

  test('An export holds everything, and Beancount agrees', () {
    ledger.importStatements([january]);
    ledger
      ..record('Rights', spinOff(part: '0', into: 'KITE-R'))
      ..record('Spin-off', spinOff(day: '2026-02-03', part: '0.35'))
      ..record('Merger', merger(day: '2026-02-20', cash: '47.31', price: '29.87'));
    expectSound();
    final text = ledger.exportBeancount();
    final book = Book.of(
      parseBeancount(text).entries.map((entry) => entry.value),
      settings: ledger.settings,
    );
    expect(book.problems, isEmpty);
    expect(book.holdings().length, ledger.book.holdings().length);
  });
}
