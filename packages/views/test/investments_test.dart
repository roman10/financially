import 'dart:convert';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

/// What the screens say about shares whose money is in the account statement too.
void main() {
  final today = Day(2030, 4, 20), code = 'US0000000011';
  const account = BankAccount(bank: 'Kestrel', number: '1234', ledgerAccount: 'Assets:Kestrel');
  Decimal d(String text) => Decimal.parse(text);

  StatementFile file(
    String name,
    List<(String amount, String text, Trade? trade)> rows, {
    StatedHoldings? holdings,
  }) => StatementFile(
    name: name,
    bytes: utf8.encode('$name $rows ${holdings?.all.length}'),
    format: 'test',
    statements: [
      Statement(
        account: account,
        currency: 'SGD',
        proof: Proof.noBalance,
        holdings: holdings,
        rows: [
          for (final (i, (amount, text, trade)) in rows.indexed)
            StatementRow(
              line: i + 2,
              day: Day(2030, 3, 5),
              amount: d(amount),
              text: text,
              reference: trade == null ? null : '7000000001',
              trade: trade,
            ),
        ],
      ),
    ],
  );
  StatementFile trades([String money = '-60.50']) => file('trades.xlsx', [
    (
      money,
      'Kites Inc.',
      Trade(commodity: code, quantity: d('10'), isPaidHere: true, name: 'Kites Inc.'),
    ),
  ]);
  final cash = file('cash.csv', [
    ('100.00', 'DEPOSIT', null),
    ('-60.00', 'Shares KITE:xnys 7000000001', null),
    ('-0.50', 'Tax KITE:xnys 7000000001', null),
  ]);
  StatementFile portfolio(String units) => file(
    'portfolio.pdf',
    [],
    holdings: StatedHoldings(Day(2030, 3, 31), [
      StatedHolding(commodity: code, units: d(units), worth: d('75.00'), name: 'Kites Inc.'),
    ]),
  );

  LedgerNow nowOf(List<StatementFile> files) {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    return LedgerNow(ledger..importStatements(files));
  }

  List<(String, String)> needs(LedgerNow now) => [
    for (final Need(:title, :detail) in NeedsQuery(today: today).answer(now)) (title, detail),
  ];

  test('they are called by their name, and the money of a trade is in it', () {
    final now = nowOf([trades(), cash, portfolio('10')]);
    final list = TransactionsQuery(const TransactionFilter(), today: today).answer(now);
    final bought = list.rows.singleWhere((row) => row.purpose == 'Bought');
    expect((list.rows.length, bought.title, bought.amount), (2, 'Kites Inc.', '60.50'));
    final detail = TransactionDetailQuery(bought.entryId, today: today).answer(now)!;
    expect(detail.parts, [('10\u00a0Kites Inc.', '60.50')]);
    expect(detail.sources, hasLength(3));

    // Both files lead to the one transaction.
    for (final (name, amounts) in [
      ('cash.csv', ['-60.00', '-0.50']),
      ('trades.xlsx', ['10\u00a0Kites Inc.']),
    ]) {
      final [id] = [
        for (final Item(:id, :fields) in now.ledger.changes.all('file'))
          if (fields['name'] == name) id,
      ];
      final rows = FileQuery(id).answer(now)!.parts.single.rows;
      expect([
        for (final row in rows)
          if (row.entryId == bought.entryId) row.amount.replaceAll('−', '-'),
      ], amounts);
    }
  });

  test('they count at what the last file says they were worth', () {
    final overview = OverviewQuery(today: today).answer(nowOf([trades(), cash, portfolio('10')]))!;
    final row = overview.groups.single.rows.single;
    expect(
      (row.worth!.text, row.problem, row.note),
      (r'S$75.00', 'without its balance, which isn’t known', 'as of 31 Mar'),
    );
  });

  test('what has no price is left out by its name', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    ledger.importStatements([
      file('trades.csv', [
        (
          '0',
          'Kites Inc.',
          Trade(commodity: code, quantity: d('10'), price: d('0'), name: 'Kites Inc.'),
        ),
      ]),
      cash,
    ]);
    final overview = OverviewQuery(today: today).answer(LedgerNow(ledger))!;
    expect(overview.leftOut.map((left) => left.text), contains('10\u00a0Kites Inc.'));
  });

  test('a person is told where files and the ledger differ, in their words', () {
    expect(needs(nowOf([trades(), cash, portfolio('10')])).map((need) => need.$1), [
      startsWith('What is in Kestrel'),
      '1 question to review',
    ]);
    expect(
      needs(nowOf([trades(), cash, portfolio('12')])),
      contains((
        '1 holding isn’t as in the files',
        'Trades may be missing, or units that came or went without money',
      )),
    );
    expect(
      needs(nowOf([trades('-61.00'), cash])),
      contains((
        '1 trade doesn’t fit the account’s own rows',
        'The money counts once, but isn’t shown with the units',
      )),
    );
  });

  group('a purchase with the bank’s row for its money', () {
    const heron = BankAccount(bank: 'Heron', number: '900009999', ledgerAccount: 'Assets:Heron');
    LedgerNow bought(String text) {
      StatementFile one(String name, BankAccount account, StatementRow row) => StatementFile(
        name: name,
        bytes: utf8.encode('$name $text'),
        format: 'test',
        statements: [
          Statement(account: account, currency: 'SGD', proof: Proof.noBalance, rows: [row]),
        ],
      );
      return nowOf([
        one(
          'heron.csv',
          heron,
          StatementRow(
            line: 2,
            day: Day(2030, 3, 5),
            amount: d('-60.50'),
            text: 'Buy',
            trade: Trade(commodity: 'KITE', quantity: d('10'), price: d('6.00')),
          ),
        ),
        one(
          'kestrel.csv',
          account,
          StatementRow(line: 2, day: Day(2030, 3, 6), amount: d('-60.50'), text: text),
        ),
      ]);
    }

    test('is one row that says what was bought, and a transfer in the bank’s account', () {
      final now = bought('To Heron');
      final [row] = TransactionsQuery(const TransactionFilter(), today: today).answer(now).rows;
      expect((row.purpose, row.amount, row.isTransfer), ('Bought', '60.50', false));
      expect(row.account, allOf(contains('Heron'), contains('Kestrel')));
      expect(row.otherId, isNotNull);

      TransactionRow inOne(String account) => TransactionsQuery(
        TransactionFilter(account: account),
        today: today,
      ).answer(now).rows.single;
      final atBank = inOne('Assets:Kestrel:1234');
      expect((atBank.purpose, atBank.amount), ('Transfer', '−60.50'));
      expect(inOne('Assets:Heron:9999').purpose, 'Bought');

      for (final id in [row.entryId, row.otherId!]) {
        final detail = TransactionDetailQuery(id, today: today).answer(now)!;
        expect(detail.heading, 'Bought');
        expect(detail.where, contains('paid on 6 Mar'));
        expect(detail.parts, [('10\u00a0KITE', '60.00'), (now.names.of('Expenses:Fees'), '0.50')]);
        expect(detail.match!.isTransfer, isTrue);
        expect(detail.sources, hasLength(2));
      }
    });

    test('is a question if the bank doesn’t say where the money went', () {
      final now = bought('Fast payment');
      final rows = TransactionsQuery(const TransactionFilter(), today: today).answer(now).rows;
      expect(rows, hasLength(2));
      final trade = rows.singleWhere((row) => row.purpose == 'Bought');
      final filed = TransactionDetailQuery(trade.entryId, today: today).answer(now)!.filed!;
      expect(filed.accounts.map((one) => one.account), contains('Assets:Kestrel:1234'));
      expect(filed.accounts.map((one) => one.account), isNot(contains('Assets:Heron:9999')));
      FileUnder([trade.entryId], 'Assets:Kestrel:1234').make(now, (_) {});
      final after = TransactionsQuery(
        const TransactionFilter(),
        today: today,
      ).answer(LedgerNow(now.ledger));
      expect(after.rows.map((row) => row.purpose), ['Bought']);
    });
  });

  group('without money', () {
    LedgerNow start() => nowOf([trades(), cash]);
    InvestmentsShown shown(LedgerNow now) =>
        InvestmentsQuery(today: today).answer(LedgerNow(now.ledger));
    const name = 'Assets:Kestrel:1234', kestrel = 'Kestrel •••• 1234';

    test('a share is split, and nothing is gained by it', () {
      final now = start();
      RecordSplit split(String units, String before, [String day = '1 Apr 2030']) =>
          RecordSplit(code, units: units, before: before, day: day, today: today);
      for (final (change, why) in [
        (split('3', '3'), 'so many before'),
        (split('0', '1'), 'above zero'),
        (split('3', '1', '1 May 2030'), 'hasn’t come yet'),
        (split('3', '1', '1 Jan 2030'), 'no Kites Inc. from before 1 Jan 2030'),
      ]) {
        expect(() => change.make(now, (_) {}), throwsA(predicate((e) => '$e'.contains(why))));
      }
      final said = split('3', '1').make(now, (_) {});
      expect(said.text, 'Kites Inc. split, 3 for 1');
      expect(said.undo, isNotNull);
      final InvestmentShown(:units, :cost, :dealings, :gain) = shown(now).held.single;
      expect((units, cost.text), (d('30'), r'S$60.50'));
      expect(dealings.first.text, '10 became 30');
      expect(gain.onHeld!.amount.isZero, isTrue);

      final after = LedgerNow(now.ledger);
      final row = TransactionsQuery(
        const TransactionFilter(),
        today: today,
      ).answer(after).rows.first;
      expect((row.purpose, row.amount), ('Split', '60.50'));
      final detail = TransactionDetailQuery(row.entryId, today: today).answer(after)!;
      expect(detail.parts, [
        ('Left $kestrel', '10\u00a0Kites Inc.'),
        ('Came to $kestrel', '30\u00a0Kites Inc.'),
      ]);
      expect((detail.note, detail.canDelete), (null, true));
      DeleteTyped(row.entryId).make(after, (_) {});
      expect(shown(now).held.single.units, d('10'));
    });

    test('units move, and aren’t counted while they aren’t there', () {
      final now = start();
      final file = now.ledger.changes.log().last;
      now.ledger.save('Opened', [Open(Head(Day(2030, 1, 1)), 'Assets:Heron')]);
      final said = RecordMove(
        code,
        units: '4',
        from: name,
        to: 'Assets:Heron',
        day: '2 Apr 2030',
        today: today,
      ).make(LedgerNow(now.ledger), (_) {});
      expect(said.text, '4\u00a0Kites Inc. moved to Heron');
      final investments = shown(now), one = investments.held.single;
      expect(one.accounts.map((account) => account.name), unorderedEquals([kestrel, 'Heron']));
      expect(investments.accounts.map((account) => account.name), contains('Heron'));
      final row = TransactionsQuery(
        const TransactionFilter(),
        today: today,
      ).answer(LedgerNow(now.ledger)).rows.first;
      expect((row.purpose, row.account), ('Moved', '$kestrel to Heron'));

      now.ledger
        ..undo(file.id)
        ..settle();
      final without = shown(now);
      expect(without.isEmpty, isFalse);
      final (:id, :text, :why) = without.leftOut.single;
      expect(text, allOf(startsWith('2 Apr 2030: 4 '), endsWith(' to Heron')));
      expect(why, allOf(contains('were in Kestrel'), contains(' on 2 Apr 2030')));
      expect(needs(LedgerNow(now.ledger)).map((need) => need.$1), [
        '1 move of units doesn’t fit the files',
      ]);
      ForgetEvent(id).make(LedgerNow(now.ledger), (_) {});
      expect(shown(now).isEmpty, isTrue);
    });
  });

  test('money and units are written apart, also if a code looks like a currency’s', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    ledger.save('Named', [
      for (final (code, name) in [('GLK', 'Gold Kites'), ('SGD', 'Dollar')])
        Commodity(Head(Day(2030, 1, 1), meta: {'name': TextValue(name)}), code),
    ]);
    final names = Names.of(ledger);
    final written = [
      for (final unit in ['GLK', 'SGD', 'CHF', 'KITE']) names.amount(d('-1200.5'), unit).text,
    ];
    expect(written, [
      '−1,200.5\u00a0Gold Kites',
      r'−S$1,200.50',
      '−CHF\u00a01,200.50',
      '−1,200.5\u00a0KITE',
    ]);
  });
}
