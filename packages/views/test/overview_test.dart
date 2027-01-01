import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/overview/spending.dart' show allSpending;
import 'package:views/views.dart';

import 'files.dart';

void main() {
  final today = Day(2030, 6, 10);

  /// A ledger with what a Beancount file says.
  Ledger ledgerOf(String text) {
    final folder = Directory.systemTemp.createTempSync('overview');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    final ledger = Ledger.inMemory()..importBeancount(file.path);
    addTearDown(ledger.close);
    return ledger;
  }

  Overview overviewOf(Ledger ledger, {Month? month, Day? on}) =>
      OverviewQuery(month: month, today: on ?? today).answer(LedgerNow(ledger))!;

  Spending spendingOf(Ledger ledger, {Month? month}) {
    final overview = overviewOf(ledger, month: month);
    return SpendingQuery(
      month: overview.month,
      whose: overview.whose,
      today: today,
    ).answer(LedgerNow(ledger));
  }

  AccountRow rowOf(Overview overview, String name) =>
      [for (final group in overview.groups) ...group.rows].singleWhere((row) => row.name == name);

  const opens = '''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Wallet
2030-01-01 open Assets:Broker
2030-01-01 open Equity:Opening
2030-01-01 open Expenses:Food
''';

  group('a rate', () {
    /// What one [of] was worth in SGD, and when that was said.
    (String, String)? rate(Ledger ledger, String of, Day on) =>
        switch (LedgerNow(ledger).prices.of(of, currency: 'SGD', on: on)) {
          final quote? => (
            '${quote.number.withScale(4).trimmed}',
            [for (final step in quote.steps) step.day.iso].join(' '),
          ),
          null => null,
        };

    test('is the newest one until a day, from any price there is', () {
      final ledger = ledgerOf('''
$opens
2030-02-01 * "For each"
  Assets:Wallet  100 USD @ 1.30 SGD
  Assets:Cash  -130 SGD
2030-03-01 * "For all of it"
  Assets:Wallet  200 USD @@ 264 SGD
  Assets:Cash  -264 SGD
2030-04-01 price USD 1.35 SGD
2030-05-01 * "The other way round"
  Assets:Cash  -125 SGD @ 0.80 USD
  Assets:Wallet  100 USD
''');
      expect(rate(ledger, 'USD', Day(2030, 2, 28)), ('1.3', '2030-02-01'));
      expect(rate(ledger, 'USD', Day(2030, 3, 31)), ('1.32', '2030-03-01'));
      expect(rate(ledger, 'USD', Day(2030, 4, 30)), ('1.35', '2030-04-01'));
      expect(rate(ledger, 'USD', today), ('1.25', '2030-05-01'));
      // Before the first one, that one is still better than none.
      expect(rate(ledger, 'USD', Day(2030, 1, 5)), ('1.3', '2030-02-01'));
      expect(rate(ledger, 'EUR', today), isNull);
    });

    test('can lead through another currency, as with shares in dollars', () {
      final ledger = ledgerOf('''
$opens
2030-02-01 price USD 1.30 SGD
2030-03-01 * "Shares"
  Assets:Broker  10 ACME {20.00 USD}
  Assets:Broker  -200 USD
''');
      expect(rate(ledger, 'ACME', today), ('26', '2030-03-01 2030-02-01'));
    });

    test('of a bank’s row that names another currency counts only if nothing was paid', () {
      StatementRow row(String day, String amount, String foreign, String currency) => StatementRow(
        line: 2,
        day: Day.parse(day),
        amount: Decimal.parse(amount),
        text: 'HOTEL',
        foreign: AmountValue(Decimal.parse(foreign), currency),
      );
      const prices = '2030-02-01 price USD 0.90 EUR\n2030-02-02 price EUR 1.50 SGD\n';
      final ledger = ledgerOf('$opens\n$prices')
        ..importStatements([
          _file([
            _statement([
              row('2030-03-01', '-134.00', '-100.00', 'USD'),
              row('2030-03-02', '-44.00', '-5000', 'JPY'),
            ]),
          ]),
        ]);
      expect(rate(ledger, 'USD', today), ('1.35', '2030-02-01 2030-02-02'));
      expect(rate(ledger, 'JPY', today), ('0.0088', '2030-03-02'));
    });
  });

  group('the net worth', () {
    test('is in one currency, with the rate that was used and where that is from', () {
      final ledger = ledgerOf('''
$opens
2030-04-30 * "Start"
  Assets:Cash  1000 SGD
  Equity:Opening
2030-05-02 * "Changed some money"
  Assets:Wallet  100 USD @ 1.30 SGD
  Assets:Cash  -130 SGD
2030-05-03 * "Lunch"
  Expenses:Food  20 SGD
  Assets:Cash  -20 SGD
''');
      final overview = overviewOf(ledger);
      expect((overview.month, overview.day), (Month(2030, 5), Day(2030, 5, 31)));
      expect(overview.worth.text, r'S$980.00');
      expect(overview.change!.text, r'−S$20.00');
      expect([for (final (:month, worth: _) in overview.line) month.short], ['Apr', 'May']);

      final wallet = rowOf(overview, 'Wallet');
      expect((wallet.worth!.text, wallet.note), (r'S$130.00', r'US$100.00'));
      final RateUsed(:text, :day, opens: opened) = overview.rates.single;
      expect((text, day), (r'US$1 = S$1.30', '2 May'));
      final id = (opened as TransactionsPlace).entryId!;
      expect((ledger.entry(id)! as Transaction).narration, 'Changed some money');

      expect(overviewOf(ledger, month: Month(2030, 4)).worth.text, r'S$1,000.00');
      expect(rowOf(overviewOf(ledger, month: Month(2030, 4)), 'Wallet').worth!.text, r'S$0.00');
    });

    test('has what an account held when its first file starts in the months before too', () {
      final ledger = ledgerOf('''
$opens
2030-02-01 * "Start"
  Assets:Cash  100 SGD
  Equity:Opening
2030-04-01 * "Start"
  Assets:Wallet  1000 SGD
  Equity:Opening
2030-04-02 * "Lunch"
  Expenses:Food  20 SGD
  Assets:Wallet
''');
      final line = overviewOf(ledger, month: Month(2030, 4)).line;
      expect(
        [for (final (month: _, :worth) in line) worth.whole],
        [
          r'S$1,100', r'S$1,100', r'S$1,080', //
        ],
      );
    });

    group('in a period', () {
      const start =
          '''
$opens
2027-03-01 * "Start"
  Assets:Cash  100 SGD
  Equity:Opening
''';
      String year(int year, int amount) =>
          '''
$year-06-10 * "Pay"
  Assets:Cash  $amount SGD
  Income:Pay
''';
      final years = '$start${year(2027, 10)}${year(2028, 20)}${year(2029, 40)}${year(2030, 80)}';

      Overview over(Ledger ledger, Period period, {Month? month}) => OverviewQuery(
        month: month,
        period: period,
        today: Day(2030, 7, 20),
      ).answer(LedgerNow(ledger))!;
      (String, String) endsOf(Overview overview) =>
          (overview.line.first.month.iso, overview.line.last.month.iso);

      test('has the months of it, and says how much changed in it', () {
        final ledger = ledgerOf(years);
        final all = over(ledger, const AllTime());
        final newest = all.newest;
        expect(endsOf(all), ('2027-03', newest.iso));
        expect((all.before, all.estimate), (null, null));
        final (:since, :change, :isEstimate) = all.changeInPeriod!;
        expect((since, change.whole, isEstimate), (Month(2027, 3), r'S$150', false));

        final year = over(ledger, const LastYears(1));
        expect(year.line, hasLength(12));
        final three = over(ledger, const LastYears(3));
        expect(three.line, hasLength(36));
        expect(over(ledger, const LastYears(10)).line, hasLength(all.line.length));

        // What came in during January counts for a whole year too, so it starts in December.
        final one = over(ledger, Between(Month(2028, 12), Month(2028, 1)));
        expect(endsOf(one), ('2028-01', '2028-12'));
        expect(one.month, Month(2028, 12));
        expect(one.before!.month, Month(2027, 12));
        expect(one.changeInPeriod!.change.whole, r'S$20');
        expect(one.months, monthsUntil(Month(2028, 12)));
      });

      test('a month is worth the same in every one', () {
        final ledger = ledgerOf('''
$years
2029-09-01 * "Start"
  Assets:Wallet  1000 SGD
  Equity:Opening
''');
        final month = Month(2028, 3);
        final overviews = [
          over(ledger, const AllTime(), month: month),
          over(ledger, const LastYears(3), month: month),
          over(ledger, Between(month, Month(2028, 9)), month: month),
          over(ledger, Between(Month(2027, 5), month)),
        ];
        for (final overview in overviews) {
          expect((overview.month, overview.worth.whole), (month, r'S$1,110'));
          expect(rowOf(overview, 'Wallet').worth!.whole, r'S$1,000');
          expect(overview.months.last, month);
        }
      });

      test('says which months are only an estimate, and why', () {
        final ledger = ledgerOf('''
$years
2029-09-01 * "Start"
  Assets:Wallet  1000 SGD
  Equity:Opening
''');
        final estimate = over(ledger, const AllTime()).estimate!;
        expect(estimate.accounts, ['Wallet']);
        expect(estimate.units, isEmpty);
        expect(estimate.months, hasLength(30));
        expect(estimate.until, Month(2029, 9));
        expect(over(ledger, Between(Month(2029, 10), Month(2030, 3))).estimate, isNull);
        // The change since a month that is an estimate is one too.
        expect(over(ledger, const AllTime()).changeInPeriod!.isEstimate, isTrue);
      });

      test('an account with next to nothing in it puts nothing in doubt', () {
        final ledger = ledgerOf('''
$years
2029-09-01 * "Start"
  Assets:Wallet  0.50 SGD
  Equity:Opening
''');
        expect(over(ledger, const AllTime()).estimate, isNull);
      });

      test('says so if a price is only from later', () {
        final ledger = ledgerOf('''
$years
2028-02-01 * "A gift"
  Assets:Broker  3 FUND
  Income:Gifts
2029-02-01 price FUND 500 SGD
''');
        final estimate = over(ledger, const AllTime()).estimate!;
        expect(estimate.accounts, isEmpty);
        expect(estimate.units, ['FUND']);
        expect((estimate.months.length, estimate.until), (12, Month(2029, 2)));
        // So is the change until a month that is an estimate, also if the first one is known.
        final until = over(ledger, const AllTime(), month: Month(2028, 6));
        expect(until.changeInPeriod!.isEstimate, isTrue);
        expect(over(ledger, const AllTime()).changeInPeriod!.isEstimate, isFalse);
      });

      test('that the ledger has nothing for is the last year', () {
        final ledger = ledgerOf(years);
        for (final period in [
          Between(Month(2020, 1), Month(2021, 1)),
          Between(Month(2035, 1), Month(2036, 1)),
          Between(Month(2029, 1), Month(2029, 1)),
        ]) {
          expect(over(ledger, period).line, hasLength(12));
          expect(over(ledger, period).period, const LastYears(1));
        }
        expect(endsOf(over(ledger, Between(Month(2020, 1), Month(2027, 8)))), (
          '2027-03',
          '2027-08',
        ));
      });

      test('is written as short as it can be', () {
        expect(Between(Month(2028, 1), Month(2028, 12)).text, '2028');
        expect(Between(Month(2028, 3), Month(2028, 11)).text, 'Mar – Nov 2028');
        expect(Between(Month(2027, 3), Month(2028, 2)).text, 'Mar 2027 – Feb 2028');
      });
    });

    test('says what it leaves out, and never guesses', () {
      final ledger = ledgerOf('''
$opens
2030-05-01 * "Start"
  Assets:Cash  1000 SGD
  Assets:Wallet  5000 THB
  Assets:Broker  3 FUND
  Equity:Opening
''');
      final overview = overviewOf(ledger);
      expect(overview.worth.text, r'S$1,000.00');
      expect([
        for (final LeftOut(:text, :why) in overview.leftOut) (text, why),
      ], unorderedEquals([('฿5,000.00', 'no rate'), ('3\u00a0FUND', 'no price')]));
      expect(rowOf(overview, 'Wallet').worth, isNull);
      expect(rowOf(overview, 'Wallet').note, '฿5,000.00');
    });

    test('is what the accounts add up to, also if only part of one can be counted', () {
      final ledger = ledgerOf('''
$opens
2030-05-01 * "Start"
  Assets:Broker  1000 SGD
  Assets:Broker  3 FUND
  Assets:Broker  2 ACME {10.00 SGD}
  Equity:Opening
''');
      final overview = overviewOf(ledger), broker = rowOf(overview, 'Broker');
      expect(overview.worth.text, r'S$1,020.00');
      expect(overview.groups.single.worth, overview.worth);
      expect(broker.worth, overview.worth);
      expect(broker.note, startsWith('without 3\u00a0FUND'));
      expect(overview.leftOut.single.text, '3\u00a0FUND');
    });

    test('counts units at the last price, and says how old that is', () {
      final ledger = ledgerOf('''
$opens
2030-03-05 * "Bought"
  Assets:Broker  10 ACME {20.00 SGD}
  Assets:Cash  -200 SGD
2030-04-07 price ACME 25.00 SGD
2030-05-09 * "Lunch"
  Expenses:Food  20 SGD
  Assets:Cash  -20 SGD
''');
      final overview = overviewOf(ledger), broker = rowOf(overview, 'Broker');
      expect((broker.worth!.text, broker.note), (r'S$250.00', 'as of 7 Apr'));
      expect([for (final group in overview.groups) group.name], ['Cash', 'Investments']);
    });

    test('is said to be wrong if some units are from before a share split', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        _file(
          [
            _statement([
              StatementRow(
                line: 2,
                day: Day(2030, 5, 3),
                amount: null,
                text: 'Release',
                trade: Trade(
                  commodity: 'ACME',
                  quantity: Decimal.parse('10'),
                  price: Decimal.parse('20'),
                ),
              ),
            ]),
          ],
          problems: const [Problem(StatementFile.oldUnits, 'Some units are old.', line: 3)],
        ),
      ]);
      final row = overviewOf(ledger).groups.expand((group) => group.rows).single;
      expect(row.worth!.text, r'S$200.00');
      expect(row.problem, 'wrong, with units from before a share split');
    });
  });

  group('a month of an account', () {
    /// A letter for each month until May.
    String cells(Ledger ledger, String name) => [
      for (final MonthCell(:known) in rowOf(overviewOf(ledger), name).cells)
        switch (known) {
          Known.addsUp => '+',
          Known.gap => '!',
          Known.noBalance => '-',
          Known.noFile => '?',
          Known.nothing => '.',
        },
    ].join();

    Statement month(
      int month, {
      required String before,
      required String after,
      String? out,
      bool addsUp = true,
    }) => _statement(
      [
        StatementRow(
          line: 2,
          day: Day(2030, month, 15),
          amount: Decimal.parse(out ?? '-10.00'),
          text: 'SHOP $month',
        ),
      ],
      stated: [_held(Month(2030, month).first, before), _held(Month(2030, month + 1).first, after)],
      addsUp: addsUp,
    );

    test('adds up, has a gap, or has no file', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        _file([month(1, before: '100.00', after: '90.00')]),
        _file([month(2, before: '90.00', after: '80.00')]),
        // Something happened in March, and what April’s file says isn’t what is in it.
        _file([month(4, before: '70.00', after: '40.00', addsUp: false)], name: 'april.csv'),
        _file([month(5, before: '40.00', after: '30.00')]),
      ]);
      expect(cells(ledger, 'Kestrel •••• 1234'), '.......++?!+');

      final overview = overviewOf(ledger), row = rowOf(overview, 'Kestrel •••• 1234');
      expect(overview.cells[Known.addsUp], 3);
      final april = (row.cells[10].opens! as FilesPlace).fileId;
      expect(
        april,
        ledger.changes.all('file').singleWhere((f) => f.fields['name'] == 'april.csv').id,
      );
      expect(row.cells[9].opens, const FilesPlace());
      expect(row.cells[0].opens, isNull);

      final [gap, march, missing, ...] = NeedsQuery(today: today).answer(LedgerNow(ledger));
      expect(gap.title, 'Kestrel •••• 1234 doesn’t add up');
      expect(gap.detail, contains(r'S$20.00 that went out is missing'));
      expect((gap.opens as FilesPlace).fileId, april);
      expect(march.detail, contains('between 1 Mar and 31 Mar'));
      expect(missing.title, 'Kestrel •••• 1234 has no file for March');

      // From then on every number is off by it, also where the cells are green: the bank says 30.
      expect((row.worth!.text, row.problem), (r'S$60.00', r'−S$30.00 missing'));
      final [inMarch, inApril] = overview.leftOut;
      expect((inMarch.text, inApril.text), (r'−S$10.00', r'−S$20.00'));
      expect((inApril.opens as FilesPlace).fileId, april);
      expect(inApril.why, 'missing in Kestrel •••• 1234');
      expect(overviewOf(ledger, month: Month(2030, 2)).leftOut, isEmpty);
    });

    test('leads to the file with the balance if nothing happened in the account', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        _file([
          _statement(
            [],
            stated: [_held(Day(2030, 4, 1), '90.00'), _held(Day(2030, 5, 1), '90.00')],
          ),
        ]),
      ]);
      final row = rowOf(overviewOf(ledger), 'Kestrel •••• 1234');
      expect(row.worth!.text, r'S$90.00');
      final april = row.cells.last.opens! as FilesPlace;
      expect(april.fileId, ledger.changes.all('file').single.id);
      expect(row.opens.account, 'Assets:Kestrel:1234');
    });

    test('has no balance to check with if the bank gives none, until a person gives one', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        _file([
          _statement([
            for (final (i, day) in ['2030-04-03', '2030-05-20'].indexed)
              StatementRow(
                line: i + 2,
                day: Day.parse(day),
                amount: Decimal.parse('-10.00'),
                text: 'SHOP',
              ),
          ]),
        ]),
      ]);
      expect(cells(ledger, 'Kestrel •••• 1234'), '..........--');
      expect(overviewOf(ledger).leftOut.single.why, 'balance not known');
      expect(rowOf(overviewOf(ledger), 'Kestrel •••• 1234').worth, isNull);

      final need = NeedsQuery(today: today).answer(LedgerNow(ledger)).first;
      expect(need.title, 'What is in Kestrel •••• 1234 isn’t known');
      expect(need.balance!.first, Day(2030, 4, 3));
      Message give(String amount, String day) =>
          SetBalance(need.balance!, amount: amount, day: day).make(LedgerNow(ledger), (_) {});
      expect(() => give('a lot', '3 Apr 2030'), throwsFormatException);
      expect(() => give('1.234,50', '3 Apr 2030'), throwsFormatException);
      expect(() => give('100', '31 Apr 2030'), throwsFormatException);
      expect(
        give('1,234.50', '3 Apr 2030').text,
        r'Kestrel •••• 1234 counts from S$1,234.50 on 3 Apr 2030',
      );
      expect(
        const ShellQuery().answer(LedgerNow(ledger)).lastChange!.label,
        'Set the balance of Kestrel •••• 1234 on 3 Apr 2030',
      );
      final overview = overviewOf(ledger);
      expect(overview.worth.text, r'S$1,214.50');
      expect(overview.leftOut, isEmpty);
    });

    test('is the last one that most accounts have a file for', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      Statement of(String number, int month) => _statement([
        StatementRow(line: 2, day: Day(2030, month, 5), amount: Decimal.one, text: 'INTEREST'),
      ], number: number);
      ledger.importStatements([
        for (final number in ['1111', '2222', '3333'])
          for (final month in [3, 4]) _file([of(number, month)]),
        _file([of('1111', 5)]),
      ]);
      expect(overviewOf(ledger).month, Month(2030, 4));
      ledger.importStatements([
        _file([of('2222', 5)]),
      ]);
      expect(overviewOf(ledger).month, Month(2030, 5));
    });
  });

  group('spending', () {
    String month(int month, String food, [String rest = '']) =>
        '''
2030-${'$month'.padLeft(2, '0')}-10 * "Food"
  Expenses:Food  $food SGD
  Assets:Cash
$rest
''';

    test('is compared with a usual month, and says what stands out', () {
      final ledger = ledgerOf(
        '$opens\n2030-01-01 open Expenses:Rent\n'
        '${month(1, '900')}'
        '${month(2, '100', '2030-02-01 * "Rent"\n  Expenses:Rent  500 SGD\n  Assets:Cash')}'
        '${month(3, '110')}${month(4, '120')}${month(5, '200')}',
      );
      final Spending(:rows, :sorted, :unsorted, :above) = spendingOf(ledger);
      expect(sorted.text, r'S$200.00');
      expect(unsorted.amount, Decimal.zero);
      // January is the first month, so it may not be whole. Nothing was spent on rent in May.
      expect(
        [
          for (final SpendingRow(:name, :amount, :usual) in rows)
            (name, amount.whole, usual!.whole),
        ],
        [('Food', r'S$200', r'S$110'), ('Rent', r'S$0', r'S$167')],
      );
      expect(above, ('Food', Money(Decimal.parse('90.00'), 'SGD')));
      final TransactionFilter(:category, period: opened) =
          (rows.first.opens as TransactionsPlace).filter;
      expect((category, opened), ('Expenses:Food', Month(2030, 5).only));
    });

    test('has what isn’t sorted apart, and doesn’t call that usual', () {
      String unsorted(int month) =>
          '2030-0$month-11 * "?"\n  Expenses:To-Review  300 SGD\n  Assets:Cash\n';
      final ledger = ledgerOf(
        '$opens\n2030-01-01 open Expenses:To-Review\n'
        '${month(1, '1')}${month(2, '100', unsorted(2))}${month(3, '110')}'
        '${month(4, '120')}${month(5, '200', unsorted(5))}',
      );
      final spending = spendingOf(ledger);
      expect((spending.sorted.text, spending.unsorted.text), (r'S$200.00', r'S$300.00'));
      // February is mostly unsorted, which leaves two months.
      expect(spending.rows.single.usual, isNull);
      expect((spending.opensUnsorted as TransactionsPlace).filter.isUnsorted, isTrue);
    });

    test('says that what trades cost isn’t in it', () {
      final ledger = ledgerOf('''
$opens
2030-01-01 open Expenses:To-Review
${month(4, '10')}
${month(5, '10')}
2030-05-12 * "Bought"
  Assets:Broker  10 ACME {20.00 SGD}
  Expenses:To-Review  5.00 SGD
  Assets:Cash
''');
      final spending = spendingOf(ledger);
      expect((spending.sorted.text, spending.unsorted.amount), (r'S$10.00', Decimal.zero));
      expect(spending.tradesApart, 1);
      expect(spendingOf(ledger, month: Month(2030, 4)).tradesApart, 0);
    });

    test('says what has no rate, so that it isn’t in it', () {
      final ledger = ledgerOf('''
$opens
${month(5, '10')}
2030-05-12 * "Abroad"
  Expenses:Food  500 THB
  Assets:Wallet
''');
      final spending = spendingOf(ledger);
      expect(spending.sorted.text, r'S$10.00');
      expect([for (final money in spending.withoutRate) money.text], ['฿500.00']);
    });

    test('has the smallest categories in one row', () {
      final ledger = ledgerOf(
        [
          opens,
          for (var i = 10; i < 25; i++) '2030-01-01 open Expenses:Kind$i',
          for (var i = 10; i < 25; i++)
            '2030-05-$i * "A"\n  Expenses:Kind$i  $i.00 SGD\n  Assets:Cash\n',
        ].join('\n'),
      );
      final Spending(:rows, :sorted) = spendingOf(ledger);
      expect(rows, hasLength(12));
      expect((rows.last.name, rows.last.amount.text), ('4 others', r'S$46.00'));
      expect((rows.last.count, rows.first.count), (4, 1));
      expect(rows.fold(Decimal.zero, (sum, row) => sum + row.amount.amount), sorted.amount);
    });

    test('is so far if the month isn’t over', () {
      final ledger = ledgerOf('$opens\n${month(5, '10')}${month(6, '20')}');
      final overview = overviewOf(ledger);
      expect((overview.month, overview.day), (Month(2030, 6), Day(2030, 6, 10)));
      expect(spendingOf(ledger).isSoFar, isTrue);
    });
  });

  test('what is surely proposed counts under its category, and leaves what isn’t sorted', () {
    final demo = Demo(), ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    demo.fill(ledger);
    final now = LedgerNow(ledger), month = demo.lastMonth;
    final spending = SpendingQuery(
      month: month,
      whose: const Everyone(),
      today: demo.today,
    ).answer(now);
    final Spending(:rows, :proposed, :unsorted, :wentOut) = spending;
    final rent = rows.singleWhere((row) => row.name == 'Rent');
    expect((rent.isProposed, rent.proposed), (true, rent.amount));
    expect(rows.fold(Decimal.zero, (sum, row) => sum + row.proposed.amount), proposed.amount);

    // Without what is proposed, the total is the same and more of it isn’t sorted.
    final plain = now.spendingOf(const Everyone());
    expect(plain.of([allSpending], month), wentOut);
    expect(plain.of(['Expenses:To-Review'], month).amount, unsorted.amount + proposed.amount);

    TransactionList opened(Place place) =>
        TransactionsQuery((place as TransactionsPlace).filter, today: demo.today).answer(now);
    expect(opened(rent.opens).about!.title, 'Rent, with what is proposed in November');
    final left = opened(spending.opensUnsorted);
    expect(left.rows, isNotEmpty);
    expect(left.about!.text, contains(unsorted.text));
    expect(left.about!.title, 'Not sorted yet, without what is proposed in November');
    // Those that are only proposed can still be told from the others.
    final TransactionFilter(:category, :period) = (rent.opens as TransactionsPlace).filter;
    final waiting = TransactionsPlace(
      filter: TransactionFilter(
        category: category,
        period: period,
        isUnsorted: true,
        isAsInReport: true,
      ),
    );
    expect(opened(waiting).rows, isNotEmpty);
    // The reports with this month, for what came in and what was kept.
    final kept = spending.opensKept as ReportsPlace;
    expect((kept.kind, kept.back, kept.month), (ReportKind.cash, 0, month));
  });

  test('the net worth leads to the report that has it, also from years before', () {
    final demo = Demo(months: 30), ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    demo.fill(ledger);
    final now = LedgerNow(ledger);
    final backs = <int>{};
    for (var month = demo.lastMonth; ; month += -1) {
      final overview = OverviewQuery(
        month: month,
        period: const AllTime(),
        today: demo.today,
      ).answer(now)!;
      if (month == overview.oldest) {
        // What the accounts started with is in no report.
        expect(overview.opensReport, isNull);
        break;
      }
      final opened = overview.opensReport! as ReportsPlace;
      final report = ReportQuery(
        span: opened.span,
        back: opened.back,
        today: demo.today,
      ).answer(now)!;
      backs.add(report.back);
      expect(report.changes[report.months.indexOf(month)].to, overview.worth.amount);
    }
    expect(backs, {0, 1, 2});
  });

  test('a month before the period widens it, and one in it doesn’t', () {
    final demo = Demo(months: 50), ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    demo.fill(ledger);
    final now = LedgerNow(ledger);
    Overview of(Period period) => OverviewQuery(period: period, today: demo.today).answer(now)!;
    final year = of(const LastYears(1)), last = year.newest;
    expect(year.isUntilFiles, isTrue);
    expect(year.periodWith(last + -11), const LastYears(1));
    expect(year.periodWith(last + -12), const LastYears(3));
    expect(year.periodWith(last + -36), const LastYears(5));
    expect(year.periodWith(year.oldest), const LastYears(5));
    expect(of(const AllTime()).periodWith(last), const AllTime());
    final own = Between(last + -30, last + -20), some = of(own);
    expect(some.periodWith(last + -25), own);
    expect(some.periodWith(last + -19), const LastYears(3));
    expect(some.periodWith(last), const LastYears(1));
    // It is the month that is shown then.
    for (final month in [last + -12, last + -36, year.oldest]) {
      final to = OverviewQuery(
        month: month,
        period: year.periodWith(month),
        today: demo.today,
      ).answer(now)!;
      expect(to.month, month);
    }
  });

  test('every number of the demo leads to something that is there', () {
    final demo = Demo(), ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    demo.fill(ledger);
    final now = LedgerNow(ledger);
    final overview = OverviewQuery(today: demo.today).answer(now)!;
    final needs = NeedsQuery(today: demo.today).answer(now);
    final spending = SpendingQuery(
      month: overview.month,
      whose: overview.whose,
      today: demo.today,
    ).answer(now);
    expect(overview.month, demo.lastMonth);
    expect(needs.first.title, 'UOB card •••• 4417 doesn’t add up');
    expect(needs.last.title, endsWith('questions to review'));

    bool isAnyIn(TransactionFilter filter) => filter.isAsInReport
        ? TransactionsQuery(filter, today: demo.today).answer(now).rows.isNotEmpty
        : ledger.book.transactions.any(
            (t) =>
                (filter.period?.has(t.day) ?? true) &&
                [?filter.account, ?filter.category].every(
                  (wanted) =>
                      t.postings.any((posting) => '${posting.account}:'.startsWith('$wanted:')),
                ),
          );

    final files = {for (final file in ledger.changes.all('file')) file.id};
    final places = [
      for (final group in overview.groups)
        for (final row in group.rows) ...[row.opens, for (final cell in row.cells) ?cell.opens],
      for (final rate in overview.rates) rate.opens,
      for (final row in spending.rows) row.opens,
      spending.opens,
      spending.opensUnsorted,
      for (final need in needs) need.opens,
    ];
    for (final place in places.toSet()) {
      switch (place) {
        case TransactionsPlace(:final entryId?):
          expect(ledger.entry(entryId), isNotNull);
        case TransactionsPlace(:final filter):
          expect(
            isAnyIn(filter),
            isTrue,
            reason: '${filter.account} ${filter.category} ${filter.period?.first}',
          );
        case FilesPlace(:final fileId?):
          expect(files, contains(fileId));
        default:
          break;
      }
    }

    // The groups are the net worth, and it is the same in the months before.
    Decimal sum(Overview of) =>
        of.groups.fold(Decimal.zero, (sum, group) => sum + group.worth.amount);
    for (final month in [demo.lastMonth, demo.lastMonth + -4]) {
      final of = OverviewQuery(month: month, today: demo.today).answer(now)!;
      expect(sum(of), of.worth.amount);
    }
  });

  test('a problem opens the file it is in, also if another has the same name', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    StatementFile file(String number, String balance, {bool isRead = true}) => _file(
      [
        _statement([], number: number, stated: [_held(Day(2030, 5, 1), balance)]),
      ],
      name: 'transactions.csv',
      problems: [
        if (!isRead) const Problem(StatementFile.unreadRow, 'Line 7 can’t be read.', line: 7),
      ],
    );
    ledger.importStatements([
      file('1111', '10.00', isRead: false),
      file('2222', '20.00'),
      file('2222', '25.00'),
    ]);
    final needs = NeedsQuery(today: today).answer(LedgerNow(ledger));
    String accountIn(Need need) {
      final id = (need.opens as FilesPlace).fileId!;
      return FileQuery(id).answer(LedgerNow(ledger))!.title;
    }

    final unread = needs.firstWhere((need) => need.title.contains('couldn’t be read'));
    expect((unread.opens as FilesPlace).line, 7);
    expect(accountIn(unread), 'Kestrel •••• 1111');
    final disagreeing = needs.firstWhere((need) => need.title.startsWith('Files disagree'));
    expect(accountIn(disagreeing), 'Kestrel •••• 2222');
  });

  test('each currency of an account needs a balance of its own', () {
    final ledger = Ledger.inMemory()
      ..importStatements([
        for (final currency in ['SGD', 'USD'])
          bankFile('Wren', '700005678', [('05-03', '-10.00', 'SHOP')], currency: currency),
      ]);
    addTearDown(ledger.close);
    final needs = NeedsQuery(today: today).answer(LedgerNow(ledger));
    expect(
      [
        for (final need in needs)
          if (need.balance != null) need.title,
      ],
      ['What is in Wren •••• 5678 SGD isn’t known', 'What is in Wren •••• 5678 USD isn’t known'],
    );
  });

  test('there is nothing to show in an empty ledger', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final now = LedgerNow(ledger);
    expect(OverviewQuery(today: today).answer(now), isNull);
    expect(NeedsQuery(today: today).answer(now), isEmpty);
  });
}

StatedBalance _held(Day day, String amount) => StatedBalance(day, Decimal.parse(amount));

var _files = 0;

/// An invented file, unlike any before.
StatementFile _file(
  List<Statement> statements, {
  String? name,
  List<Problem> problems = const [],
}) => StatementFile(
  name: name ?? 'kestrel-${_files + 1}.csv',
  bytes: utf8.encode('${++_files}'),
  format: 'sg.kestrel.account',
  statements: statements,
  problems: problems,
);

Statement _statement(
  List<StatementRow> rows, {
  String number = '700001234',
  List<StatedBalance> stated = const [],
  bool addsUp = true,
}) => Statement(
  account: BankAccount(bank: 'Kestrel', number: number, ledgerAccount: 'Assets:Kestrel'),
  currency: 'SGD',
  rows: rows,
  stated: stated,
  proof: stated.isEmpty
      ? Proof.noBalance
      : addsUp
      ? Proof.addsUp
      : Proof.doesNotAddUp,
);
