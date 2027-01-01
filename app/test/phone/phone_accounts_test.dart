import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, Posting;
import 'package:pursefolk/src/parts/figure.dart';
import 'package:pursefolk/src/phone/page_button.dart';

import '../support.dart';
import 'phone_support.dart';

/// The page with every account on the phone.
void main() {
  late Ledger demo;
  setUp(() => demo = demoLedger());
  tearDown(() => demo.close());

  /// So that all of the list is there.
  const tall = Size(390, 2400);

  Ledger ledgerOf(String text) {
    final folder = Directory.systemTemp.createTempSync('accounts');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    final ledger = Ledger.inMemory()..importBeancount(file.path);
    addTearDown(ledger.close);
    return ledger;
  }

  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text(what as String).hitTestable());
    await tester.pumpAndSettle();
  }

  Finder row(String name) => find.widgetWithText(ListRow, name);
  Finder inRow(String name, String text) =>
      find.descendant(of: row(name).last, matching: find.text(text));
  int rows(WidgetTester tester) => tester.widgetList(find.byType(ListRow)).length;
  Future<App> show(
    WidgetTester tester,
    Ledger ledger, {
    Whose whose = const Everyone(),
    Month? month,
    PretendedLedgers? phones,
    Size size = tall,
  }) => pumpPhone(
    tester,
    ledger,
    place: AccountsPlace(whose: whose, month: month),
    phones: phones,
    size: size,
  );

  testPhone('each account says what changed, and the line above them what that comes to', (
    tester,
  ) async {
    await show(tester, demo);
    expect(find.text('Net worth on 30 November'), findsOne);
    expect(
      tester.getRect(find.text('Net worth on 30 November')).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(Figure).first).top),
      reason: 'It says what the number is before that, as on the Overview.',
    );
    expect(find.text(r'Since October, up S$3,382 in all'), findsOne);
    expect(inRow('DBS •••• 2225', '−1,418.44'), findsOne);
    expect(inRow('OCBC •••• 2333', '+1,636.20'), findsOne);
    // Nothing is known about these two since then.
    for (final name in ['Wise', 'Citi card •••• 7731']) {
      expect(
        find.descendant(of: row(name), matching: find.textContaining(RegExp(r'^[+−][\d,.]+$'))),
        findsNothing,
      );
    }
    expect(
      find.bySemanticsLabel(
        RegExp(r'^OCBC •••• 2333, S\$37,504\.03, \+S\$1,636\.20 since October'),
      ),
      findsOne,
    );
  });

  testPhone('the card leads to the accounts that need a look, and back to all', (tester) async {
    await show(tester, demo);
    expect(rows(tester), 9);
    await tap(
      tester,
      find.bySemanticsLabel('4 accounts need a look, 2 things aren’t in these numbers. Show them'),
    );
    expect(rows(tester), 4);
    expect(find.text('Showing 4 of 9 accounts'), findsOne);
    expect(row('Citi card •••• 7731'), findsOne);
    expect(row('UOB One'), findsNothing);
    expect(find.text('Investments'), findsNothing);
    // The sums are of all accounts.
    expect(find.text(r'S$76,455.91'), findsNothing);
    expect(find.text('Since October'), findsOne);
    await tap(tester, 'Show all');
    expect(rows(tester), 9);
    expect(find.text(r'S$76,455.91'), findsOne);
  });

  testPhone('one that was opened from there leads back to those', (tester) async {
    await show(tester, demo);
    await tap(tester, 'Show them');
    await tap(tester, row('Citi card •••• 7731'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Showing 4 of 9 accounts'), findsOne);
  });

  for (final hasMany in [false, true]) {
    testPhone('of one person it is all about their part, ${hasMany ? 'several ledgers' : 'one'}', (
      tester,
    ) async {
      shareAccounts(demo);
      await show(
        tester,
        demo,
        whose: const OnePerson('Mei'),
        phones: hasMany ? PretendedLedgers() : null,
      );
      expect(find.text('Mei’s net worth on 30 November'), findsOne);
      expect(find.text(r'Since October, up S$1,979 in all'), findsOne);
      // Of everyone it is 4,500.00 and +685.00.
      expect(inRow('OCBC securities •••• 4567', '2,250.00'), findsOne);
      expect(inRow('OCBC securities •••• 4567', '+342.50'), findsOne);
      expect(inRow('OCBC securities •••• 4567', 'Half · as of 12 Nov'), findsOne);
      expect(find.textContaining('in these numbers'), findsNothing);
      await tap(tester, 'Show it');
      expect(find.text('Showing 1 of 3 accounts'), findsOne);
      expect(rows(tester), 1);
    });
  }

  testPhone('another person has their own that need a look, or else all of theirs', (tester) async {
    shareAccounts(demo);
    await show(tester, demo);
    await tap(tester, 'Show them');
    Future<void> choose(String name) async {
      await tap(tester, find.byType(PageButton).hitTestable());
      await tap(tester, name);
    }

    await choose('Mei');
    expect(find.text('Showing 1 of 3 accounts'), findsOne);
    expect(row('Wise'), findsOne);
    // All that is Theo's needs a look, so there is nothing to hide.
    await choose('Theo');
    expect(find.text('1 account needs a look'), findsOne);
    expect(find.textContaining('Show'), findsNothing);
    expect(rows(tester), 1);
    expect(find.textContaining('308.20'), findsWidgets);
    // It doesn't begin again by itself.
    await choose('Everyone');
    expect(find.text('4 accounts need a look'), findsOne);
    expect(rows(tester), 9);
  });

  testPhone('once the last one is put right, all accounts are there', (tester) async {
    final ledger = ledgerOf('''
option "operating_currency" "SGD"
2030-01-01 open Assets:Wallet SGD
2030-01-01 open Assets:Tin SGD
2030-01-01 open Income:Salary
2030-11-05 * "Pay"
  Assets:Tin  100 SGD
  Income:Salary  -100 SGD
2030-11-06 * "Lunch"
  Assets:Wallet  -10 SGD
  Income:Salary  10 SGD
''');
    final app = await show(tester, ledger);
    await tap(tester, 'Show it');
    expect(find.text('Showing 1 of 2 accounts'), findsOne);
    ledger.enter(
      'Added what was missing',
      Transaction(
        Head(Day(2030, 11, 7)),
        flag: '*',
        postings: [
          Posting('Assets:Wallet', number: Decimal.parse('50'), currency: 'SGD'),
          Posting('Assets:Tin', number: Decimal.parse('-50'), currency: 'SGD'),
        ],
      ),
    );
    // Any change makes the page ask again.
    await app.ledger.change(const FetchRates(isOn: false));
    await tester.pumpAndSettle();
    expect(rows(tester), 2);
    expect(find.textContaining('Showing'), findsNothing);
    expect(find.textContaining('a look'), findsNothing);
  });

  testPhone('what no account says in red is above the list', (tester) async {
    final ledger = ledgerOf('''
option "operating_currency" "SGD"
2030-01-01 open Assets:Broker
2030-01-01 open Equity:Start
2030-11-05 * "Start"
  Assets:Broker  1000 SGD
  Assets:Broker  3 FUND
  Equity:Start
''');
    final app = await show(tester, ledger);
    await tap(tester, find.bySemanticsLabel('1 thing isn’t in these numbers. See which'));
    // No account is hidden, because none needs a look.
    expect(rows(tester), 1);
    expect(find.text('Hide'), findsOne);
    await tap(tester, find.bySemanticsLabel(RegExp('^Not counted: 3\u00a0FUND, no price')));
    expect(app.places.current, isA<PricesPlace>());
  });

  testPhone('an older month leads back to the newest', (tester) async {
    final app = await show(tester, demo, month: Month(2030, 10));
    expect(find.text('Net worth on 31 October'), findsOne);
    expect(find.textContaining('Since September'), findsOne);
    await tap(tester, 'Back to November');
    expect((app.places.current as AccountsPlace).month, isNull);
  });

  testPhone('everything is high enough for a finger, and whole at any size of text', (
    tester,
  ) async {
    const people = ['Adrian Featherstonehaugh', 'Mei', 'Theo'];
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> check(String of) async {
      expect(tester.takeException(), isNull, reason: of);
      final all = find.descendant(of: find.byType(ListView), matching: find.byType(Pressable));
      for (var i = 0; i < all.evaluate().length; i++) {
        expect(tester.getSize(all.at(i)).height, greaterThanOrEqualTo(43.99), reason: of);
      }
      final texts = find.descendant(of: find.byType(ListRow), matching: find.byType(RichText));
      for (final element in texts.evaluate()) {
        final text = element.renderObject! as RenderParagraph;
        final says = '${text.text.toPlainText()} $of';
        expect(
          text.size.width,
          greaterThanOrEqualTo(text.getMinIntrinsicWidth(0) - 0.01),
          reason: says,
        );
      }
    }

    for (final isShared in [false, true]) {
      if (isShared) shareAccounts(demo, people: people);
      for (final width in [320.0, 390.0]) {
        for (final scale in [1.0, 1.2, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await show(tester, demo, size: Size(width, 4000));
          await check('$width at $scale, shared: $isShared');
        }
      }
    }
    // An amount isn't beside its name any more.
    final amount = tester.getTopLeft(inRow('UOB One', '30,915.32'));
    expect(amount.dy, greaterThan(tester.getTopLeft(find.text('UOB One')).dy + 20));
  });
}
