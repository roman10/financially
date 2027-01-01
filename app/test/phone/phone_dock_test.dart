import 'package:material_ui/material_ui.dart';
import 'package:pursefolk/src/phone/phone_dock.dart';

import '../support.dart';
import 'phone_support.dart';

/// The dock at the bottom of the phone, and what each of its tabs remembers.
void main() {
  late Ledger demo;
  setUpAll(() {
    demo = demoLedger();
    shareAccounts(demo);
  });
  tearDownAll(() => demo.close());

  Finder tab(String title) =>
      find.descendant(of: find.byType(PhoneDock), matching: find.text(title));
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> scroll(WidgetTester tester, double by) async {
    // An iPhone hardly follows a finger that is there all at once.
    const time = Duration(milliseconds: 300);
    await tester.timedDragFrom(const Offset(195, 400), Offset(0, by), time);
    await tester.pumpAndSettle();
  }

  double scrolled(WidgetTester tester, String key) => tester
      .state<ScrollableState>(
        find.descendant(of: find.byKey(PageStorageKey(key)), matching: find.byType(Scrollable)),
      )
      .position
      .pixels;

  Finder folded() => find.bySemanticsLabel(RegExp('Show the other pages'));

  testPhone('a tab is as it was left: its page, its search and how far down', (tester) async {
    final app = await pumpPhone(tester, demo, place: const TransactionsPlace());
    await tester.enterText(find.byType(EditableText), 'sing');
    await tester.pumpAndSettle();
    await scroll(tester, -300);
    final far = scrolled(tester, 'transactions');
    expect(far, greaterThan(100));

    await scroll(tester, 40);
    final back = scrolled(tester, 'transactions');
    await tap(tester, tab('Accounts'));
    await tap(tester, find.text('OCBC •••• 2333'));
    final account = app.places.current;
    await tap(tester, tab('Transactions'));
    expect((app.places.current as TransactionsPlace).filter.search, 'sing');
    expect(app.places.canGoBack, isFalse);
    expect(scrolled(tester, 'transactions'), back);

    await tap(tester, tab('Accounts'));
    expect(app.places.current, account);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.places.current, isA<AccountsPlace>());
  });

  testPhone('a tab begins again if it was about somebody else', (tester) async {
    final app = await pumpPhone(tester, demo, place: const AccountsPlace());
    app.places.open(const OwnersPlace());
    await tester.pumpAndSettle();
    await tap(tester, tab('Reports'));
    app.places.replace(const ReportsPlace(whose: OnePerson('Mei')));
    await tester.pumpAndSettle();
    await tap(tester, tab('Accounts'));
    expect((app.places.current as AccountsPlace).whose, const OnePerson('Mei'));
    expect(app.places.canGoBack, isFalse);
  });

  testPhone('the same tab again goes back, then up, and then clears', (tester) async {
    final app = await pumpPhone(tester, demo, place: const TransactionsPlace());
    await tap(tester, find.text('Filter'));
    await tap(tester, find.text('Only what isn’t sorted'));
    await tap(tester, find.text('Done'));
    await scroll(tester, -300);
    await scroll(tester, 40);
    final row = find.byType(ListRow).hitTestable().at(2);
    await tap(tester, row);
    expect(app.places.canGoBack, isTrue);

    await tap(tester, tab('Transactions'));
    expect(app.places.canGoBack, isFalse);
    expect(scrolled(tester, 'transactions'), greaterThan(0));
    await tap(tester, tab('Transactions'));
    expect(scrolled(tester, 'transactions'), 0);
    expect((app.places.current as TransactionsPlace).filter.isUnsorted, isTrue);
    await tap(tester, tab('Transactions'));
    expect((app.places.current as TransactionsPlace).filter.isUnsorted, isFalse);
  });

  testPhone('it folds on the way down, and opens on the way up or by a tap', (tester) async {
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    expect(folded(), findsNothing);
    await scroll(tester, -200);
    expect(folded(), findsOne);
    expect(tab('Accounts'), findsNothing);
    expect(find.bySemanticsLabel('Add an entry').hitTestable(), findsOne);
    await scroll(tester, 60);
    expect(tab('Accounts').hitTestable(), findsOne);
    await scroll(tester, -200);
    await tap(tester, folded());
    expect(tab('Accounts').hitTestable(), findsOne);
  });

  testPhone('it stays open for those who use a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    await scroll(tester, -200);
    expect(folded(), findsNothing);
  });

  testPhone('nothing moves for those who want less motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPhone(tester, demo);
    final before = tester.getTopLeft(find.byType(PhoneDock));
    await tester.tap(tab('Accounts'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Net worth, 30 November'), findsNothing);
    expect(find.text('Say whose each account is', skipOffstage: false), findsWidgets);
    expect(tester.getTopLeft(find.byType(PhoneDock)), before);
  });

  testPhone('tabs pressed one after another end on the last one', (tester) async {
    final app = await pumpPhone(tester, demo);
    for (final title in ['Transactions', 'Accounts', 'Reports', 'Overview', 'Accounts']) {
      await tester.tap(tab(title));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(app.places.current, isA<AccountsPlace>());
    expect(find.text('Net worth, 30 November'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testPhone('the end of each page can be scrolled above it', (tester) async {
    final app = await pumpPhone(tester, demo);
    for (final (place, key) in [
      (const OverviewPlace(), 'overview'),
      (const AccountsPlace(), 'accounts'),
      (const ReportsPlace(), 'reports'),
      (const TransactionsPlace(filter: TransactionFilter(search: 'kite')), 'transactions'),
    ]) {
      app.places.reset(place);
      await tester.pumpAndSettle();
      final list = find.byKey(PageStorageKey(key));
      for (var i = 0; i < 2; i++) {
        await tester.fling(list, const Offset(0, -3000), 8000);
        await tester.pumpAndSettle();
      }
      final texts = find.descendant(of: list, matching: find.byType(Text)).evaluate();
      final end = texts
          .map((it) => tester.getRect(find.byElementPredicate((e) => e == it)).bottom)
          .reduce((a, b) => a > b ? a : b);
      expect(end, lessThan(844 - 12 - 62), reason: key);
    }
  });

  testPhone('every tab is large enough for a finger, on the smallest phone too', (tester) async {
    final handle = tester.ensureSemantics();
    for (final size in [phoneSize, const Size(360, 780), smallPhone]) {
      await pumpPhone(tester, demo, size: size);
      for (final title in ['Overview', 'Accounts', 'Reports', 'Transactions', 'Add an entry']) {
        final box = tester.getSize(find.bySemanticsLabel(title).last);
        expect(box.width, greaterThanOrEqualTo(40), reason: '$title, $size');
        expect(box.height, greaterThanOrEqualTo(48), reason: '$title, $size');
      }
    }
    handle.dispose();
  });
}
