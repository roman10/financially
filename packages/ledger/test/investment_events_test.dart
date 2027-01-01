/// Share splits, and units that moved from one account to another.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _broker = 'Assets:Kestrel:1234', _other = 'Assets:Heron:9999';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Split split(String day, int now, int before, {String of = 'KITE'}) =>
      Split(of, Day.parse(day), now: d('$now'), before: d('$before'));
  StatedSplit stated(String day, int now, int before, {bool isInRows = false}) =>
      StatedSplit(split(day, now, before), isInRows: isInRows);
  UnitsMoved moved(String day, String units) =>
      UnitsMoved('KITE', Day.parse(day), d(units), from: _broker, to: _other);

  StatementRow buy(String day, String money, String units, String price) =>
      row(day, money, 'Buy', trade: trade(units, 'KITE', price));
  StatementFile trades(
    String name,
    List<StatementRow> rows, {
    List<StatedSplit> splits = const [],
  }) => file(name, [statement(rows, splits: splits)]);

  /// `Assets:Kestrel 30 KITE {33.33 from 2026-01-05}`, with the cost in cents.
  List<String> lots([Ledger? of]) => [
    for (final Holding(:account, :number, :currency, :lot) in (of ?? ledger).book.holdings())
      if (lot != null)
        '$account ${number.trimmed} $currency {${lot.cost.withScale(2)} from ${lot.day.iso}}',
  ];
  Iterable<Transaction> events([Ledger? of]) => (of ?? ledger).entries
      .whereType<Transaction>()
      .where((entry) => entry.head.meta.containsKey('investment'));
  void expectSound([Ledger? of]) {
    expect((of ?? ledger).book.problems.map((problem) => problem.message), isEmpty);
    expect((of ?? ledger).settle(), isNull);
  }

  final january = trades('january.csv', [buy('2026-01-05', '-100.00', '10', '10.00')]);
  final march = trades('march.csv', [
    row('2026-03-05', '60.00', 'Sell', trade: trade('-15', 'KITE', '4.00')),
  ]);

  group('A share split', () {
    test('gives other units for the same cost and the same day', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 3, 1));
      expect(lots(), ['$_broker 30 KITE {3.33 from 2026-01-05}']);
      expect(events().single.narration, 'Share split, 3 for 1');
      expectSound();
    });

    test('is the whole cost, to the last digit', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 3, 1));
      final sums = <String, Decimal>{};
      for (final Posting(:number, :currency, :cost) in events().single.postings) {
        final (amount, unit) = cost == null
            ? (number!, currency!)
            : (number! * cost.perUnit!, cost.currency!);
        sums[unit] = (sums[unit] ?? Decimal.zero) + amount;
      }
      expect(sums.values.every((sum) => sum.isZero), isTrue);
      expect(Investments.of(ledger.book).positions.single.cost.withScale(2), d('100.00'));
    });

    test('counts for the trades after it, also in a file that comes later', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 2, 1));
      ledger.importStatements([march]);
      expect(ledger.fileProblems, isEmpty);
      expect(lots(), ['$_broker 5 KITE {5.00 from 2026-01-05}']);
      expectSound();
    });

    test('is worked out again when a purchase before it comes later', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 2, 1));
      ledger.importStatements([
        trades('older.csv', [buy('2025-12-05', '-32.00', '4', '8.00')]),
      ]);
      expect(lots(), [
        '$_broker 8 KITE {4.00 from 2025-12-05}',
        '$_broker 20 KITE {5.00 from 2026-01-05}',
      ]);
      expectSound();
    });

    test('is before everything else on its day', () {
      ledger.importStatements([
        january,
        trades('same.csv', [buy('2026-02-01', '-5.00', '1', '5.00')]),
      ]);
      ledger.record('Split', split('2026-02-01', 2, 1));
      expect(lots(), [
        '$_broker 20 KITE {5.00 from 2026-01-05}',
        '$_broker 1 KITE {5.00 from 2026-02-01}',
      ]);
    });

    test('can leave fewer units', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 1, 4));
      expect(lots(), ['$_broker 2.5 KITE {40.00 from 2026-01-05}']);
      expectSound();
    });

    test('that can’t be divided exactly leaves all units there to sell', () {
      ledger.importStatements([
        trades('buys.csv', [
          for (final day in ['05', '06', '07']) buy('2026-01-$day', '-10.00', '1', '10.00'),
        ]),
      ]);
      ledger.record('Split', split('2026-02-01', 1, 3));
      ledger.importStatements([
        trades('all.csv', [
          row('2026-03-05', '45.00', 'Sell', trade: trade('-1', 'KITE', '45.00')),
        ]),
      ]);
      expect(lots(), isEmpty);
      expectSound();
    });

    test('of units that cost nothing is still one', () {
      final book = Book.of(
        parseBeancount('''
2026-01-01 open Assets:Broker "FIFO"
2026-01-05 * "Gift"
  Assets:Broker  10 KITE {0 USD}
2026-02-01 * "Split"
  Assets:Broker  -10 KITE {0 USD, 2026-01-05}
  Assets:Broker  20 KITE {0 USD, 2026-01-05}
''').entries.map((entry) => entry.value),
      );
      expect(book.problems, isEmpty);
      expect(Splits.of(book).ofCommodity('KITE'), hasLength(1));
    });

    test('that is written once for each account counts once', () {
      final book = Book.of(
        parseBeancount('''
2026-01-01 open Assets:Broker "FIFO"
2026-01-01 open Assets:Other "FIFO"
2026-01-01 open Equity:Opening
2026-01-05 * "Before"
  Assets:Broker  10 KITE {6 USD}
  Assets:Other  5 KITE {6 USD}
  Equity:Opening
2026-02-01 * "Split"
  Assets:Broker  -10 KITE {6 USD, 2026-01-05}
  Assets:Broker  30 KITE {2 USD, 2026-01-05}
2026-02-01 * "Split at the other broker"
  Assets:Other  -5 KITE {6 USD, 2026-01-05}
  Assets:Other  15 KITE {2 USD, 2026-01-05}
''').entries.map((entry) => entry.value),
      );
      expect(book.problems, isEmpty);
      expect(
        Splits.of(book)
            .unitsFor('KITE', from: Day.parse('2026-01-31'), to: Day.parse('2026-02-01')),
        d('3'),
      );
    });

    test('whose lots a person changed isn’t called a row that no file shows', () {
      ledger.importStatements([january]);
      ledger.record('Split', split('2026-02-01', 2, 1));
      final made = events().single;
      ledger
        ..save('Edit', [
          edited(
            made,
            postings: [
              made.postings.first,
              Posting(
                _broker,
                number: d('25'),
                currency: 'KITE',
                cost: CostSpec(perUnit: d('4'), currency: 'SGD', day: Day.parse('2026-01-05')),
              ),
            ],
          ),
        ])
        ..settle();
      expect(lots(), ['$_broker 25 KITE {4.00 from 2026-01-05}']);
      expect(ledger.fileProblems, isEmpty);
    });

    test('of something that the ledger doesn’t have is refused, and nothing is saved', () {
      ledger.importStatements([january]);
      for (final wrong in [split('2026-02-01', 2, 1, of: 'HERON'), split('2026-01-01', 2, 1)]) {
        expect(() => ledger.record('Split', wrong), throwsArgumentError);
      }
      expect(events(), isEmpty);
      expect(ledger.changes.all('investment-event'), isEmpty);
    });

    test('can be undone, deleted, and said again', () {
      ledger.importStatements([january]);
      final batch = ledger.record('Split', split('2026-02-01', 2, 1))!;
      expect(ledger.record('Split', split('2026-02-01', 2, 1)), isNull);
      ledger
        ..undo(batch.id)
        ..settle();
      expect(events(), isEmpty);
      expect(lots(), ['$_broker 10 KITE {10.00 from 2026-01-05}']);

      ledger.record('Split', split('2026-02-01', 2, 1));
      ledger
        ..delete('Deleted', [events().single.id!])
        ..settle();
      expect(events(), isEmpty);
      ledger.record('Split', split('2026-02-01', 3, 1));
      expect(lots(), ['$_broker 30 KITE {3.33 from 2026-01-05}']);
      expectSound();
    });

    test('is in every account that has some, and in none that hasn’t', () {
      ledger.importStatements([january]);
      ledger.record('Move', moved('2026-01-10', '4'));
      ledger.record('Split', split('2026-02-01', 2, 1));
      expect(lots(), [
        '$_other 8 KITE {5.00 from 2026-01-05}',
        '$_broker 12 KITE {5.00 from 2026-01-05}',
      ]);
      expect(events(), hasLength(2));
      expectSound();
    });
  });

  group('A split that a file tells of', () {
    final old = trades(
      'sold.csv',
      [row('2026-01-20', '20.00', 'Sell', trade: trade('-1', 'KITE', '20.00'))],
      splits: [stated('2026-02-01', 20, 1)],
    );
    // As they are since the split.
    final since = trades('released.csv', [
      buy('2026-01-05', '-20.00', '40', '0.50'),
      buy('2026-02-10', '-10.00', '10', '1.00'),
    ]);
    const right = [
      '$_broker 20 KITE {0.50 from 2026-01-05}',
      '$_broker 10 KITE {1.00 from 2026-02-10}',
    ];

    test('puts the rows of the others in the units of their day', () {
      ledger.importStatements([old, since]);
      expect(ledger.fileProblems, isEmpty);
      expect(lots(), right);
      final bought = ledger.entries.whereType<Transaction>().first;
      expect(bought.postings.first.number, d('2'));
      expect(bought.postings.first.cost!.perUnit, d('10'));
      expectSound();
    });

    test('is the same in whatever order the files come, and goes with its file', () {
      ledger.importStatements([since]);
      expect(lots().first, '$_broker 40 KITE {0.50 from 2026-01-05}');
      final batch = ledger.importStatements([old]).batch!;
      expect(lots(), right);
      ledger
        ..undo(batch.id)
        ..settle();
      expect(events(), isEmpty);
      expect(lots().first, '$_broker 40 KITE {0.50 from 2026-01-05}');
      expectSound();
    });

    test('doesn’t make two trades of one that another download has in new units', () {
      StatementRow sold(String units, String price) =>
          row('2026-01-20', '20.00', 'Sell', trade: trade(units, 'KITE', price));
      // Read before files told of splits.
      ledger.importStatements([
        since,
        trades('first.csv', [sold('-20', '1.00')]),
      ]);
      final before = events().length, sales = ledger.entries.whereType<Transaction>().length;
      ledger.importStatements([
        trades('second.csv', [sold('-1', '20.00')], splits: [stated('2026-02-01', 20, 1)]),
      ]);
      expect(ledger.fileProblems, isEmpty);
      expect(before, 0);
      expect(ledger.entries.whereType<Transaction>(), hasLength(sales + 1));
      expect(lots(), right);
      expectSound();
    });

    test('is known from the file with new units alone too', () {
      ledger.importStatements([
        trades(
          'released.csv',
          [buy('2026-01-05', '-20.00', '40', '0.50')],
          splits: [stated('2026-02-01', 20, 1, isInRows: true)],
        ),
      ]);
      expect(events().single.postings.first.number, d('-2'));
      expect(lots(), ['$_broker 40 KITE {0.50 from 2026-01-05}']);
      expectSound();
    });

    test('counts once if a person says it too, on the day that they say', () {
      ledger.importStatements([old, since]);
      ledger.record('Split', split('2026-02-03', 20, 1));
      expect(events().single.day.iso, '2026-02-03');
      expect(lots(), right);
      expectSound();
    });

    test('isn’t added to one that a person wrote', () {
      ledger.importStatements([old, since]);
      final text = ledger.exportBeancount(ids: false);
      expect(text, contains('investment: "split"'));
      final read = Book.of(parseBeancount(text).entries.map((entry) => entry.value));
      expect(read.problems, isEmpty);
    });

    test('isn’t added next to one that came from a Beancount file', () {
      final folder = Directory.systemTemp.createTempSync('split');
      addTearDown(() => folder.deleteSync(recursive: true));
      final mine = File('${folder.path}/mine.beancount')
        ..writeAsStringSync('''
2026-01-01 open $_broker "FIFO"
2026-01-01 open Equity:Opening
2026-01-02 * "Before"
  $_broker  4 KITE {10.00 USD}
  Equity:Opening
2026-02-02 * "Split"
  $_broker  -4 KITE {10.00 USD, 2026-01-02}
  $_broker  80 KITE {0.50 USD, 2026-01-02}
''');
      ledger
        ..importBeancount(mine.path)
        ..importStatements([old]);
      expect(events(), isEmpty);
      expect(Splits.of(ledger.book).ofCommodity('KITE'), hasLength(1));
    });

    test('that a person deleted stays away', () {
      ledger.importStatements([old]);
      ledger.importStatements([since]);
      ledger
        ..delete('Deleted', [events().single.id!])
        ..settle();
      expect(events(), isEmpty);
      ledger.importStatements([march]);
      expect(events(), isEmpty);
      ledger.record('Split', split('2026-02-01', 20, 1));
      expect(events(), hasLength(1));
    });

    test('keeps what a person did to a row that was saved in the new units', () {
      final before = trades('sold.csv', [
        buy('2026-01-05', '-20.00', '40', '0.50'),
        row('2026-01-20', '20.00', 'Sell', trade: trade('-20', 'KITE', '1.00')),
      ]);
      ledger.importStatements([before]);
      final sale = ledger.entries.whereType<Transaction>().last;
      ledger.save('Edit', [edited(sale, narration: 'For the boat')]);
      ledger.importStatements([
        trades(
          'sold.csv',
          [
            buy('2026-01-05', '-20.00', '2', '10.00'),
            row('2026-01-20', '20.00', 'Sell', trade: trade('-1', 'KITE', '20.00')),
          ],
          splits: [stated('2026-02-01', 20, 1)],
        ),
      ]);
      expect(
        ledger.entries.whereType<Transaction>().map((entry) => entry.narration),
        contains('For the boat'),
      );
      expect(lots(), ['$_broker 20 KITE {0.50 from 2026-01-05}']);
      expectSound();
    });
  });

  test('A file whose old units nobody has told of is right once a person tells of the split', () {
    ledger.importStatements([
      january,
      file(
        'march.csv',
        [
          statement([row('2026-01-20', '20.00', 'Sell', trade: trade('-1', 'KITE', '20.00'))]),
        ],
        problems: const [Problem(StatementFile.oldUnits, 'Some units are old.', line: 4)],
      ),
    ]);
    expect(ledger.bankAccounts.single.hasOldUnits, isTrue);
    expect(ledger.fileProblems, hasLength(1));
    ledger.record('Split', split('2026-02-01', 5, 1));
    expect(ledger.bankAccounts.single.hasOldUnits, isFalse);
    expect(ledger.fileProblems, isEmpty);
    // The other file has them as they are since: 2 units until then, and 1 was sold.
    expect(lots(), ['$_broker 5 KITE {10.00 from 2026-01-05}']);
  });

  group('Units that moved', () {
    test('keep their cost and their day, and the first to come go first', () {
      ledger.importStatements([
        january,
        trades('later.csv', [buy('2026-01-10', '-60.00', '5', '12.00')]),
      ]);
      ledger.record('Move', moved('2026-02-01', '12'));
      expect(lots(), [
        '$_other 10 KITE {10.00 from 2026-01-05}',
        '$_other 2 KITE {12.00 from 2026-01-10}',
        '$_broker 3 KITE {12.00 from 2026-01-10}',
      ]);
      expect(
        ledger.entries.whereType<Open>().singleWhere((open) => open.account == _other).booking,
        'FIFO',
      );
      expectSound();
    });

    test('can be sold where they went', () {
      ledger.importStatements([january]);
      ledger.record('Move', moved('2026-02-01', '10'));
      final sold = file('heron.csv', [
        statement(
          [row('2026-03-01', '80.00', 'Sell', trade: trade('-4', 'KITE', '20.00'))],
          bank: 'Heron',
          number: '700009999',
          ledgerAccount: 'Assets:Heron',
        ),
      ]);
      final result = ledger.importStatements([sold]);
      expect(result.files.single.problems, isEmpty);
      expect(lots(), ['$_other 6 KITE {10.00 from 2026-01-05}']);
      final dealings = Investments.of(ledger.book).positions.expand((p) => p.dealings);
      expect(dealings.singleWhere((one) => one.isOut).gain, d('40'));
      expectSound();
    });

    test('have to be there', () {
      ledger.importStatements([january]);
      expect(
        () => ledger.record('Move', moved('2026-02-01', '11')),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            startsWith('Only 10 of the 11 KITE that moved were in $_broker on 2026-02-01'),
          ),
        ),
      );
    });

    test('are left out with a problem once they aren’t there any more', () {
      final batch = ledger.importStatements([january]).batch!;
      ledger.record('Move', moved('2026-02-01', '10'));
      ledger
        ..undo(batch.id)
        ..settle();
      expect(events(), isEmpty);
      expect(ledger.fileProblems.single.code, 'event-impossible');
      final (id: _, :event, :why) = ledger.eventsLeftOut.single;
      expect(event, isA<UnitsMoved>());
      expect(why, startsWith('None of the 10 KITE'));
      ledger.importStatements([january]);
      expect(ledger.fileProblems, isEmpty);
      expect(ledger.eventsLeftOut, isEmpty);
      expect(lots(), ['$_other 10 KITE {10.00 from 2026-01-05}']);
      // It can be taken away while it is left out too.
      final again = Ledger.inMemory();
      addTearDown(again.close);
      final first = again.importStatements([january]).batch!;
      again
        ..record('Move', moved('2026-02-01', '10'))
        ..undo(first.id)
        ..settle()
        ..delete('Removed', [again.eventsLeftOut.single.id])
        ..settle();
      expect(again.fileProblems, isEmpty);
      again.importStatements([january]);
      expect(again.entries.whereType<Transaction>(), hasLength(1));
    });
  });

  test('What needs units from a purchase that a person deleted is refused', () {
    ledger.importStatements([january]);
    ledger
      ..delete('Deleted', [ledger.entries.whereType<Transaction>().single.id!])
      ..settle();
    expect(lots(), isEmpty);
    expect(() => ledger.record('Move', moved('2026-02-01', '10')), throwsArgumentError);
    expect(() => ledger.record('Split', split('2026-02-01', 3, 1)), throwsArgumentError);
    expect(ledger.eventsLeftOut, isEmpty);
  });

  test('A move whose purchase a person deleted later is listed as left out', () {
    ledger.importStatements([january]);
    final purchase = ledger.entries.whereType<Transaction>().single.id!;
    ledger
      ..record('Move', moved('2026-02-01', '10'))
      ..delete('Deleted', [purchase])
      ..settle();
    expect(lots(), isEmpty);
    expect(ledger.eventsLeftOut, hasLength(1));
  });

  test('A move that a person changed is left out too once its units aren’t there', () {
    final batch = ledger.importStatements([january]).batch!;
    ledger.record('Move', moved('2026-02-01', '10'));
    ledger
      ..save('Edit', [edited(events().single, narration: 'To Heron')])
      ..undo(batch.id)
      ..settle();
    expect(events(), isEmpty);
    expect(ledger.eventsLeftOut, hasLength(1));
    ledger.importStatements([january]);
    expect(events().single.narration, 'To Heron');
    expect(lots(), ['$_other 10 KITE {10.00 from 2026-01-05}']);
    expectSound();
  });

  test('A move between accounts that got one name on two devices doesn’t break the ledger', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importStatements([january]);
    ledger.record('Move', moved('2026-02-01', '4'));
    exchange(ledger, other);
    ledger.renameAccount(_broker, 'Assets:Shares');
    other.renameAccount(_other, 'Assets:Shares');
    exchange(ledger, other);
    for (final one in [ledger, other]) {
      one.settle();
      expect(one.entries, isNotEmpty);
      expect(one.fileProblems, isA<List<Problem>>());
    }
  });

  test('Two devices agree, whoever says it', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importStatements([january]);
    exchange(ledger, other);
    ledger.record('Split', split('2026-02-01', 2, 1));
    other.record('Split', split('2026-02-01', 2, 1));
    ledger.record('Move', moved('2026-02-10', '6'));
    exchange(ledger, other);
    for (final one in [ledger, other]) {
      one.settle();
    }
    exchange(ledger, other);
    expectSound(ledger);
    expectSound(other);
    expect(lots(other), lots());
    expect(lots(), [
      '$_other 6 KITE {5.00 from 2026-01-05}',
      '$_broker 14 KITE {5.00 from 2026-01-05}',
    ]);
  });

  test('One split that two devices were told of with different days counts once', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importStatements([january]);
    exchange(ledger, other);
    ledger.record('Split', split('2026-02-02', 2, 1));
    other.record('Split', split('2026-01-30', 2, 1));
    exchange(ledger, other);
    ledger.settle();
    exchange(ledger, other);
    other.settle();
    for (final one in [ledger, other]) {
      expectSound(one);
      expect(lots(one), ['$_broker 20 KITE {5.00 from 2026-01-05}']);
    }
    final made = ledger.entries.whereType<Transaction>().singleWhere(
      (entry) => entry.day == Day.parse('2026-01-30'),
    );
    expect(
      () => ledger.record('Split', split('2026-02-01', 2, 1)),
      throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('2026-01-30'))),
    );
    // Neither of them is left.
    ledger
      ..delete('Deleted', [made.id!])
      ..settle();
    expect(lots(), ['$_broker 10 KITE {10.00 from 2026-01-05}']);
  });

  test('A note about old units needs only the split that it is about', () {
    ledger.importStatements([
      StatementFile(
        name: 'both.csv',
        bytes: january.bytes,
        format: january.format,
        statements: [
          for (final Statement(:account, :currency, :proof, :rows) in january.statements)
            Statement(
              account: account,
              currency: currency,
              proof: proof,
              rows: [
                ...rows,
                row('2026-01-06', '-30.00', 'Buy', line: 9, trade: trade('3', 'HERON', '10.00')),
              ],
            ),
        ],
        problems: const [Problem(StatementFile.oldUnits, 'Some units are old.', line: 20)],
      ),
    ]);
    expect(ledger.fileProblems.map((one) => one.code), [StatementFile.oldUnits]);
    ledger.record('Split', split('2026-02-01', 2, 1));
    expect(ledger.fileProblems, isEmpty);
  });

  test('An event that this version doesn’t know is refused', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    other.changes.commit('Later', [
      const Change('investment-event', 'x', {'type': 'from-a-later-version', 'commodity': 'KITE'}),
    ]);
    expect(
      () => ledger.receive(other.changes.since(ledger.changes.known)),
      throwsA(isA<NewerVersionException>()),
    );
  });

  test('An export holds everything, and comes back the same', () {
    ledger.importStatements([january]);
    ledger
      ..record('Split', split('2026-02-01', 3, 1))
      ..record('Move', moved('2026-02-10', '7'));
    final text = ledger.exportBeancount();
    final book = Book.of(
      parseBeancount(text).entries.map((entry) => entry.value),
      settings: ledger.settings,
    );
    expect(book.problems, isEmpty);
    expect(Splits.of(book).ofCommodity('KITE').single.now, d('3'));
    expect(
      Splits.of(book).unitsFor('KITE', from: Day.parse('2026-01-31'), to: Day.parse('2026-02-01')),
      d('3'),
    );
  });
}
