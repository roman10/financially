import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import 'files.dart';

void main() {
  const mei = OnePerson('Mei'), wren = 'Assets:Wren:5678';

  Ledger filled([String? text]) {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    if (text == null) {
      Demo().fill(ledger);
      return ledger;
    }
    final folder = Directory.systemTemp.createTempSync('accounts');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    return ledger..importBeancount(file.path);
  }

  void say(Ledger ledger, String account, List<String> owners) =>
      SetOwners(account, owners).make(LedgerNow(ledger), (_) {});
  Overview overviewOf(Ledger ledger, {Whose whose = const Everyone(), Month? month, Day? on}) =>
      OverviewQuery(
        whose: whose,
        month: month,
        today: on ?? Demo.defaultToday,
      ).answer(LedgerNow(ledger))!;
  List<AccountRow> rowsOf(Overview overview) => [
    for (final group in overview.groups) ...group.rows,
  ];
  AccountRow rowOf(Overview overview, String name) =>
      rowsOf(overview).singleWhere((row) => row.name == name);
  AccountShown? open(
    Ledger ledger,
    String account, {
    Whose whose = const Everyone(),
    Month? month,
    Day? on,
  }) => AccountQuery(
    account,
    whose: whose,
    month: month,
    today: on ?? Demo.defaultToday,
  ).answer(LedgerNow(ledger));

  const opens = '''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Wallet
2030-01-01 open Assets:Broker
2030-01-01 open Liabilities:Card
2030-01-01 open Equity:Opening
2030-01-01 open Expenses:Food
''';

  group('the list', () {
    test('has one row for an account, with its currencies in it', () {
      final ledger = filled('''
$opens
2030-01-02 price USD 1.30 SGD
2030-01-03 * "Start"
  Assets:Wallet  100 SGD
  Assets:Wallet  200 USD
  Equity:Opening
2030-02-03 * "Lunch"
  Assets:Wallet  -10 USD
  Expenses:Food
''');
      final overview = overviewOf(ledger, on: Day(2030, 3, 1));
      final row = rowOf(overview, 'Wallet');
      expect((row.worth!.text, row.note), (r'S$347.00', r'S$100.00 and US$190.00'));
      expect(row.change!.text, r'−S$13.00');
      expect(overview.groups.single.change, row.change);
    });

    test('says what is wrong apart from what else there is to know', () {
      final overview = overviewOf(filled());
      final problems = {
        for (final row in rowsOf(overview))
          if (row.problem.isNotEmpty) row.name: row.problem,
      };
      expect(problems, {
        'Cash': 'below zero, so something is missing',
        'Wise': 'no file in JPY since May, no file in SGD and USD since August',
        'Citi card •••• 7731': 'balance not known',
        'UOB card •••• 4417': r'−S$1,173.00 missing',
      });
      expect(overview.withProblem, problems.length);
    });

    test('adds up what is owned and what is owed', () {
      final ledger = filled('''
$opens
2030-01-03 * "Start"
  Assets:Cash  1000 SGD
  Liabilities:Card  -300 SGD
  Equity:Opening
''');
      final overview = overviewOf(ledger, on: Day(2030, 3, 1));
      expect((overview.owned.text, overview.owed.text), (r'S$1,000.00', r'S$300.00'));
      final demo = overviewOf(filled());
      expect(demo.owned.amount - demo.owed.amount, demo.worth.amount);
    });

    test('says how much is newer than its balances, and leads to that', () {
      final ledger = filled();
      expect(overviewOf(ledger).later, isNull);
      ledger.enter(
        'Added',
        Transaction(
          Head(Demo.defaultToday),
          flag: '*',
          payee: 'Kopi',
          postings: [
            Posting('Expenses:Food', number: Decimal.parse('100'), currency: 'SGD'),
            Posting('Assets:Cash', number: Decimal.parse('-100'), currency: 'SGD'),
          ],
        ),
      );
      final overview = overviewOf(ledger);
      expect(overview.day, Day(2030, 11, 30));
      final (:count, opens: opened) = overview.later!;
      expect(count, 1);
      final filter = (opened as TransactionsPlace).filter;
      final list = TransactionsQuery(filter, today: Demo.defaultToday).answer(LedgerNow(ledger));
      expect(list.rows.single.title, 'Kopi');
      expect(open(ledger, 'Assets:Cash')!.later!.count, 1);
      expect(open(ledger, 'Assets:UOB:3334')!.later, isNull);
      // It is no news about a month that somebody goes back to.
      expect(overviewOf(ledger, month: Month(2030, 7)).later, isNull);
      // Cash is nobody's.
      say(ledger, 'Assets:UOB:3334', ['Mei']);
      expect(overviewOf(ledger, whose: mei).later, isNull);
    });
  });

  group('an account', () {
    test('has the numbers of the list, for whoever and whenever that is about', () {
      final ledger = filled(), today = Demo.defaultToday;
      final accounts = const AllOwnersQuery().answer(LedgerNow(ledger));
      for (final (i, account) in accounts.indexed) {
        if (i % 3 < 2) say(ledger, account.account, ['Mei', if (i.isEven) 'Theo']);
      }
      final now = LedgerNow(ledger);
      var parts = 0;
      for (final whose in [const Everyone(), mei]) {
        for (final month in [null, Month(2030, 7)]) {
          final overview = overviewOf(ledger, whose: whose, month: month);
          for (final row in rowsOf(overview)) {
            final AccountsPlace(:account!, whose: person, month: shownMonth) = row.opens;
            expect((person, shownMonth), (whose, month));
            final shown = AccountQuery(
              account,
              whose: person,
              month: shownMonth,
              today: today,
            ).answer(now)!;
            expect(
              (shown.row.worth, shown.row.change, shown.row.problem, shown.row.note),
              (row.worth, row.change, row.problem, row.note),
              reason: row.name,
            );
            expect(
              [for (final cell in shown.row.cells) cell.known],
              [for (final cell in row.cells) cell.known],
            );
            expect((shown.day, shown.month), (overview.day, overview.month));
            // What was there before the first file isn't in the line.
            for (final (month: at, :worth) in shown.line) {
              if (at == overview.month) expect(worth, row.worth, reason: row.name);
            }
            if (shown.whole case final whole?) {
              parts++;
              expect(row.belongsTo, 'half');
              final all = rowOf(overviewOf(ledger, month: month), row.name).worth!;
              expect(whole, all);
            }
          }
        }
      }
      expect(parts, greaterThan(2));
    });

    test('is about everyone if the person has no part of it', () {
      final ledger = filled();
      say(ledger, 'Assets:UOB:3334', ['Theo']);
      say(ledger, 'Assets:DBS:2225', ['Mei']);
      final shown = open(ledger, 'Assets:UOB:3334', whose: mei)!;
      expect((shown.whose, shown.whole), (const Everyone(), null));
      expect(shown.owners, ['Theo']);
    });

    test('starts its line with the first file, and has what is in it', () {
      final ledger = filled('''
$opens
2030-01-02 price USD 1.30 SGD
2030-01-03 * "Pay"
  Assets:Cash  1000 SGD
  Income:Pay
2030-04-03 * "Start"
  Assets:Broker  100 USD
  Equity:Opening
2030-05-05 * "Bought"
  Assets:Broker  10 ACME {5.00 USD}
  Assets:Broker  -50 USD
2030-06-05 * "Lunch"
  Assets:Cash  -10 SGD
  Expenses:Food
''');
      final shown = open(ledger, 'Assets:Broker', on: Day(2030, 7, 1))!;
      expect(shown.group, 'Investments');
      expect([for (final at in shown.line) at.month.short], ['Apr', 'May', 'Jun']);
      expect(shown.line.last.worth.text, r'S$130.00');
      expect(
        [for (final (:amount, :worth, :asOf) in shown.holdings) (amount.text, worth?.text, asOf)],
        [(r'US$50.00', r'S$65.00', null), ('10\u00a0ACME', r'S$65.00', Day(2030, 5, 5))],
      );
      expect(open(ledger, 'Assets:Cash', on: Day(2030, 7, 1))!.holdings, isEmpty);
    });

    test('says where something is missing, and which file shows it', () {
      final shown = open(filled(), 'Liabilities:UOB:Card:4417')!;
      final (:text, opens: opened) = shown.gaps.single;
      expect(text, startsWith(r'S$1,173.00 that went out is missing between '));
      expect((opened as FilesPlace).fileId, isNotNull);
      // Before that nothing was.
      expect(open(filled(), 'Liabilities:UOB:Card:4417', month: Month(2030, 7))!.gaps, isEmpty);
    });

    test('is there with nothing in it too, but not if nobody has it', () {
      final ledger = filled('''
$opens
2030-01-03 * "Pay"
  Assets:Cash  1000 SGD
  Income:Pay
''');
      final shown = open(ledger, 'Assets:Wallet', on: Day(2030, 3, 1))!;
      expect(shown.row.worth!.text, r'S$0.00');
      expect(shown.list.rows, isEmpty);
      expect(open(ledger, 'Assets:Nothing', on: Day(2030, 3, 1)), isNull);
      expect(open(Ledger.inMemory(), 'Assets:Cash'), isNull);
    });

    test('can have its first entry after the last month with files', () {
      final ledger = filled();
      Posting part(String account, String number) =>
          Posting(account, number: Decimal.parse(number), currency: 'SGD');
      ledger.enter(
        'Added',
        Transaction(
          Head(Demo.defaultToday),
          flag: '*',
          postings: [part('Assets:Purse', '100'), part('Assets:Cash', '-100')],
        ),
      );
      final shown = open(ledger, 'Assets:Purse')!;
      expect((shown.row.worth!.text, shown.later?.count, shown.canEdit), (r'S$0.00', 1, true));
      expect(shown.list.rows, hasLength(1));
    });

    test('is about the same month as the list, however long ago that is', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      Demo(months: 40).fill(ledger);
      final month = Month(2028, 3);
      final list = OverviewQuery.ofAccounts(
        month: month,
        today: Demo.defaultToday,
      ).answer(LedgerNow(ledger))!;
      final shown = open(ledger, 'Assets:UOB:3334', month: month)!;
      expect((list.month, shown.month), (month, month));
      expect(shown.row.worth, rowOf(list, shown.row.name).worth);
    });

    test('can be what isn’t due yet, which is in the row of what it is for otherwise', () {
      final ledger = filled('''
$opens
2030-01-01 open Assets:Home
  name: "Kite Lodge"
2030-01-01 open Liabilities:Home
  pays-for: Assets:Home
  not-due: TRUE
2030-01-01 commodity HOME
  type: "property"
2030-01-02 * "Bought"
  Assets:Home  1 HOME {800.00 SGD}
  Liabilities:Home  -500.00 SGD
  Equity:Opening
''');
      final overview = overviewOf(ledger, on: Day(2030, 3, 1));
      expect(rowsOf(overview).single.worth!.text, r'S$300.00');
      final shown = open(ledger, 'Liabilities:Home', on: Day(2030, 3, 1))!;
      expect((shown.row.worth!.text, shown.row.note), (r'−S$500.00', 'not due yet'));
    });

    test('shows the most urgent of what files say about its currencies', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      StatementFile file(String currency, String proof) =>
          bankFile('Wren', '700005678', [('05-03', '-10.00', 'SHOP $proof')], currency: currency);
      ledger.importStatements([file('SGD', 'a'), file('USD', 'b')]);
      final shown = open(ledger, wren, on: Day(2030, 6, 10))!;
      expect(shown.row.name, 'Wren •••• 5678');
      expect(shown.row.problem, 'balance not known');
      expect(shown.row.cells.last.known, Known.noBalance);
      expect(shown.line, isEmpty);
    });
  });

  test('a list of one account says how much of its balance is somebody’s', () {
    final ledger = filled();
    say(ledger, 'Assets:OCBC:2333', ['Adrian', 'Mei']);
    AboutFilter about(Whose whose) => TransactionsQuery(
      TransactionFilter(account: 'Assets:OCBC:2333', whose: whose),
      today: Demo.defaultToday,
    ).answer(LedgerNow(ledger)).about!;
    final all = about(const Everyone()).text, hers = about(mei).text;
    final balance = RegExp(r'^S\$[\d,.]+\d').stringMatch(all)!;
    expect(hers, contains(', half of $balance.'));
    expect(hers, isNot(startsWith(balance)));
    expect(hers, endsWith(all.substring(all.indexOf('. ') + 2)));
  });
}
