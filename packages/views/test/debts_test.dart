/// What is owed for something, such as a home that is being built and that a bank pays bit by bit.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/src/overview/held.dart';
import 'package:views/views.dart';

import 'files.dart';

const home = 'Assets:Property:Kite-Lodge', later = 'Liabilities:Property:Kite-Lodge';
const loan = 'Liabilities:Wren:Loan:0000';

/// The same home if it was there already when the ledger starts, and nobody said what isn't due yet.
const there =
    '''
2030-01-01 open Equity:Opening
2030-01-01 open Assets:Cash
2030-01-01 open $home
  name: "Kite Lodge"
2030-01-01 commodity KITE-LODGE
  type: "property"
2030-01-01 * "What there was"
  $home  1 KITE-LODGE
  Equity:Opening  -1 KITE-LODGE
2030-01-01 price KITE-LODGE 820000 SGD
''';

/// A home for 800,000 of which half isn't due yet. It is worth 820,000 now.
const bought =
    '''
2030-01-01 open Equity:Opening
2030-01-01 open Assets:Cash
2030-01-01 open $home
  name: "Kite Lodge"
  owners: "Mei"
2030-01-01 open $later
  pays-for: $home
  not-due: TRUE
2030-01-01 commodity KITE-LODGE
  name: "Kite Lodge"
  type: "property"
2030-01-01 * "What there was"
  Assets:Cash  410010.00 SGD
  Equity:Opening
2030-01-02 * "Bought from the plan"
  $home  1 KITE-LODGE {800000.00 SGD}
  $later  -400000.00 SGD
  Assets:Cash  -400000.00 SGD
2030-04-01 price KITE-LODGE 820000 SGD
2030-04-02 * "Kopi"
  Assets:Cash  -10.00 SGD
  Expenses:Food
''';

