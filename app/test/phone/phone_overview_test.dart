import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart';
import 'package:pursefolk/src/phone/reports_page.dart' show PhoneChart;

import '../support.dart';
import 'phone_support.dart';

/// The first page of a phone.
void main() {
  late Ledger demo, shared;
  setUpAll(() {
    demo = demoLedger();
    shareAccounts(shared = demoLedger());
  });
  tearDownAll(() {
    demo.close();
    shared.close();
  });

  const long = Size(390, 2400);
  Finder said(Pattern label) => find.bySemanticsLabel(label);
  double top(WidgetTester tester, Object what) =>
      tester.getRect(what is Finder ? what : find.text(what as String)).top;
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testPhone('the month and all that needs the person are there without scrolling', (tester) async {
    await pumpPhone(tester, demo);
    final parts = [
      find.text('Net worth, 30 November'),
      said(RegExp('^Net worth: ')),
      said(RegExp('^Up .* since October')),
      find.text('November'),
      said(RegExp('^Kept: ')),
      find.text('Needs you'),
      said(RegExp('^18 questions')),
    ];
    for (final (i, part) in parts.indexed) {
      expect(part.hitTestable(), findsOne, reason: '$part');
      if (i > 0) expect(top(tester, part), greaterThan(top(tester, parts[i - 1])));
    }
    expect(top(tester, 'Net worth over time'), greaterThan(top(tester, parts.last)));
  });

  testPhone('the categories say what is usual, and the small ones are there on demand', (
    tester,
  ) async {
    final app = await pumpPhone(tester, demo, size: long);
    final rent = said(RegExp(r'^Rent: S\$2,400\.00, .*usually S\$2,400$'));
    final unsorted = said(RegExp('^Not sorted yet: .* Nobody has said what it was for'));
    final eating = said(RegExp('^Eating out: ')), fees = said(RegExp('^Fees: '));
    expect(top(tester, rent), lessThan(top(tester, unsorted)));
    expect(top(tester, unsorted), lessThan(top(tester, eating)));
    expect(find.text('Usually 131'), findsOne);
    // The row says it.
    expect(find.textContaining('above usual'), findsNothing);
    expect(top(tester, find.textContaining(' is only proposed')), lessThan(top(tester, rent)));

    expect(fees, findsNothing);
    await tap(tester, find.textContaining('5 more, S\$'));
    expect(fees, findsOne);
    await tap(tester, find.text('Show fewer'));
    expect(fees, findsNothing);
    await tap(tester, eating);
    expect((app.places.current as TransactionsPlace).filter.category, 'Expenses:Eating-Out');
  });

  testPhone('each person’s part is below the number, and leads to them', (tester) async {
    final app = await pumpPhone(tester, shared, size: long);
    final mei = said(RegExp(r'^Mei: S\$'));
    expect(top(tester, mei), greaterThan(top(tester, said(RegExp('^Net worth: ')))));
    expect(top(tester, mei), lessThan(top(tester, said(RegExp('^Up .* since October')))));
    // In two columns, so that the amounts are below each other.
    final adrian = said(RegExp(r'^Adrian: S\$')), theo = said(RegExp(r'^Theo: −S\$'));
    final nobodys = said(RegExp(r'^Nobody’s: .* in \d accounts?\. Say whose$'));
    expect(top(tester, mei), top(tester, adrian));
    expect(top(tester, nobodys), top(tester, theo));
    expect(tester.getTopLeft(nobodys).dx, tester.getTopLeft(mei).dx);
    expect(tester.getTopLeft(theo).dx, tester.getTopLeft(adrian).dx);
    for (final one in [adrian, mei, theo, nobodys]) {
      expect(tester.getSize(one).height, greaterThanOrEqualTo(44));
    }
    await tap(tester, nobodys);
    expect(app.places.current, isA<OwnersPlace>());
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, mei);
    expect((app.places.current as OverviewPlace).whose, const OnePerson('Mei'));
    // What is hers says so, and what is for everyone too.
    expect(find.text('November, Mei’s part'), findsOne);
    expect(find.text('For everyone’s money, not only Mei’s'), findsOne);
    expect(find.text('Mei’s net worth over time'), findsOne);
    expect(find.text('Where Mei’s part went in November'), findsOne);
    expect(find.textContaining('anybody’s yet, so not counted'), findsOne);
  });

  testPhone('names too long for two columns are where there is room', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    shareAccounts(ledger, people: ['Adrian Featherstonehaugh', 'Mei', 'Theo']);
    await pumpPhone(tester, ledger, size: long);
    final adrian = said(RegExp('^Adrian Featherstonehaugh: ')), mei = said(RegExp('^Mei: '));
    expect(top(tester, mei), greaterThan(top(tester, adrian)));
    expect(said(RegExp('is nobody’s yet. Say whose')), findsOne);
  });

  group('with four people and seven digits, on a small phone with larger text,', () {
    late Ledger large;
    setUpAll(() => large = largeLedger());
    tearDownAll(() => large.close());

    Future<App> pump(WidgetTester tester, Place place) {
      tester.platformDispatcher.textScaleFactorTestValue = 1.15;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      return pumpPhone(tester, large, place: place, size: const Size(360, 793));
    }

    testPhone('people are in two columns, with the amounts below the names', (tester) async {
      await pump(tester, const OverviewPlace());
      final [first, second, third, fourth] = [
        for (final name in ['Jiaxuan', 'Minghui', 'Weiming', 'Zhihao']) said(RegExp('^$name: ')),
      ];
      expect(top(tester, second), top(tester, first));
      expect(top(tester, third), greaterThan(top(tester, first)));
      expect(top(tester, fourth), top(tester, third));
      expect(tester.getTopLeft(third).dx, tester.getTopLeft(first).dx);
      expect(find.textContaining('Weiming\nS\$', findRichText: true), findsOne);
      for (final one in [first, second, third, fourth]) {
        expect(tester.getSize(one).height, greaterThanOrEqualTo(44));
      }
    });

    testPhone('what is owned and owed is in two columns', (tester) async {
      await pump(tester, const AccountsPlace());
      Finder below(String name) => find.textContaining('$name\nS\$', findRichText: true);
      expect(top(tester, below('Owed')), top(tester, below('Owned')));
    });

    testPhone('the sum of a report is on one line, and as high for a month', (tester) async {
      final app = await pump(tester, const ReportsPlace());
      final came = find.text('Came in').hitTestable(), kept = find.text('Kept').hitTestable();
      expect(top(tester, kept), top(tester, came));
      final chart = find.byType(PhoneChart), before = top(tester, chart);
      app.places.replace(ReportsPlace(month: Month(2030, 8)));
      await tester.pumpAndSettle();
      expect(top(tester, kept), top(tester, came));
      expect(top(tester, chart), before);
    });
  });

  testPhone('the months are at the end of the first line, whoever it is about', (tester) async {
    for (final phones in [null, PretendedLedgers()]) {
      for (final whose in [const Everyone(), const OnePerson('Mei')]) {
        final place = OverviewPlace(whose: whose);
        await pumpPhone(tester, shared, place: place, phones: phones);
        final title = tester.getRect(find.textContaining('et worth, 30 Nov').first);
        final later = tester.getRect(said('Later month'));
        expect(later.right, 370);
        expect(later.center.dy, moreOrLessEquals(title.center.dy, epsilon: 1));
      }
    }
  });

  testPhone('an older month leads back, and says when it was', (tester) async {
    final place = OverviewPlace(month: Month(2030, 5));
    await pumpPhone(tester, demo, place: place, size: long);
    expect(find.text('Net worth, 31 May'), findsOne);
    expect(find.text('Where it went in May'), findsOne);
    expect(find.textContaining('November is the last month'), findsOne);
    await tap(tester, find.text('Back to November'));
    expect(find.text('Net worth, 30 November'), findsOne);
    expect(find.text('Back to November'), findsNothing);
  });

  testPhone('it says that more went out and what has no rate', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    void enter(String day, String number, String currency, String category) => ledger.enter(
      'Added',
      Transaction(
        Head(Day.parse(day)),
        flag: '*',
        narration: 'Something',
        postings: [
          Posting('Assets:Cash', number: Decimal.parse('-$number'), currency: currency),
          Posting(category, number: Decimal.parse(number), currency: currency),
        ],
      ),
    );
    enter('2030-11-20', '20000', 'SGD', 'Expenses:Fees');
    enter('2030-11-21', '500', 'THB', 'Expenses:Fees');
    await pumpPhone(tester, ledger, size: long);
    expect(said(RegExp(r'^More out than in: S\$')), findsOne);
    expect(find.textContaining('which no rate is known for'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testPhone('somebody who spent nothing has no list of it', (tester) async {
    final place = OverviewPlace(whose: const OnePerson('Mei'), month: Month(2030, 6));
    await pumpPhone(tester, shared, place: place, size: long);
    expect(find.text('Nothing was spent.'), findsOne);
    expect(find.textContaining('Where Mei’s part went'), findsNothing);
  });

  testPhone('cuts nothing off for long names, in several ledgers and with the largest text', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    const people = ['Adrian Featherstonehaugh', 'Mei Lin-Hohenberg', 'Theo'];
    shareAccounts(ledger, people: people);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final text in [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      for (final whose in [const Everyone(), OnePerson(people.first)]) {
        final place = OverviewPlace(whose: whose);
        const size = Size(320, 5000);
        await pumpPhone(tester, ledger, place: place, phones: PretendedLedgers(), size: size);
        expect(tester.takeException(), isNull, reason: '$text $whose');
        expect(find.textContaining('et worth,'), findsWidgets);
      }
    }
  });
}
