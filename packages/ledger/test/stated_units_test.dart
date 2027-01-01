/// A list of what an account holds can have units that no trade brought there, and names that only its
/// bank uses.
library;

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  const pension = 'Assets:Kestrel:Pension:5678', broker = 'Assets:Kestrel:Broker:1234';

  StatementRow buy(String day, String units, String commodity, String money, [String? heldIn]) =>
      row(
        day,
        money,
        'Buy',
        trade: Trade(
          commodity: commodity,
          quantity: d(units),
          heldIn: heldIn ?? 'Assets:Kestrel:Pension',
        ),
      );
  StatementFile trades(List<StatementRow> rows, [String name = 'trades.csv']) =>
      file(name, [statement(rows, ledgerAccount: 'Assets:Kestrel:Broker')]);

  StatedHolding listed(String code, String units, String cost, {String? worth}) => StatedHolding(
    commodity: 'KESTREL-$code',
    ownCode: code,
    units: d(units),
    cost: d(cost),
    worth: d(worth ?? cost),
    name: '$code Trust',
  );
  StatementFile list(
    String day,
    List<StatedHolding> all, {
    List<StatementRow> rows = const [],
    String number = '800005678',
  }) => file('$number $day.pdf', [
    statement(
      rows,
      number: number,
      ledgerAccount: 'Assets:Kestrel:Pension',
      holdings: StatedHoldings(Day.parse(day), all),
    ),
  ]);

  void import(List<StatementFile> files, [Ledger? into]) =>
      (into ?? ledger).importStatements(files);
  Ledger another() {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    return other;
  }

  Map<String, String> held(String account, [Ledger? from]) => {
    for (final MapEntry(:key, :value)
        in ((from ?? ledger).book.balances()[account] ?? const <String, Decimal>{}).entries)
      if (key != 'SGD' && !value.isZero) key: '${value.trimmed}',
  };
  Decimal money(String account) => ledger.book.balances()[account]?['SGD']?.trimmed ?? Decimal.zero;
  List<Transaction> stated([Ledger? from]) => [
    for (final entry in (from ?? ledger).entries.whereType<Transaction>())
      if ((from ?? ledger).isStated(entry.id!)) entry,
  ];
  String written(Transaction entry) => [
    '${entry.day.iso} ${entry.flag} ${entry.narration}',
    for (final Posting(:account, :number, :currency, :cost) in entry.postings)
      '$account $number $currency${switch (cost) {
        CostSpec(:final total?) => ' {{$total}}',
        CostSpec(:final perUnit?) => ' {$perUnit}',
        _ => '',
      }}',
  ].join(' | ');
  Transaction at(String day, String text) => ledger.entries.whereType<Transaction>().singleWhere(
    (entry) => entry.day.iso == day && entry.narration == text,
  );
  List<String> problems() => [
    for (final problem in [...ledger.fileProblems, ...ledger.book.problems]) problem.message,
  ];

  /// Ten kites for the pension account, which paid for them on the next day.
  final kites = trades([buy('2026-01-06', '10', 'KITES', '-60.50')]);
  final paid = row('2026-01-07', '-60.50', 'PUR OF 10 KTS');
  final january = list('2026-01-31', [listed('KTS', '10', '60.50')], rows: [paid]);

  test('the rows that nobody explained pay for units that a list has more of', () {
    import([
      kites,
      january,
      list(
        '2026-02-28',
        [listed('KTS', '16', '105.50', worth: '160')],
        rows: [
          row('2026-02-05', '4.20', 'DIVIDEND'),
          row('2026-02-10', '-30.00', 'ACCEPT 4 RTS'),
          row('2026-02-10', '-20.00', 'APPLY 5 RTS'),
          row('2026-02-20', '5.00', 'REJECT 3 RTS'),
        ],
      ),
    ]);
    expect(stated().map(written), [
      '2026-02-20 * 6 KTS Trust arrived | $pension 6 KITES {{45.00}} | Assets:In-Transit -45.00 SGD',
    ]);
    expect(held(pension), {'KITES': '16'});
    expect(money('Assets:In-Transit'), Decimal.zero);
    expect(problems(), isEmpty);
    for (final (day, text) in [
      ('2026-02-10', 'ACCEPT 4 RTS'),
      ('2026-02-10', 'APPLY 5 RTS'),
      ('2026-02-20', 'REJECT 3 RTS'),
    ]) {
      final paying = at(day, text);
      expect(paying.flag, '*');
      expect(ledger.unitsPaidBy(paying.id!)?.id, stated().single.id);
    }
    expect(at('2026-02-05', 'DIVIDEND').flag, '!');
    expect(ledger.unitsPaidBy(at('2026-02-05', 'DIVIDEND').id!), isNull);
    // What the bank says they are worth is a price of what the trades call them.
    expect(
      [
        for (final Price(:currency, :number, :day) in ledger.entries.whereType<Price>())
          '${day.iso} $currency $number',
      ],
      ['2026-01-31 KITES 6.05', '2026-02-28 KITES 10'],
    );
    expect(ledger.entries.whereType<Commodity>().map((c) => c.currency), ['KITES']);
  });

  test('units that cost nothing came for free', () {
    import([
      kites,
      january,
      list('2026-02-28', [listed('KTS', '11', '60.50')]),
    ]);
    expect(stated().map(written), ['2026-02-28 * 1 KTS Trust arrived | $pension 1 KITES {0}']);
    expect(problems(), isEmpty);
  });

  test('what the first list has more of was there before, and later somebody has to say', () {
    import([
      kites,
      list('2026-01-31', [listed('KTS', '15', '99.50')], rows: [paid]),
    ]);
    // Its name is clear from the text of the row that paid for ten.
    expect(stated().map(written), [
      '2026-01-31 * 5 KTS Trust from before | $pension 5 KITES {{39.00}} | '
          'Equity:Opening-Balances -39.00 SGD',
    ]);
    import([
      list('2026-02-28', [listed('KTS', '17', '120.00')]),
    ]);
    expect(
      stated().map(written).last,
      '2026-02-28 ! 2 KTS Trust arrived | $pension 2 KITES {{20.50}} | '
      'Income:To-Review -20.50 SGD',
    );
    expect(held(pension), {'KITES': '17'});
  });

  test('a name is known by what the units cost, if just one investment cost as much', () {
    final both = trades([
      buy('2026-01-06', '10', 'KITES', '-60.50'),
      buy('2026-01-08', '20', 'LAMPS', '-90.00'),
      buy('2026-01-09', '20', 'DRUMS', '-70.00'),
    ]);
    // The rows show which account paid, but don’t name anything.
    final rows = [
      row('2026-01-07', '-60.50', 'PURCHASE'),
      row('2026-01-09', '-90.00', 'PURCHASE'),
      row('2026-01-10', '-70.00', 'PURCHASE'),
    ];
    import([
      both,
      list('2026-01-31', [
        listed('LMP', '22', '90.00'),
        listed('KTS', '10', '60.51'),
        listed('DRM', '20', '70.00'),
      ], rows: rows),
    ]);
    expect(held(pension), {'KITES': '10', 'LAMPS': '22', 'DRUMS': '20'});
    expect(problems(), isEmpty);
  });

  test('names that aren’t clear are left out, and a person is told once', () {
    import([
      trades([
        buy('2026-01-06', '10', 'KITES', '-60.00'),
        buy('2026-01-08', '10', 'LAMPS', '-60.00'),
      ]),
      list(
        '2026-01-31',
        [listed('LMP', '10', '60.00'), listed('KTS', '10', '60.00')],
        rows: [row('2026-01-07', '-60.00', 'PURCHASE'), row('2026-01-09', '-60.00', 'PURCHASE')],
      ),
      list('2026-02-28', [listed('LMP', '10', '60.00'), listed('KTS', '10', '60.00')]),
    ]);
    expect(stated(), isEmpty);
    expect(held(pension), {'KITES': '10', 'LAMPS': '10'});
    expect(problems(), [
      startsWith('This file has LMP Trust, KTS Trust in $pension, and it isn’t clear which'),
    ]);
    expect(ledger.entries.whereType<Price>(), isEmpty);
  });

  test('units in the account of a broker aren’t added again where the broker says they are', () {
    import([
      kites,
      // Either could be the pension account that the broker means.
      list('2026-01-31', [listed('KTS', '10', '60.50')]),
      list('2026-01-31', [], number: '800009999'),
    ]);
    expect(held(broker), {'KITES': '10'});
    expect(held(pension), isEmpty);
    expect(problems(), [contains('KTS Trust in $pension, and it isn’t clear which')]);
  });

  test('without any trades, an investment has the name that the bank gives it', () {
    import([january]);
    expect(stated().map(written), [
      '2026-01-07 * 10 KTS Trust arrived | $pension 10 KESTREL-KTS {{60.50}} | '
          'Assets:In-Transit -60.50 SGD',
    ]);
    // The file with the trade says more.
    import([kites]);
    expect(stated(), isEmpty);
    expect(held(pension), {'KITES': '10'});
    expect(held(broker), isEmpty);
    expect(problems(), isEmpty);
    expect(money('Assets:In-Transit'), Decimal.zero);
  });

  test('a row that a person filed, or one of several that fit, pays for nothing', () {
    final rows = [row('2026-02-10', '-45.00', 'RTS'), row('2026-02-11', '-45.00', 'RTS AGAIN')];
    final february = list('2026-02-28', [listed('KTS', '16', '105.50')], rows: rows);
    import([kites, january, february]);
    expect(stated().single.postings.last.account, 'Income:To-Review');
    final other = at('2026-02-11', 'RTS AGAIN');
    ledger.categorise({other.id!: 'Expenses:Fees'});
    expect(written(stated().single), startsWith('2026-02-10 * 6 KTS Trust arrived'));
    ledger.categorise({at('2026-02-10', 'RTS').id!: 'Expenses:Fees'});
    expect(stated().single.postings.last.account, 'Income:To-Review');
    expect(money('Expenses:Fees'), d('90'));
  });

  test('a person can delete them, and then the rows that paid are open again', () {
    final february = list(
      '2026-02-28',
      [listed('KTS', '16', '105.50')],
      rows: [row('2026-02-10', '-45.00', 'RTS')],
    );
    import([kites, january, february]);
    expect(at('2026-02-10', 'RTS').flag, '*');
    ledger
      ..delete('Delete', [stated().single.id!])
      ..settle();
    expect(held(pension), {'KITES': '10'});
    expect(at('2026-02-10', 'RTS').flag, '!');
    import([
      list('2026-03-31', [listed('KTS', '16', '105.50')]),
    ]);
    expect(held(pension), {'KITES': '10'});
    expect(money('Assets:In-Transit'), Decimal.zero);
  });

  test('a list from before a trade was settled brings no units and no worry', () {
    import([
      kites,
      january,
      trades([buy('2026-02-26', '5', 'KITES', '-40.00')], 'more.csv'),
      list('2026-02-28', [listed('KTS', '10', '60.50')]),
    ]);
    expect(stated(), isEmpty);
    expect(problems(), isEmpty);
    import([
      list(
        '2026-03-31',
        [listed('KTS', '15', '100.50')],
        rows: [row('2026-03-02', '-40.00', 'PUR OF 5 KTS')],
      ),
    ]);
    expect(stated(), isEmpty);
    expect(problems(), isEmpty);
    expect(held(pension), {'KITES': '15'});
  });

  test('after a sale, the units that are left cost their average', () {
    import([
      kites,
      january,
      trades([
        row(
          '2026-02-03',
          '30.00',
          'Sell',
          trade: Trade(commodity: 'KITES', quantity: d('-4'), heldIn: 'Assets:Kestrel:Pension'),
        ),
      ], 'more.csv'),
      list('2026-02-28', [listed('KTS', '7', '36.30')]),
    ]);
    expect(stated().map(written), ['2026-02-28 * 1 KTS Trust arrived | $pension 1 KITES {0}']);
  });

  test('neither the order of the files nor another import changes anything', () {
    final february = list(
      '2026-02-28',
      [listed('KTS', '16', '105.50')],
      rows: [row('2026-02-10', '-45.00', 'RTS')],
    );
    final files = [kites, january, february];
    import(files);
    final once = saved(ledger);
    import(files);
    expect(saved(ledger), once);
    final other = another();
    for (final file in files.reversed) {
      import([file], other);
    }
    expect(stated(other).map(written), stated().map(written));
    expect(other.book.balances(), ledger.book.balances());
    exchange(ledger, other);
    expect(stated(other).map(written), stated().map(written));
    expect(held(pension, other), {'KITES': '16'});
  });

  test('a change that a person makes to them stays, and they still count once', () {
    import([
      kites,
      january,
      list('2026-02-28', [listed('KTS', '11', '60.50')]),
    ]);
    final entry = stated().single;
    ledger.save('Edit', [edited(entry, narration: 'Bonus kite')]);
    import([
      list('2026-03-31', [listed('KTS', '11', '60.50')]),
    ]);
    expect(stated().single.narration, 'Bonus kite');
    expect(held(pension), {'KITES': '11'});
    expect(problems(), isEmpty);
  });
}
