import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

void main() {
  const people = ['Adrian', 'Mei', 'Theo'], mei = OnePerson('Mei'), adrian = OnePerson('Adrian');
  final today = Demo.defaultToday;
  Decimal of(String number) => Decimal.parse(number);
  Decimal sum(Iterable<Decimal> numbers) => numbers.fold(Decimal.zero, (a, b) => a + b);
  void say(Ledger ledger, String account, List<String> owners) =>
      SetOwners(account, owners).make(LedgerNow(ledger), (_) {});

  Ledger ledgerOf(String text) {
    final folder = Directory.systemTemp.createTempSync('whose');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    final ledger = Ledger.inMemory()..importBeancount(file.path);
    addTearDown(ledger.close);
    return ledger;
  }

  const opens = '''
2030-01-01 open Assets:Hers
  owners: "Mei"
2030-01-01 open Assets:His
  owners: "Adrian"
2030-01-01 open Assets:Ours
  owners: "Adrian, Mei"
2030-01-01 open Assets:Nobodys
2030-01-01 open Equity:Opening
2030-01-01 open Expenses:Food
2030-01-01 open Expenses:Fees
''';

  test('parts of an amount are always all of it, with the cents that are left to the first', () {
    for (final (amount, currency) in [
      ('100.00', 'SGD'),
      ('-0.01', 'SGD'),
      ('-100.01', 'SGD'),
      ('7', 'SGD'),
      ('101', 'JPY'),
      ('1', 'ACME'),
      ('1.23456789', 'USD'),
    ]) {
      for (final count in [1, 2, 3, 7]) {
        final parts = [
          for (var at = 0; at < count; at++) Share(at, count).of(of(amount), currency),
        ];
        expect(sum(parts), of(amount), reason: '$amount $currency in $count');
      }
    }
    expect(
      [for (var at = 0; at < 3; at++) '${Share(at, 3).of(of('100'), 'SGD')}'],
      ['33.34', '33.33', '33.33'],
    );
    expect('${const Share(1, 2).of(of('101'), 'JPY')}', '50');
  });

  test('in every month, what is each person’s and nobody’s is what everyone has', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    Demo().fill(ledger);
    final accounts = AllOwnersQuery().answer(LedgerNow(ledger));
    for (final (i, account) in accounts.indexed) {
      // One of them, two, all three, or nobody.
      if (i % 4 < 3) {
        say(ledger, account.account, people.sublist(i % 3, i % 3 + 1 + i % (3 - i % 3)));
      }
    }
    final now = LedgerNow(ledger);
    Overview overview(Whose whose, Month month) =>
        OverviewQuery(month: month, whose: whose, today: today).answer(now)!;
    final last = OverviewQuery(today: today).answer(now)!;
    var shared = 0;
    for (final month in last.months) {
      final all = overview(const Everyone(), month);
      expect(all.people.map((person) => person.name), people);
      expect(
        sum([for (final person in all.people) person.worth.amount, all.nobodys!.worth.amount]),
        all.worth.amount,
      );
      for (final (:name, :worth) in all.people) {
        final one = overview(OnePerson(name), month);
        expect(one.worth, worth);
        expect(sum([for (final group in one.groups) group.worth.amount]), worth.amount);
        final rows = [for (final group in one.groups) ...group.rows];
        shared += rows.where((row) => row.belongsTo == 'half').length;

        // Each number of the spending is what the list that it opens adds up to.
        final spending = SpendingQuery(
          month: month,
          whose: OnePerson(name),
          today: today,
        ).answer(now);
        for (final SpendingRow(:amount, :opens) in spending.rows) {
          final filter = (opens as TransactionsPlace).filter;
          expect(filter.whose, OnePerson(name));
          final list = TransactionsQuery(filter, today: today).answer(now);
          expect(list.about!.title, endsWith(', $name’s part'));
          if (!amount.amount.isZero && filter.category != 'Expenses') {
            expect(list.about!.text, contains(amount.text));
          }
        }
      }
    }
    expect(shared, greaterThan(0));
  });

  test('money on its way between two people is the sender’s until it arrives', () {
    final ledger = ledgerOf('''
$opens
2030-01-02 * "Start"
  Assets:His  1000 SGD
  Equity:Opening
2030-01-31 * "To Mei"
  Assets:His  -100 SGD
  Assets:In-Transit  100 SGD
2030-02-01 * "From Adrian"
  Assets:Hers  100 SGD
  Assets:In-Transit  -100 SGD
2030-02-05 * "Lunch"
  Assets:Hers  -10 SGD
  Expenses:Food
''');
    Overview overview(Whose whose, int month) => OverviewQuery(
      month: Month(2030, month),
      whose: whose,
      today: Day(2030, 3, 1),
    ).answer(LedgerNow(ledger))!;
    expect(overview(adrian, 1).worth.text, r'S$1,000.00');
    expect(overview(mei, 1).worth.text, r'S$0.00');
    expect(overview(adrian, 2).worth.text, r'S$900.00');
    expect(overview(mei, 2).worth.text, r'S$90.00');
  });

  test('a transfer to somebody else goes out and comes in, and is never spending', () {
    final ledger = ledgerOf('''
$opens
2030-01-02 * "Start"
  Assets:His  1000 SGD
  Equity:Opening
2030-02-01 * "Pocket money"
  Assets:His  -100 SGD
  Assets:Hers  99 SGD
  Expenses:Fees  1 SGD
2030-02-02 * "Into ours"
  Assets:Hers  -50 SGD
  Assets:Ours  50 SGD
2030-02-03 * "Dinner"
  Assets:Ours  -30.01 SGD
  Expenses:Food
2030-02-04 * "Two paid"
  Assets:Hers  -10 SGD
  Assets:His  -30 SGD
  Expenses:Food
2030-02-05 * "Whose?"
  Assets:Nobodys  -5 SGD
  Expenses:Food
''');
    final now = LedgerNow(ledger), today = Day(2030, 3, 1), month = Month(2030, 2);
    TransactionList list(Whose whose, [String? category]) => TransactionsQuery(
      TransactionFilter(period: month.only, whose: whose, category: category),
      today: today,
    ).answer(now);
    List<(String, String)> rows(TransactionList list) => [
      for (final row in list.rows) (row.title, row.amount),
    ];
    expect(rows(list(mei)), [
      ('Two paid', '−10.00'),
      ('Dinner', '−15.00'),
      ('Into ours', '−25.00'),
      ('Pocket money', '+99.00'),
    ]);
    expect(rows(list(adrian)), [
      ('Two paid', '−30.00'),
      ('Dinner', '−15.01'),
      ('Into ours', '+25.00'),
      ('Pocket money', '−100.00'),
    ]);
    expect(list(mei).rows[1].purpose, 'Food, part of 30.01');
    expect(rows(list(mei, 'Expenses')), [('Two paid', '−10.00'), ('Dinner', '−15.00')]);
    Overview overview(Whose whose) =>
        OverviewQuery(month: month, whose: whose, today: today).answer(now)!;
    String wentOut(Whose whose) =>
        SpendingQuery(month: month, whose: whose, today: today).answer(now).wentOut.text;
    expect(wentOut(mei), r'S$25.00');
    expect(wentOut(adrian), r'S$46.01');
    expect(wentOut(const Everyone()), r'S$76.01');
    // The 19.99 that is left in ours is divided as it is now.
    expect(overview(mei).worth.text, r'S$48.99');
    expect(overview(adrian).change!.text, r'−S$120.00');
    // Somebody who owns nothing any more isn't an empty screen.
    expect(overview(const OnePerson('Nobody')).whose, const Everyone());
  });

  test('one tap says one owner, and the rest can be given to one person', () {
    final ledger = ledgerOf(opens);
    Message make(LedgerChange<Message> change) => change.make(LedgerNow(ledger), (_) {}) as Message;
    Map<String, List<String>> owners() => {
      for (final (account: _, :name, :owners) in AllOwnersQuery().answer(LedgerNow(ledger)))
        name: owners,
    };
    make(const SetOwner('Assets:Hers', 'Theo', isOwner: true));
    make(const SetOwner('Assets:Hers', 'Mei', isOwner: false));
    make(const SetOwner('Assets:His', 'Adrian', isOwner: false));
    expect(owners(), {
      'Hers': ['Theo'],
      'His': isEmpty,
      'Nobodys': isEmpty,
      'Ours': ['Adrian', 'Mei'],
    });
    final said = make(const GiveTheRest('mei'));
    expect(said.text, '2 accounts belong to Mei');
    expect(owners()['Nobodys'], ['Mei']);
    // One undo takes all of them back.
    make(TakeBack(said.undo!));
    expect([owners()['His'], owners()['Nobodys']], [isEmpty, isEmpty]);
  });

  test('units that a broker bought for a depository go to the account with the same owners', () {
    final ledger = ledgerOf('''
2030-01-01 open Assets:Depository:Hers "FIFO"
  owners: "Mei"
2030-01-01 open Assets:Depository:His "FIFO"
  owners: "Adrian"
''');
    ledger.importStatements([
      StatementFile(
        name: 'trades.csv',
        bytes: utf8.encode('trades'),
        format: 'test',
        statements: [
          Statement(
            account: const BankAccount(bank: 'Heron', number: '', ledgerAccount: 'Assets:Heron'),
            currency: 'SGD',
            proof: Proof.noBalance,
            rows: [
              StatementRow(
                line: 2,
                day: Day.parse('2030-02-01'),
                amount: of('-100'),
                text: 'Buy',
                trade: Trade(
                  commodity: 'KITE',
                  quantity: of('10'),
                  price: of('10'),
                  heldIn: 'Assets:Depository',
                ),
              ),
            ],
          ),
        ],
      ),
    ]);
    String where() => ledger.book.holdings().singleWhere((all) => all.lot != null).account;
    expect(where(), 'Assets:Heron');
    // It is asked before saving, so the owners can't matter to it.
    final accounts = [
      for (final account in AllOwnersQuery().answer(LedgerNow(ledger))) account.account,
    ];
    List<bool> placing() => [for (final account in accounts) ledger.placesUnitsByOwnersOf(account)];
    final before = placing();
    expect(before, contains(true));
    final said = const SetOwner(
      'Assets:Heron',
      'Mei',
      isOwner: true,
    ).make(LedgerNow(ledger), (_) {});
    expect(where(), 'Assets:Depository:Hers');
    expect(placing(), before);
    expect(ledger.settle(), isNull);
    TakeBack(said.undo!).make(LedgerNow(ledger), (_) {});
    expect(where(), 'Assets:Heron');
    expect(ledger.book.problems, isEmpty);
  });
}