void main() {
  final today = Day(2030, 4, 10);
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  void importText(String text) {
    final folder = Directory.systemTemp.createTempSync('debts');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    ledger.importBeancount(file.path);
  }

  T ask<T>(LedgerQuery<T> query) => query.answer(LedgerNow(ledger));
  Message change(LedgerChange<Message> change) => change.make(LedgerNow(ledger), (_) {}) as Message;
  Overview overview([Whose whose = const Everyone()]) =>
      ask(OverviewQuery(today: today, month: Month(2030, 4), whose: whose))!;

  /// `Property: Kite Lodge 420,000.00 (…)` for each row.
  List<String> rows([Whose whose = const Everyone()]) => [
    for (final group in overview(whose).groups)
      for (final row in group.rows)
        '${group.name}: ${row.name} ${row.worth?.number}'
            '${row.problem}${row.note.isEmpty ? '' : ' (${row.note})'}'
            '${row.belongsTo.isEmpty ? '' : ', ${row.belongsTo}'}',
  ];
  List<LoanRise> rises() => [for (final need in ask(NeedsQuery(today: today))) ?need.rise];
  List<String> linesOf(String account) => switch (ask(DebtsQuery(account, today: today))) {
    ThingShown(:final lines) => [
      for (final (:name, :amount, opens: _) in lines) '$name ${amount?.number}',
    ],
    _ => fail('$account isn’t something that is paid for'),
  };

  /// What the bank says is owed at the ends of months. In March, it lent 40,000 more.
  void importLoan() => ledger.importStatements([
    loanFile('01-31', '5000.00'),
    loanFile('02-28', '5007.67'),
    loanFile('03-31', '45051.25'),
  ]);

  group('Something that isn’t due yet', () {
    test('counts against what it is for, in the net worth and in every group', () {
      importText(bought);
      expect(rows(), [
        'Cash: Cash 10,000.00',
        'Property: Kite Lodge 420,000.00 '
            '(less S\$400,000 not due yet, as of 1 Apr), Mei',
      ]);
      expect(overview().worth.number, '430,000.00');
      final report = ask(ReportQuery(today: today))!;
      final last = {
        for (final ReportRow(:name, :amounts) in report.accounts) name: '${amounts.last}',
      };
      expect(last, {'Cash': '10000.00', 'Property': '420000.00'});
      final parts = ask(
        ReportPartsQuery(
          (line: const (kind: ReportLineKind.holds, key: 'Property'), month: Month(2030, 4)),
          period: report.period,
          today: today,
        ),
      ).parts;
      expect(parts.map((part) => '${part.title} ${part.amount.number}'), ['Kite Lodge 420,000.00']);
    });

    test('belongs to whoever has that, unless somebody says something else', () {
      importText(bought);
      expect(rows(const OnePerson('Mei')), [
        'Property: Kite Lodge 420,000.00 (less S\$400,000 not due yet, as of 1 Apr)',
      ]);
      change(const SetOwners(later, ['Adrian']));
      expect(rows(const OnePerson('Mei')), ['Property: Kite Lodge 820,000.00 (as of 1 Apr)']);
      // It is in the group of what it is for, also if they have no part of that.
      expect(rows(const OnePerson('Adrian')), [
        'Property: Kite Lodge, not due yet −400,000.00 (not due yet)',
      ]);
    });

    test('is a loan of its own if nobody has said what it is for', () {
      importText(bought);
      change(const SetDebt(later, thing: null, isNotDue: true));
      expect(rows(), [
        'Cash: Cash 10,000.00',
        'Property: Kite Lodge 820,000.00 (as of 1 Apr), Mei',
        'Loans: Property kite lodge −400,000.00 (not due yet)',
      ]);
      expect(overview().worth.number, '430,000.00');
    });

    test('is gone from the row once all of it is paid', () {
      importText('''
$bought
2030-02-01 * "The rest"
  $later  400000.00 SGD
  Equity:Opening
''');
      expect(rows().last, 'Property: Kite Lodge 820,000.00 (as of 1 Apr), Mei');
      expect(linesOf(home), isEmpty);
    });

    test('can be said about anything that a person values themselves', () {
      change(
        AddAsset(
          name: 'Heron car',
          kind: AssetKind.other,
          units: '1',
          worth: '90,000',
          day: '1 Mar 2030',
          currency: 'SGD',
          today: today,
        ),
      );
      const car = 'Assets:Other:Heron-Car', owed = 'Liabilities:Other:Heron-Car';
      expect(linesOf(car), isEmpty);
      final said = change(SetNotDue(car, amount: '60,000', day: '1 Mar 2030', today: today));
      expect(said.text, 'S\$60,000.00 for Heron car isn’t due yet');
      expect(linesOf(car), ['Worth 90,000.00', 'Not due yet −60,000.00', 'Yours 30,000.00']);
      expect(overview().worth.number, '30,000.00');
      expect(LedgerNow(ledger).names.of(owed), 'Heron car, not due yet');

      // Saying it again puts it right, from that day.
      expect(ledger.book.balances(on: Day(2030, 3, 1))[owed], {'SGD': Decimal.parse('-60000')});
      change(SetNotDue(car, amount: '20,000', day: '5 Apr 2030', today: today));
      expect(linesOf(car)[1], 'Not due yet −20,000.00');
      expect(ledger.book.balances(on: Day(2030, 4, 4))[owed], {'SGD': Decimal.parse('-60000')});
      expect(change(SetNotDue(car, amount: '20000', day: '5 Apr 2030', today: today)).undo, isNull);

      // Also if it was so before something else that was said.
      change(SetNotDue(car, amount: '25,000', day: '2 Apr 2030', today: today));
      expect(linesOf(car)[1], 'Not due yet −25,000.00');

      change(TakeBack(said.undo!));
      expect(ledger.book.problems.where((problem) => problem.entry is! Balance), isEmpty);
    });

    test('can be put right for another day, and is never there twice', () {
      importText(there);
      Decimal owed(int month, int day) =>
          -(ledger.book.balances(on: Day(2030, month, day))[later]?['SGD'] ?? Decimal.zero);
      Message say(String amount, String day) =>
          change(SetNotDue(home, amount: amount, day: day, today: today));

      say('760,000', '1 Apr 2030');
      final said = say('750,000', '2 Mar 2030');
      expect((owed(3, 1), owed(3, 2), owed(4, 10)).toString(), '(0, 750000, 750000)');
      expect(linesOf(home)[1], 'Not due yet −750,000.00');
      change(TakeBack(said.undo!));
      expect((owed(3, 31), owed(4, 1)).toString(), '(0, 760000)');

      // It was less for some time, and then never was more.
      say('700,000', '5 Apr 2030');
      expect((owed(4, 4), owed(4, 5)).toString(), '(760000, 700000)');
      say('700,000', '1 Apr 2030');
      expect((owed(3, 31), owed(4, 1), owed(4, 10)).toString(), '(0, 700000, 700000)');
      expect(ledger.book.transactions, hasLength(2));
      say('0', '1 Jan 2030');
      expect(ledger.book.transactions, hasLength(1));
      say('700,000', '1 Apr 2030');
      expect(linesOf(home)[1], 'Not due yet −700,000.00');
    });

    test('can’t be said for a day before some of it was paid', () {
      importText('''
$bought
2030-03-05 * "The second stage"
  $later  80000.00 SGD
  Assets:Cash
''');
      expect(
        () => change(SetNotDue(home, amount: '320,000', day: '4 Mar 2030', today: today)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'That changed on 5 Mar 2030, so choose that day or a later one.',
          ),
        ),
      );
      change(SetNotDue(home, amount: '330,000', day: '5 Mar 2030', today: today));
      expect(linesOf(home)[1], 'Not due yet −330,000.00');
    });

    test('counts since the thing was bought, and the report explains every month', () {
      importText('''
2030-01-01 open Equity:Opening
2030-01-01 open Assets:Cash
2030-01-01 open $home
2030-01-01 commodity KITE-LODGE
  type: "property"
2030-01-01 * "What there was"
  Assets:Cash  100000.00 SGD
  Equity:Opening
2030-02-10 * "The first stage"
  $home  1 KITE-LODGE {40000.00 SGD}
  Assets:Cash
2030-02-10 price KITE-LODGE 800000 SGD
''');
      change(SetNotDue(home, amount: '760,000', day: '20 Mar 2030', today: today));
      List<String> worth(int months) {
        final now = LedgerNow(ledger);
        final all = Wealth(now, [for (var m = 1; m <= months; m++) Month(2030, m)]);
        for (var i = 1; i < months; i++) {
          final change = WorthChange.at(now, all, i);
          expect(change.rest, Decimal.zero, reason: '$i: $change');
        }
        return [for (var i = 0; i < months; i++) all.totalAt(i).number];
      }

      expect(worth(4), everyElement('100,000.00'));
      // It is the same if nobody looks further than the month in which it was bought.
      expect(worth(2), everyElement('100,000.00'));
      expect(rows(), [
        'Cash: Cash 60,000.00',
        'Property: Property kite lodge 40,000.00 (less S\$760,000 not due yet, as of 10 Feb)',
      ]);

      // What is said for a later day counts since then.
      change(SetNotDue(home, amount: '700,000', day: '5 Apr 2030', today: today));
      expect(worth(4), ['100,000.00', '100,000.00', '100,000.00', '160,000.00']);
      final now = LedgerNow(ledger);
      final all = Wealth(now, [for (var m = 1; m <= 4; m++) Month(2030, m)]);
      expect(WorthChange.at(now, all, 1).others, {
        OtherChange.setBalance: Decimal.parse('-760000'),
      });
      expect(WorthChange.at(now, all, 3).others, {OtherChange.setBalance: Decimal.parse('60000')});
    });

    test('is in what the thing was bought in, also if it has another price since', () {
      importText('''
2030-01-01 open Equity:Opening
2030-01-01 open $home
2030-01-01 commodity KITE-LODGE
  type: "property"
2030-01-01 * "The first stage"
  $home  1 KITE-LODGE {900000 MYR}
  Equity:Opening
2030-01-01 price MYR 0.30 SGD
2030-04-01 price KITE-LODGE 290000 SGD
''');
      expect((ask(DebtsQuery(home, today: today))! as ThingShown).currency, 'MYR');
      change(SetNotDue(home, amount: '500,000', day: '1 Feb 2030', today: today));
      change(SetNotDue(home, amount: '400,000', day: '1 Mar 2030', today: today));
      expect(ledger.book.balances()[later], {'MYR': Decimal.parse('-400000')});
    });

    test('counts once if two devices say it', () {
      importText(there);
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other
        ..receive(ledger.changes.since(other.changes.known))
        ..settle();
      final said = SetNotDue(home, amount: '500,000', day: '1 Feb 2030', today: today);
      for (final device in [ledger, other]) {
        said.make(LedgerNow(device), (_) {});
      }
      ledger
        ..receive(other.changes.since(ledger.changes.known))
        ..settle();
      expect(ledger.book.balances()[later], {'SGD': Decimal.parse('-500000')});
      expect(ledger.entries.whereType<Open>().where((open) => open.account == later), hasLength(1));
      expect(ledger.book.problems, isEmpty);
    });

    test('is changed where it is if it is in several places, and never in a closed account', () {
      importText('''
$bought
2030-01-01 open Liabilities:Family
  pays-for: $home
  not-due: TRUE
2030-01-05 * "Also to pay"
  Liabilities:Family  -30000.00 SGD
  Equity:Opening
''');
      expect(
        () => change(SetNotDue(home, amount: '10,000', day: '1 Apr 2030', today: today)),
        throwsFormatException,
      );
      change(SetNotDue(home, amount: '50,000', day: '1 Apr 2030', today: today));
      final balances = ledger.book.balances();
      expect(
        '${balances['Liabilities:Family']} ${balances[later]}',
        '{SGD: -30000.00} {SGD: -20000.00}',
      );

      final other = Ledger.inMemory();
      addTearDown(other.close);
      ledger = other;
      importText(
        '$there\n2030-01-01 open $later\n  pays-for: $home\n  not-due: TRUE\n'
        '2030-01-02 close $later\n',
      );
      change(SetNotDue(home, amount: '10,000', day: '1 Apr 2030', today: today));
      expect(ledger.book.balances()['$later-2'], {'SGD': Decimal.parse('-10000')});
      expect(ledger.book.problems, isEmpty);
    });

    test('isn’t taken away without a rate, and the row says so', () {
      importText('''
$there
2030-01-01 open $later
  pays-for: $home
  not-due: TRUE
2030-01-05 * "To pay"
  $later  -500000 MYR
  Equity:Opening
''');
      final less = Money(Decimal.parse('500000'), 'MYR').whole;
      expect(rows(), ['Property: Kite Lodge 820,000.00 (without $less not due yet, as of 1 Jan)']);
    });

    test('still belongs to whoever has the thing if its own owner is taken away', () {
      importText(bought);
      expect(change(const SetOwners(later, ['Adrian'])).text, endsWith('belongs to Adrian'));
      expect(
        change(const SetOwners(later, [])).text,
        'Kite Lodge, not due yet belongs to Mei, like Kite Lodge',
      );
      expect(LedgerNow(ledger).owners.of(later), ['Mei']);
    });

    test('can be said in the money that something is paid in', () {
      importText('''
2030-01-01 open $home
2030-01-01 open Equity:Opening
2030-01-01 commodity KITE-LODGE
  type: "property"
2030-01-01 * "Start"
  $home  1 KITE-LODGE
  Equity:Opening  -1 KITE-LODGE
2030-01-01 price KITE-LODGE 900000 MYR
2030-01-01 price MYR 0.30 SGD
''');
      change(SetNotDue(home, amount: '500,000', day: '1 Feb 2030', today: today));
      expect(ledger.book.balances()[later], {'MYR': Decimal.parse('-500000')});
      expect(linesOf(home), ['Worth 270,000.00', 'Not due yet −150,000.00', 'Yours 120,000.00']);
      final shown = ask(DebtsQuery(home, today: today))! as ThingShown;
      expect(
        (shown.notDue!.text, shown.currency),
        (Money(Decimal.parse('500000'), 'MYR').text, 'MYR'),
      );
      expect(rows(), [
        'Property: Property kite lodge 120,000.00 '
            '(less ${Money(Decimal.parse('500000'), 'MYR').whole} not due yet, as of 1 Jan)',
      ]);
    });

    test('can’t be below zero or later than today', () {
      importText(bought);
      for (final (amount, day) in [
        ('-1', '1 Feb 2030'),
        ('5', '11 Apr 2030'),
        ('', '1 Feb 2030'),
      ]) {
        expect(
          () => change(SetNotDue(home, amount: amount, day: day, today: today)),
          throwsFormatException,
          reason: '$amount $day',
        );
      }
    });
  });

  group('What a loan pays for', () {
    test('can be said, and names it', () {
      importText(bought);
      importLoan();
      expect(LedgerNow(ledger).names.of(loan), 'Wren loan •••• 0000');
      final shown = ask(DebtsQuery(loan, today: today))! as DebtShown;
      expect((shown.thing, shown.isNotDue, shown.canBeNotDue), (null, false, false));
      expect(shown.things.map((thing) => thing.name), ['Kite Lodge']);

      final said = change(const SetDebt(loan, thing: home));
      expect(said.text, 'Pays for Kite Lodge');
      expect(LedgerNow(ledger).names.of(loan), 'Kite Lodge loan');
      expect((ask(DebtsQuery(loan, today: today))! as DebtShown).thing?.name, 'Kite Lodge');
      expect(linesOf(home), [
        'Worth 820,000.00',
        'Not due yet −400,000.00',
        // What it rose by isn’t explained yet.
        'Kite Lodge loan −5,007.67',
        'Yours 414,992.33',
      ]);

      change(TakeBack(said.undo!));
      expect(LedgerNow(ledger).names.of(loan), 'Wren loan •••• 0000');
      change(const SetDebt(loan, thing: home));
      change(const RenameAccount(loan, 'Our mortgage'));
      expect(LedgerNow(ledger).names.of(loan), 'Our mortgage');
    });

    test('is told apart if there are two for one thing', () {
      importText('''
$bought
2030-01-01 open Liabilities:Family
  pays-for: $home
''');
      importLoan();
      change(const SetDebt(loan, thing: home));
      final names = LedgerNow(ledger).names;
      expect(names.of(loan), 'Kite Lodge loan, Wren loan •••• 0000');
      expect(names.of('Liabilities:Family'), 'Kite Lodge loan, Family');
    });

    test('is in the name of the account once', () {
      importText('''
2030-01-01 open Assets:Car
2030-01-01 open Liabilities:Car-Loan
  pays-for: Assets:Car
''');
      expect(LedgerNow(ledger).names.of('Liabilities:Car-Loan'), 'Car loan');
    });

    test('isn’t asked about cards, money or categories, or if there is nothing to pay for', () {
      ledger.importStatements([
        bankFile('Kestrel', '4417', [('03-01', '-5.00', 'Kopi')], isCard: true),
        loanFile('01-31', '5000.00'),
      ]);
      expect(ask(DebtsQuery(loan, today: today)), isNull);
      importText(bought);
      for (final account in [
        'Liabilities:Kestrel:Card:4417',
        'Assets:Cash',
        'Expenses:Food',
        'x',
      ]) {
        expect(ask(DebtsQuery(account, today: today)), isNull, reason: account);
      }
      expect(ask(DebtsQuery(loan, today: today)), isA<DebtShown>());
      expect(() => change(const SetDebt(loan, thing: 'Assets:Cash')), throwsArgumentError);
    });

    test('is worth nothing in the sum if there is no price', () {
      importText('''
2030-01-01 open $home
2030-01-01 open Equity:Opening
2030-01-01 commodity KITE-LODGE
  type: "property"
2030-01-01 * "Start"
  $home  1 KITE-LODGE
  Equity:Opening  -1 KITE-LODGE
''');
      change(SetNotDue(home, amount: '5', day: '1 Feb 2030', today: today));
      expect(linesOf(home), ['Worth null', 'Not due yet −5.00', 'Yours null']);
    });
  });

  group('A loan that rose', () {
    test('asks what the bank paid, and the answer leaves only the interest', () {
      importText(bought);
      change(const SetDebt(later, thing: home, isNotDue: true));
      importLoan();
      change(const SetDebt(loan, thing: home));
      final before = overview().worth;
      final need = ask(NeedsQuery(today: today)).first, rise = need.rise!;
      expect(need.title, 'More is owed on Kite Lodge loan');
      expect(
        need.detail,
        'S\$40,043.58 more is owed than payments and interest explain, between 1 Mar and 31 Mar. '
        'Say what the bank paid with it.',
      );
      expect('${rise.likely}', '40000');
      expect((rise.from, rise.to), (Day(2030, 3, 1), Day(2030, 3, 31)));
      // The rest is what 40,000 cost since then.
      expect(rise.day, Day(2030, 3, 15));
      expect(rise.guess, later);
      expect(rise.choices.first, (account: later, name: 'Kite Lodge, not due yet'));
      expect(rise.choices.map((c) => c.account), isNot(contains(home)));
      expect(rise.choices.map((c) => c.account), isNot(contains(loan)));

      final said = change(SayLent(rise, to: later, amount: '40,000.00', day: '15 Mar 2030'));
      expect(said.text, 'S\$40,000.00 lent for Kite Lodge, S\$360,000.00 not due yet');
      expect(rises(), isEmpty);
      expect(linesOf(home), [
        'Worth 820,000.00',
        'Not due yet −360,000.00',
        'Kite Lodge loan −45,051.25',
        'Yours 414,948.75',
      ]);
      // Of March, the last month with a file. Only the interest makes a difference.
      expect(before.number, '405,002.33');
      expect(overview().worth.number, '404,958.75');

      final entry = ledger.entries.whereType<Transaction>().singleWhere(
        (entry) => entry.narration == 'Lent for Kite Lodge',
      );
      final detail = ask(TransactionDetailQuery(entry.id!, today: today))!;
      expect(detail.typed?.title, 'Worked out from what the bank says you owe');
      expect(detail.note, 'No file shows it. Those of Kite Lodge loan only say what is owed.');
      expect(detail.canDelete, isTrue);

      change(TakeBack(said.undo!));
      expect(rises().single.likely, rise.likely);
    });

    test('says what the loan is for once it paid something that wasn’t due yet', () {
      importText(bought);
      importLoan();
      final rise = rises().single;
      expect(rise.name, 'Wren loan •••• 0000');
      // It can be for anything.
      expect(rise.guess, isNull);
      expect(rise.choices.first.account, later);
      change(SayLent(rise, to: later, amount: '39,990', day: '31 Mar 2030'));
      expect(LedgerNow(ledger).names.of(loan), 'Kite Lodge loan');
      expect(rises(), isEmpty);
      // They typed another amount than the app did.
      final entry = ledger.entries.whereType<Transaction>().singleWhere(
        (entry) => entry.narration == 'Lent for Kite Lodge',
      );
      expect(
        ask(TransactionDetailQuery(entry.id!, today: today))!.typed?.title,
        startsWith('Typed by hand'),
      );
      expect(ledger.entries.whereType<Open>().where((open) => open.account == loan), hasLength(1));
    });

    test('can have paid into an own account, whose row then counts once', () {
      ledger.importStatements([
        bankFile('Kestrel', '7001', [
          ('03-15', '40000.00', 'LOAN 0000'),
          ('03-16', '-9.00', 'Kopi'),
        ]),
      ]);
      importLoan();
      final rise = rises().single;
      const kestrel = 'Assets:Kestrel:7001';
      expect(rise.choices.map((choice) => choice.account), contains(kestrel));
      expect(rise.guess, kestrel);
      // The row knows the day better.
      final said = change(SayLent(rise, to: kestrel, amount: '40000', day: rise.day.full));
      expect(said.text, 'S\$40,000.00 of Wren loan •••• 0000 went to Kestrel •••• 7001');
      expect(ledger.book.balances()['Income:To-Review'], isNull);
      expect(rises(), isEmpty);
      final inKestrel = [
        for (final booked in ledger.book.transactions)
          for (final posting in booked.postings)
            if (posting.account == kestrel && posting.number > Decimal.parse('9')) posting,
      ];
      expect(inKestrel, hasLength(1));
    });

    test('needs the day if the same came into an own account twice', () {
      ledger.importStatements([
        bankFile('Kestrel', '7001', [
          ('03-05', '40000.00', 'LOAN 0000'),
          ('03-20', '40000.00', 'FROM A FRIEND'),
        ]),
      ]);
      importLoan();
      final rise = rises().single;
      const kestrel = 'Assets:Kestrel:7001';
      expect(
        () => change(SayLent(rise, to: kestrel, amount: '40000', day: '15 Mar 2030')),
        throwsFormatException,
      );
      change(SayLent(rise, to: kestrel, amount: '40000', day: '5 Mar 2030'));
      expect(ledger.book.balances()[kestrel], {'SGD': Decimal.parse('80000.00')});
      expect(rises(), isEmpty);
    });

    test('can have paid a stage before somebody said what isn’t due yet', () {
      importText(there);
      importLoan();
      change(const SetDebt(loan, thing: home));
      // They leave out what the bank has lent already, as the form says.
      change(SetNotDue(home, amount: '360,000', day: '10 Apr 2030', today: today));
      final rise = rises().single;
      expect(rise.guess, later);
      final said = change(SayLent(rise, to: later, amount: '40000', day: '15 Mar 2030'));
      expect(said.text, 'S\$40,000.00 lent for Kite Lodge, S\$360,000.00 not due yet');
      Decimal owed(Day day) => -ledger.book.balances(on: day)[later]!['SGD']!;
      expect('${owed(Day(2030, 3, 15))} ${owed(today)}', '360000 360000');
      // Until then, it was more by what the bank paid.
      final months = {for (final (:month, :worth) in overview().line) month: worth.number};
      expect((months[Month(2030, 2)], months[Month(2030, 3)]), ('414,992.33', '414,948.75'));
      change(TakeBack(said.undo!));
      expect('${owed(today)}', '360000');
      expect(ledger.book.balances(on: Day(2030, 4, 9))[later], isNull);
    });

    test('can’t have paid for something before it was bought', () {
      importText(bought.replaceAll('2030-01-02', '2030-03-20'));
      importLoan();
      final rise = rises().single;
      expect(
        () => change(SayLent(rise, to: later, amount: '40000', day: '15 Mar 2030')),
        throwsFormatException,
      );
    });

    test('can have been spent, or have paid off another loan', () {
      importLoan();
      importText('''
2030-01-01 open Liabilities:Family
2030-01-01 open Equity:Opening
2030-01-01 * "Start"
  Liabilities:Family  -60000.00 SGD
  Equity:Opening
''');
      final rise = rises().single;
      change(SayLent(rise, to: 'Liabilities:Family', amount: '10000', day: '15 Mar 2030'));
      final rest = rises().single;
      expect('${rest.likely}', '30000');
      final said = change(
        SayLent(rest, to: 'Expenses:Household', amount: '30000', day: '15 Mar 2030'),
      );
      expect(said.text, 'S\$30,000.00 of Wren loan •••• 0000 went to Household');
      expect(rises(), isEmpty);
      expect(ledger.book.balances()['Liabilities:Family'], {'SGD': Decimal.parse('-50000.00')});
    });

    test('takes no answer that can’t be right', () {
      importText(bought);
      importLoan();
      final rise = rises().single;
      for (final (to, amount, day) in [
        (later, '0', '15 Mar 2030'),
        (later, '-5', '15 Mar 2030'),
        (later, '40,043.59', '15 Mar 2030'),
        (later, '40,000', '28 Feb 2030'),
        (later, '40,000', '1 Apr 2030'),
        (later, 'all', '15 Mar 2030'),
      ]) {
        expect(
          () => change(SayLent(rise, to: to, amount: amount, day: day)),
          throwsFormatException,
          reason: '$amount $day',
        );
      }
      // Nearly all of it was paid already.
      change(SetNotDue(home, amount: '100', day: '1 Mar 2030', today: today));
      expect(
        () => change(SayLent(rise, to: later, amount: '40,000', day: '15 Mar 2030')),
        throwsFormatException,
      );
      expect(rises(), hasLength(1));
    });

    test('is asked first, however many other gaps there are', () {
      importLoan();
      importText('''
2030-01-01 open Assets:One
2030-01-01 open Assets:Two
''');
      expect(ask(NeedsQuery(today: today)).first.rise, isNotNull);
      // A payment that is missing isn't a question about what was lent.
      ledger.importStatements([loanFile('04-05', '40000.00')]);
      final needs = ask(NeedsQuery(today: today));
      expect(needs.map((need) => need.rise == null), containsAllInOrder([false, true]));
      expect(
        needs[1].detail,
        'S\$5,051.25 less is owed than the payments explain, between 1 Apr and 5 Apr',
      );
    });
  });
}
