import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/overview/held.dart';
import 'package:views/src/reports/flows.dart';
import 'package:views/views.dart';

/// The sum has to close: what somebody had, what came in and went out, and what prices did, is what
/// they have. Every part is worked out by itself, so these tests can fail.
void main() {
  Decimal d(String text) => Decimal.parse(text);

  Ledger ledgerOf(String text) {
    final folder = Directory.systemTemp.createTempSync('flows');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    final ledger = Ledger.inMemory()..importBeancount(file.path);
    addTearDown(ledger.close);
    return ledger;
  }

  const opens = '''
2030-01-01 open Assets:Bank
2030-01-01 open Assets:Hers
2030-01-01 open Assets:Ours
2030-01-01 open Assets:Wallet
2030-01-01 open Assets:Broker
2030-01-01 open Assets:CPF:Ordinary
2030-01-01 open Assets:Bank:SRS
2030-01-01 open Assets:In-Transit
2030-01-01 open Liabilities:Bank:Loan
2030-01-01 open Equity:Opening
2030-01-01 open Income:Salary
2030-01-01 open Income:Contributions
2030-01-01 open Income:Dividends
2030-01-01 open Expenses:Food
2030-01-01 open Expenses:Loan-Interest
2030-01-01 open Expenses:Health
2030-01-01 open Expenses:To-Review
2030-01-05 * "Start"
  Assets:Bank  1000 SGD
  Equity:Opening
''';

  /// How February changed what somebody has, which has to close.
  WorthChange february(Ledger ledger, [Whose whose = const Everyone()]) {
    final now = LedgerNow(ledger);
    final wealth = Wealth(now, [Month(2030, 1), Month(2030, 2)]).of(whose);
    final change = WorthChange.at(now, wealth, 1);
    expect(change.isClosed, isTrue, reason: 'The rest is ${change.rest}');
    return change;
  }

  WorthChange of(String text) => february(ledgerOf('$opens$text'));

  void expectParts(
    WorthChange change, {
    String cameIn = '0',
    String wentOut = '0',
    String cpfIn = '0',
    String cpfOut = '0',
    String prices = '0',
    Map<OtherChange, String> others = const {},
  }) {
    expect(
      {
        'cameIn': change.cameIn,
        'wentOut': change.wentOut,
        'cpfIn': change.cpfIn,
        'cpfOut': change.cpfOut,
        'prices': change.prices,
        ...change.others,
      },
      {
        'cameIn': d(cameIn),
        'wentOut': d(wentOut),
        'cpfIn': d(cpfIn),
        'cpfOut': d(cpfOut),
        'prices': d(prices),
        for (final MapEntry(:key, :value) in others.entries) key: d(value),
      },
    );
  }

  test('what came in and went out is all that changed it', () {
    final change = of('''
2030-02-01 * "Salary"
  Assets:Bank  500 SGD
  Income:Salary
2030-02-28 * "Lunch"
  Assets:Bank  -20.50 SGD
  Expenses:Food
2030-02-28 * "Money back"
  Assets:Bank  5 SGD
  Expenses:Food
2030-03-01 * "Not February"
  Assets:Bank  -7 SGD
  Expenses:Food
''');
    expectParts(change, cameIn: '500', wentOut: '15.50');
    expect((change.from, change.to, change.kept), (d('1000'), d('1484.50'), d('484.50')));
  });

  test(
    'moving money between own accounts is nothing, also to the SRS or while it is on its way',
    () {
      expectParts(
        of('''
2030-02-03 * "Top-up"
  Assets:Bank  -100 SGD
  Assets:Bank:SRS  100 SGD
2030-02-28 * "Leaves"
  Assets:Bank  -50 SGD
  Assets:In-Transit  50 SGD
2030-03-02 * "Arrives"
  Assets:Bank:SRS  50 SGD
  Assets:In-Transit  -50 SGD
'''),
      );
    },
  );

  test('the CPF is apart, and a loan that it pays costs only the interest', () {
    final change = of('''
2030-01-06 * "Loan"
  Liabilities:Bank:Loan  -5000 SGD
  Equity:Opening
2030-01-06 * "CPF"
  Assets:CPF:Ordinary  3000 SGD
  Equity:Opening
2030-02-10 * "Contribution"
  Assets:CPF:Ordinary  800 SGD
  Income:Contributions
2030-02-12 * "Home loan"
  Assets:CPF:Ordinary  -600 SGD
  Liabilities:Bank:Loan  450 SGD
  Expenses:Loan-Interest  150 SGD
2030-02-14 * "Home loan"
  Assets:Bank  -60 SGD
  Liabilities:Bank:Loan  45 SGD
  Expenses:Loan-Interest  15 SGD
''');
    expectParts(change, wentOut: '15', cpfIn: '800', cpfOut: '150');
    expect(change.change, d('635'));
  });

  test('what two accounts paid together is divided, and so is a salary with its CPF', () {
    expectParts(
      of('''
2030-02-01 * "Salary"
  Assets:Bank  800 SGD
  Assets:CPF:Ordinary  370 SGD
  Income:Salary
2030-02-05 * "Hospital"
  Assets:Bank  -30 SGD
  Assets:CPF:Ordinary  -70 SGD
  Expenses:Health
'''),
      cameIn: '800',
      cpfIn: '370',
      wentOut: '30',
      cpfOut: '70',
    );
  });

  test('a rate that moves is a price, and what was spent has the rate of its day', () {
    // 100 dollars at 1.30 in January. In February 40 are spent at 1.40, and the rest ends at 1.50.
    expectParts(
      of('''
2030-01-05 price USD 1.30 SGD
2030-01-05 * "Start"
  Assets:Wallet  100 USD
  Equity:Opening
2030-02-10 price USD 1.40 SGD
2030-02-10 * "Dinner"
  Assets:Wallet  -40 USD
  Expenses:Food
2030-02-25 price USD 1.50 SGD
'''),
      wentOut: '56',
      // 40 × 0.10 and 60 × 0.20
      prices: '16',
    );
  });

  test('shares win and lose by their price, and the fee is spent', () {
    final change = of('''
2030-02-04 * "Bought"
  Assets:Broker  10 ACME {20 SGD}
  Expenses:Food  2 SGD
  Assets:Bank  -202 SGD
2030-02-20 * "Dividend"
  Assets:Bank  3 SGD
  Income:Dividends
2030-02-27 price ACME 18.50 SGD
''');
    expectParts(change, cameIn: '3', wentOut: '2', prices: '-15');
  });

  test('a share split changes nothing but the number, also if its cost had to be rounded', () {
    for (final (units, each, rest) in [
      ('80', '2.50', ''),
      ('30', '6.666667', '\n  Equity:Opening  -0.000010 SGD'),
    ]) {
      final change = of('''
2030-01-10 * "Shares"
  Assets:Broker  10 ACME {20 SGD}
  Assets:Bank  -200 SGD
2030-01-20 price ACME 24 SGD
2030-02-10 * "Split"
  Assets:Broker  -10 ACME {20 SGD}
  Assets:Broker  $units ACME {$each SGD, 2030-01-10}$rest
2030-02-20 price ACME 12 SGD
''');
      expectParts(change, prices: units == '80' ? '720' : '120');
    }
  });

  test('shares of a company that was split off come out of the price of the old ones', () {
    for (final (each, rest) in [('8', ''), ('7.999999', '\n  Equity:Rounding  0.000005 SGD')]) {
      final change = of('''
2030-01-10 * "Shares"
  Assets:Broker  10 ACME {20 SGD}
  Assets:Bank  -200 SGD
2030-01-20 price ACME 24 SGD
2030-02-10 * "Spin-off"
  investment: "spin-off"
  Assets:Broker  -10 ACME {20 SGD}
  Assets:Broker  10 ACME {16 SGD, 2030-01-10}
  Assets:Broker  5 WREN {$each SGD, 2030-01-10}$rest
2030-02-10 price WREN 9 SGD
2030-02-20 price ACME 19 SGD
''');
      // 45 more in the new ones, and 50 less in the old ones.
      expectParts(change, prices: '-5');
    }
  });

  test('shares that came for nothing with others are worth something by their price', () {
    final change = of('''
2030-01-10 * "Shares"
  Assets:Broker  10 ACME {20 SGD}
  Assets:Bank  -200 SGD
2030-01-20 price ACME 20 SGD
2030-02-10 * "Spin-off"
  investment: "spin-off"
  Assets:Broker  5 WREN {0 SGD, 2030-01-10}
2030-02-10 price WREN 9 SGD
''');
    expectParts(change, prices: '45');
  });

  test('what an exchange lost against the rate of that day is a price too', () {
    expectParts(
      of('''
2030-02-04 price USD 1.40 SGD
2030-02-04 * "Exchange"
  Assets:Wallet  100 USD @@ 145 SGD
  Assets:Bank  -145 SGD
2030-02-05 price USD 1.40 SGD
'''),
      prices: '-5',
    );
  });

  test('a balance that somebody set is said to be that', () {
    expectParts(
      of('''
2030-02-04 * "Count"
  Assets:Bank  -12 SGD
  Equity:Opening
'''),
      others: {OtherChange.setBalance: '-12'},
    );
  });

  test(
    'an account that comes later was there before, and doesn’t look like money that came in',
    () {
      final change = of('''
2030-02-04 * "First file"
  Assets:Wallet  300 SGD
  Equity:Opening
2030-02-06 * "Lunch"
  Assets:Wallet  -10 SGD
  Expenses:Food
''');
      expectParts(change, wentOut: '10');
      expect(change.from, d('1300'));
    },
  );

  test('what goes where nothing is known is said to have gone there', () {
    // No price leads to THB.
    expectParts(
      of('''
2030-02-04 * "Cash for the trip"
  Assets:Wallet  500 THB {0 SGD}
  Assets:Bank  -20 SGD
  Expenses:Food
'''),
      wentOut: '20',
      others: const {},
    );
    expectParts(
      of('''
2030-02-04 * "Lunch abroad"
  Assets:Wallet  -500 THB
  Expenses:Food
'''),
    );
  });

  test('a trade that isn’t sorted yet isn’t spending, and is still in the sum', () {
    expectParts(
      of('''
2030-02-04 * "Bought"
  Assets:Broker  10 ACME {20 SGD}
  Expenses:To-Review  -200 SGD
'''),
      others: {OtherChange.openTrades: '200'},
    );
  });

  group('for each person', () {
    Ledger ofTwo(String text) {
      final ledger = ledgerOf('$opens$text');
      for (final (account, people) in [
        ('Assets:Bank', ['Adrian']),
        ('Assets:Hers', ['Mei']),
        ('Assets:Ours', ['Adrian', 'Mei']),
        ('Assets:Wallet', ['Mei']),
      ]) {
        SetOwners(account, people).make(LedgerNow(ledger), (_) {});
      }
      return ledger;
    }

    const adrian = OnePerson('Adrian'), mei = OnePerson('Mei');

    test('what one gives the other isn’t income or spending', () {
      final ledger = ofTwo('''
2030-02-04 * "Pocket money"
  Assets:Bank  -100 SGD
  Assets:Hers  99 SGD
  Expenses:Food  1 SGD
2030-02-10 * "To ours"
  Assets:Bank  -40 SGD
  Assets:In-Transit  40 SGD
2030-02-12 * "From Adrian"
  Assets:Ours  40 SGD
  Assets:In-Transit  -40 SGD
2030-02-14 * "Dinner"
  Assets:Ours  -10.01 SGD
  Expenses:Food
''');
      expectParts(february(ledger), wentOut: '11.01');
      expectParts(
        february(ledger, adrian),
        wentOut: '6.01',
        others: {OtherChange.betweenPeople: '-119'},
      );
      expectParts(february(ledger, mei), wentOut: '5', others: {OtherChange.betweenPeople: '119'});
    });

    test('an exchange from one to the other has both parts', () {
      final ledger = ofTwo('''
2030-02-04 price USD 1.40 SGD
2030-02-04 * "Dollars for Mei"
  Assets:Wallet  100 USD @@ 145 SGD
  Assets:Bank  -145 SGD
2030-02-05 price USD 1.40 SGD
''');
      expectParts(february(ledger), prices: '-5');
      final [his, hers] = [february(ledger, adrian), february(ledger, mei)];
      expect(his.prices + hers.prices, d('-5'));
      expect(his.other + hers.other, Decimal.zero);
      expect((his.change, hers.change), (d('-145'), d('140')));
    });
  });

  group('in the demo', () {
    late Ledger demo;
    setUpAll(() => Demo().fill(demo = Ledger.inMemory()));
    tearDownAll(() => demo.close());
    const people = ['Adrian', 'Mei', 'Theo'];

    test('every month closes to the cent, for everyone and for each', () {
      for (final (i, account) in AllOwnersQuery().answer(LedgerNow(demo)).indexed) {
        if (i % 4 == 3) continue;
        final owners = people.sublist(i % 3, i % 3 + 1 + i % (3 - i % 3));
        SetOwners(account.account, owners).make(LedgerNow(demo), (_) {});
      }
      final now = LedgerNow(demo), last = Demo().lastMonth;
      final months = [for (var back = 14; back >= 0; back--) last + -back];
      final all = Wealth(now, months);
      var hasPrices = false, hasOthers = false;
      for (final whose in [const Everyone(), for (final name in people) OnePerson(name)]) {
        final wealth = all.of(whose), changes = <WorthChange>[];
        for (var i = 1; i < months.length; i++) {
          final change = WorthChange.at(now, wealth, i), month = months[i];
          changes.add(change);
          final reason = '$whose ${month.full}: ${change.rest} of ${change.mostRest}';
          expect(change.isClosed, isTrue, reason: reason);
          if (whose is Everyone) expect(change.rest.abs() < d('0.0001'), isTrue, reason: reason);
          hasPrices = hasPrices || !change.prices.isZero;
          hasOthers = hasOthers || change.others.isNotEmpty;
          expect(change.from, wealth.totalAt(i - 1).amount);
          expect(change.to, wealth.totalAt(i).amount);

          // The categories are those of the other screens, whether the CPF paid or not.
          for (final (top, sign) in [('Income', 1), ('Expenses', -1)]) {
            final flows = [
              for (final flow in Flows.of(now, whose).inMonth(month))
                if (flow.category.startsWith(top)) flow.amount,
            ].fold(Decimal.zero, (sum, amount) => sum + amount);
            final totals = top == 'Income' ? now.incomeOf(whose) : now.spendingOf(whose);
            expect(
              inCents(sign > 0 ? flows : -flows, 'SGD'),
              totals.of([top], month),
              reason: '$reason $top',
            );
          }
        }
        final together = WorthChange.over(changes);
        expect(together.isClosed, isTrue);
        expect(together.change, wealth.totalAt(14).amount - wealth.totalAt(0).amount);
      }
      expect((hasPrices, hasOthers), (true, true));
    });
  });
}
