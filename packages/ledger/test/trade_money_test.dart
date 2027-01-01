/// A broker's list of trades and its account statement are about the same money, which counts once.
/// Also what the broker says an account holds, and what it calls that.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Ledger another([List<StatementFile> files = const []]) {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    for (final file in files) {
      other.importStatements([file]);
    }
    return other;
  }

  StatementImport import(List<StatementFile> files) => ledger.importStatements(files);
  List<T> all<T extends Entry>([Ledger? from]) => (from ?? ledger).entries.whereType<T>().toList();
  List<String> problems([Ledger? from]) => [
    for (final problem in [...(from ?? ledger).fileProblems, ...(from ?? ledger).book.problems])
      problem.code,
  ];
  const account = 'Assets:Kestrel:1234';
  String held(String currency, [Ledger? from]) =>
      '${(from ?? ledger).book.balances()[account]?[currency]}';
  List<String> postings(Transaction t) => [
    for (final Posting(:account, :number, :currency, :cost) in t.postings)
      '$account ${number ?? '?'} ${currency ?? '?'}${cost == null ? '' : ' at cost'}',
  ];

  Matcher isText(String text) => isA<TextValue>().having((value) => value.text, 'text', text);

  StatementRow buy({
    String number = '7000000001',
    String day = '2026-01-06',
    String? money = '-60.50',
    String units = '10',
  }) => row(
    day,
    money,
    'Kites Inc.',
    reference: number,
    trade: Trade(
      commodity: 'US0000000011',
      quantity: d(units),
      isPaidHere: true,
      name: 'Kites Inc.',
    ),
  );
  StatementFile tradesOf(List<StatementRow> rows, [String name = 'trades.xlsx']) =>
      file(name, [statement(rows)]);
  final trades = tradesOf([buy()]);

  /// The money of the trade is two rows: the shares and a tax.
  StatementFile cashOf(List<StatementRow> rows, {String closing = '39.50'}) => file('cash.csv', [
    statement(
      rows,
      stated: [
        StatedBalance(Day.parse('2026-01-01'), d('0')),
        StatedBalance(Day.parse('2026-02-01'), d(closing)),
      ],
    ),
  ]);
  final paid = row('2026-01-06', '-60.00', 'Shares KITE:xnys 7000000001');
  final tax = row('2026-01-06', '-0.50', 'Tax KITE:xnys 7000000001');
  final deposit = row('2026-01-05', '100.00', 'DEPOSIT 7000');
  final cash = cashOf([deposit, paid, tax]);

  group('The money of a trade that is also in the account statement', () {
    test('is in one transaction with its units, whichever file comes first', () {
      import([trades, cash]);
      final [_, trade] = all<Transaction>();
      expect(postings(trade), ['$account 10 US0000000011 at cost', '$account -60.50 SGD']);
      expect((held('SGD'), held('US0000000011')), ('39.50', '10'));
      expect(problems(), isEmpty);
      // Nobody is asked what it was for.
      expect(ledger.questions, hasLength(1));
      for (final files in [
        [trades, cash],
        [cash, trades],
      ]) {
        final other = another(files);
        expect(saved(other), saved(ledger));
        expect(problems(other), isEmpty);
      }
      expect(import([cash, trades]).batch, isNull);
    });

    test('counts from the list of trades until the statement is there', () {
      import([trades]);
      expect(held('SGD'), '-60.50');
      expect(all<Transaction>(), hasLength(1));
    });

    test('is that of the statement if the list of trades doesn’t say it', () {
      import([
        cash,
        tradesOf([buy(money: null)]),
      ]);
      expect((held('SGD'), held('US0000000011')), ('39.50', '10'));
      expect(problems(), isEmpty);
    });

    test('comes back when either import is undone', () {
      final first = import([cash]).batch!, onlyCash = saved(ledger);
      final second = import([trades]).batch!, both = saved(ledger);
      expect(ledger.undo(second.id).skipped, isEmpty);
      ledger.settle();
      expect(saved(ledger), onlyCash);
      import([trades]);
      expect(saved(ledger), both);
      ledger.undo(first.id);
      ledger.settle();
      expect(saved(ledger), saved(another([trades])));
    });

    test('has every row and every file as its evidence', () {
      import([cash, trades]);
      final trade = all<Transaction>().last;
      expect(
        ledger.evidenceFor(trade.id!).map((evidence) => evidence.fileName),
        unorderedEquals(['cash.csv', 'cash.csv', 'trades.xlsx']),
      );
    });

    test('takes along what a person wrote about it', () {
      import([cash]);
      final money = all<Transaction>().firstWhere((t) => t.narration == paid.text);
      ledger.save('Edit', [
        edited(money, narration: 'My first kites', tags: ['kites']),
      ]);
      final before = saved(ledger), batch = import([trades]).batch!;
      final trade = all<Transaction>().last;
      expect(trade.narration, 'My first kites');
      expect(trade.head.tags, ['kites']);
      expect((held('SGD'), held('US0000000011')), ('39.50', '10'));
      ledger.undo(batch.id);
      ledger.settle();
      expect(saved(ledger), before);
    });

    test('is the same on two devices that each have one of the files', () {
      final other = another([trades]);
      import([cash]);
      exchange(ledger, other);
      ledger.settle();
      other.settle();
      exchange(ledger, other);
      expect(saved(ledger), saved(other));
      expect(saved(ledger), saved(another([cash, trades])));
    });

    test('is the same after a trip through a Beancount file', () {
      import([cash]);
      final folder = Directory.systemTemp.createTempSync('trade_money');
      addTearDown(() => folder.deleteSync(recursive: true));
      String export(String name) =>
          (File('${folder.path}/$name')..writeAsStringSync(ledger.exportBeancount())).path;
      final onlyCash = export('cash.beancount');
      import([trades]);
      final both = export('both.beancount'), text = ledger.exportBeancount();
      for (final path in [onlyCash, both]) {
        final other = another()..importBeancount(path);
        other.importStatements([cash, trades]);
        expect(all<Transaction>(other), hasLength(2), reason: path);
        expect(held('SGD', other), '39.50');
        expect(other.exportBeancount(), text);
      }
    });

    test('stays for itself if it isn’t sure, and still counts once', () {
      final money = all<Transaction>(another([cash])).firstWhere((t) => t.narration == paid.text);
      void given(Ledger to, List<Posting> postings) =>
          to.save('Edit', [edited(money, postings: postings)]);
      Posting own(String number) => Posting(account, number: d(number), currency: 'SGD');
      final cases = <String, (List<StatementFile>, void Function(Ledger)?, String units)>{
        'This says 61.00 SGD for the trade, but the account’s own rows for it come to 60.50 SGD': (
          [
            cash,
            tradesOf([buy(money: '-61.00')]),
          ],
          null,
          '10',
        ),
        'moved on 2026-01-06 and not on the day of the trade': (
          [
            cash,
            tradesOf([buy(day: '2026-01-05')]),
          ],
          null,
          '10',
        ),
        'isn’t clear which money': (
          [
            cashOf([deposit, row('2026-01-06', '-60.50', 'Shares 7000000001 7000000002')]),
            tradesOf([buy(), buy(number: '7000000002')]),
          ],
          null,
          '20',
        ),
        'You changed or deleted the transaction': (
          [cash, trades],
          (to) => given(to, [
            own('-60.00'),
            Posting('Expenses:Kites', number: d('60.00'), currency: 'SGD'),
          ]),
          '10',
        ),
        'You already added units to the transaction with the money for this trade. So this trade was '
            'left out.': (
          [cash, trades],
          (to) => given(to, [
            Posting(
              account,
              number: d('10'),
              currency: 'US0000000011',
              cost: CostSpec(total: d('60.00'), currency: 'SGD'),
            ),
            own('-60.00'),
          ]),
          '10',
        ),
      };
      cases.forEach((why, it) {
        final (files, change, units) = it;
        final other = another([files.first]);
        change?.call(other);
        other.importStatements(files.sublist(1));
        expect((held('SGD', other), held('US0000000011', other)), ('39.50', units), reason: why);
        final said = other.fileProblems.map((problem) => '${problem.code} ${problem.message}');
        expect(said, contains(allOf(startsWith('trade-money-apart'), contains(why))));
        // What was decided before stays when nothing changes.
        final before = saved(other);
        other.settle();
        expect(saved(other), before);
      });
    });

    test('counts once if the units can’t be booked', () {
      final sale = row(
        '2026-01-06',
        '60.50',
        'Kites Inc.',
        reference: '7000000001',
        trade: Trade(
          commodity: 'US0000000011',
          quantity: d('-10'),
          isPaidHere: true,
          name: 'Kites Inc.',
        ),
      );
      import([
        cashOf([
          deposit,
          row('2026-01-06', '61.00', 'Shares KITE:xnys 7000000001'),
          tax,
        ], closing: '160.50'),
        tradesOf([sale]),
      ]);
      expect((held('SGD'), held('US0000000011')), ('160.50', 'null'));
      expect(problems(), ['sale-without-purchase']);
      expect(ledger.fileProblems.single.message, startsWith('This sale of 10 Kites Inc. is more'));
    });

    test('isn’t found by a number that is too short, or one in another account', () {
      for (final files in [
        [
          cash,
          tradesOf([buy(number: '7000', money: '-1.00')]),
        ],
        [
          cash,
          file('trades.xlsx', [
            statement([buy()], number: '700009999'),
          ]),
        ],
      ]) {
        expect(all<Transaction>(another(files)), hasLength(4));
      }
    });
  });

  group('What a file says an account holds', () {
    StatementFile holdings(StatedHoldings held, [String name = 'portfolio.pdf']) =>
        file(name, [statement([], holdings: held)]);

    test('gives prices and names', () {
      import([
        trades,
        holdings(holding('2026-01-31', [('10', 'US0000000011', '66.67', 'Kites Incorporated')])),
      ]);
      expect(
        [for (final p in all<Price>()) '${p.day.iso} ${p.currency} ${p.number} ${p.quote}'],
        ['2026-01-31 US0000000011 6.667 SGD'],
      );
      final Commodity(:day, :currency, :head) = all<Commodity>().single;
      // Its latest name counts, from the first day.
      expect((day.iso, currency), ('2026-01-06', 'US0000000011'));
      expect(head.meta[nameOfCommodity], isText('Kites Incorporated'));
      expect(problems(), isEmpty);
    });

    test('has the shortest price that gives what it was worth', () {
      for (final (units, worth, price) in [
        ('224', '2324.38', '10.3767'),
        ('3', '10.00', '3.333'),
        ('1000', '8256.71', '8.25671'),
        ('20', '106.64', '5.332'),
      ]) {
        final other = another([
          holdings(holding('2026-01-31', [(units, 'KITE', worth, null)])),
        ]);
        expect('${all<Price>(other).single.number}', price);
        expect(all<Commodity>(other), isEmpty);
      }
    });

    test('is the price of the account with more units if two differ', () {
      final files = [
        holdings(holding('2026-01-31', [('3', 'KITE', '10.00', null)])),
        file('other.pdf', [
          statement(
            [],
            number: '700009999',
            holdings: holding('2026-01-31', [('300', 'KITE', '1001.00', null)]),
          ),
        ]),
      ];
      import(files);
      expect('${all<Price>().single.number}', '3.33667');
      expect(saved(another([...files.reversed])), saved(ledger));
    });

    test('goes when the import is undone', () {
      final batch = import([
        holdings(holding('2026-01-31', [('3', 'KITE', '10.00', 'Kites')])),
      ]).batch!;
      ledger.undo(batch.id);
      ledger.settle();
      expect(ledger.entries, isEmpty);
    });

    test('doesn’t name what a person or another file has named', () {
      final folder = Directory.systemTemp.createTempSync('trade_money');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = (File(
        '${folder.path}/a.beancount',
      )..writeAsStringSync('2020-01-01 commodity US0000000011\n  name: "Mine"\n')).path;
      for (final isFirst in [true, false]) {
        final other = another();
        if (isFirst) other.importBeancount(path);
        other.importStatements([trades]);
        if (!isFirst) other.importBeancount(path);
        other.settle();
        expect(all<Commodity>(other).single.head.meta['name'], isText('Mine'));
      }
    });

    test('is compared with the ledger, once for each difference', () {
      List<String> said(List<StatementFile> files) => [
        for (final problem in another(files).fileProblems)
          if (problem.code == BookProblem.unitsWrong) '${problem.source}: ${problem.message}',
      ];
      StatementFile month(int month, String units, {bool isComplete = true}) => holdings(
        holding('2026-0$month-28', [
          if (units != '0') (units, 'US0000000011', '66.67', null),
        ], isComplete: isComplete),
        '$month.pdf',
      );
      expect(said([trades, month(1, '10'), month(2, '10')]), isEmpty);
      expect(said([trades, month(1, '12'), month(2, '12'), month(3, '9')]), [
        '1.pdf: By this file, $account held 2 Kites Inc. more at the end of 2026-01-28 than the '
            'ledger has. Import the files with those trades, or add what is missing yourself.',
        '3.pdf: By this file, $account held 1 Kites Inc. less at the end of 2026-03-28 than the '
            'ledger has. Import the files with those trades, or add what is missing yourself.',
      ]);
      // Put right by a later one, so that only the first is off.
      expect(said([trades, month(1, '12'), month(2, '10')]), hasLength(1));
      expect(said([trades, month(1, '0')]), hasLength(1));
      expect(said([trades, month(1, '0', isComplete: false)]), isEmpty);
    });
  });
}
