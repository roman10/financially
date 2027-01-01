import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/phone/page_button.dart';

import 'phone/phone_support.dart';
import 'support.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = demoLedger());
  tearDown(() => ledger.close());

  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text(what as String).hitTestable().first);
    await tester.pumpAndSettle();
  }

  /// The name of a person beside an account.
  Finder beside(String account, String name) => find.descendant(
    of: find.byWidgetPredicate((it) => it is Semantics && it.properties.label == account),
    matching: find.widgetWithText(Choice, name),
  );
  final add = find.byWidgetPredicate((it) => it is Input && it.label == 'Add a person');
  Whose whoseOf(App app) => (app.places.current as OverviewPlace).whose;

  testApp('from nobody to a page for each person in a few taps', (tester) async {
    final app = await pumpApp(tester, ledger);
    expect(find.byType(Segmented<Whose>), findsNothing);
    await tap(tester, 'See it by person');

    // The keyboard is there already, and several can be added at once.
    tester.testTextInput.enterText('Adrian, Mei');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tap(tester, beside('DBS •••• 2225', 'Adrian'));
    await tap(tester, beside('DBS •••• 2225', 'Mei'));
    expect(find.text('DBS •••• 2225 belongs to Adrian and Mei'), findsOne);
    await tap(tester, beside('UOB One', 'Mei'));
    await tap(tester, 'Give to Adrian');
    expect(find.textContaining('nobody’s yet'), findsNothing);
    await tap(tester, 'Done');

    // Everyone has what each has, one tap away.
    expect(find.text('Net worth, 30 November'), findsOne);
    await tap(tester, find.bySemanticsLabel(RegExp(r'^Mei: S\$')));
    expect(whoseOf(app), const OnePerson('Mei'));
    expect(find.text('Mei’s net worth, 30 November'), findsOne);
    expect(find.text('November, Mei’s part'), findsOne);
    expect(find.text('For everyone’s money, not only Mei’s'), findsOne);
    expect(find.text('OCBC •••• 2333'), findsNothing);

    // The person stays for another month, and for what a number opens.
    await tap(tester, 'Table');
    await tap(tester, find.bySemanticsLabel(RegExp('^September 2030: ')));
    expect(find.text('Mei’s net worth, 30 September'), findsOne);
    await tap(tester, find.textContaining(' since August'));
    expect(find.text('September, Mei’s part'), findsOne);
    app.places.back();
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(Segmented<Whose>, 'Everyone'));
    await tap(
      tester,
      find.descendant(of: find.byType(Segmented<Whose>), matching: find.text('Everyone')),
    );
    expect(find.text('Net worth, 30 September'), findsOne);
  });

  testApp('two quick taps both count', (tester) async {
    shareAccounts(ledger);
    await pumpApp(tester, ledger, place: const OwnersPlace());
    await tester.tap(beside('Cash', 'Adrian'));
    await tester.tap(beside('Cash', 'Mei'));
    await tester.pumpAndSettle();
    expect(find.text('Cash belongs to Adrian and Mei'), findsOne);
    await tap(tester, 'Undo');
    expect(tester.widget<Choice>(beside('Cash', 'Adrian')).isSelected, isTrue);
    expect(tester.widget<Choice>(beside('Cash', 'Mei')).isSelected, isFalse);
  });

  Future<SlowLink> pumpSlow(WidgetTester tester, Place place) async {
    shareAccounts(ledger);
    final slow = SlowLink(LedgerDesk(ledger));
    await pumpApp(tester, ledger, link: slow, place: place);
    return slow;
  }

  bool isChosen(WidgetTester tester, String account, String name) =>
      tester.widget<Choice>(beside(account, name)).isSelected;

  testApp('a tap shows before it is saved, and never goes back in between', (tester) async {
    final slow = await pumpSlow(tester, const OwnersPlace());
    await tester.tap(beside('Cash', 'Adrian'));
    await tester.pump();
    await tester.tap(beside('Cash', 'Mei'));
    await tester.tap(beside('Cash', 'Theo'));
    await tester.pump();
    // The first is taken back again before it is saved.
    await tester.tap(beside('Cash', 'Adrian'));
    await tester.pump();
    void expectChosen() {
      expect(
        [
          for (final name in ['Adrian', 'Mei', 'Theo']) isChosen(tester, 'Cash', name),
        ],
        [false, true, true],
      );
    }

    expectChosen();
    for (var left = slow.sent.length; left > 0; left--) {
      slow.release();
      for (var i = 0; i < 6; i++) {
        await tester.pump();
        expectChosen();
      }
    }
    await tester.pumpAndSettle();
    expectChosen();
    expect(const OwnersQuery('Assets:Cash').answer(LedgerNow(ledger))!.owners, ['Mei', 'Theo']);
  });

  testApp('a tap that can’t be saved goes back, and a later one stays', (tester) async {
    final slow = await pumpSlow(tester, const OwnersPlace());
    await tester.tap(beside('Cash', 'Adrian'));
    await tester.tap(beside('Cash', 'Mei'));
    await tester.pump();
    slow.refuse();
    await tester.pumpAndSettle();
    expect(find.text('Nothing was saved.'), findsOne);
    expect(isChosen(tester, 'Cash', 'Adrian'), isFalse);
    expect(isChosen(tester, 'Cash', 'Mei'), isTrue);
    slow.release();
    await tester.pumpAndSettle();
    expect(isChosen(tester, 'Cash', 'Mei'), isTrue);
    expect(find.text('Cash belongs to Mei'), findsOne);
  });

  testApp('after a change, whose something is doesn’t wait for the longer questions', (
    tester,
  ) async {
    final slow = await pumpSlow(tester, const OwnersPlace());
    await tester.tap(beside('Cash', 'Mei'));
    slow.asked.clear();
    slow.release();
    await tester.pumpAndSettle();
    final quick = [for (final query in slow.asked) query.isQuick];
    expect(quick, containsAll([true, false]));
    expect(slow.asked.whereType<ToReviewQuery>(), hasLength(1));
    expect(quick.lastIndexOf(true), lessThan(quick.indexOf(false)));
  });

  testApp('the person is gone with their last account, and everyone is shown', (tester) async {
    const SetOwners('Assets:DBS:2225', ['Mei']).make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger, place: const OverviewPlace(whose: OnePerson('Mei')));
    expect(find.text('Mei’s net worth, 30 November'), findsOne);
    await tester.runAsync(() => app.ledger.change(const SetOwners('Assets:DBS:2225', [])));
    await tester.pumpAndSettle();
    expect(find.text('Net worth, 30 November'), findsOne);
    expect(find.text('See it by person'), findsOne);
  });

  testApp('long names and many people fit the smallest window', (tester) async {
    const long = ['Maximiliana-Alexandrina von Hohenberg', 'Bartholomew Featherstonehaugh', 'Theo'];
    shareAccounts(ledger, people: long);
    for (final place in [
      const OverviewPlace(),
      OverviewPlace(whose: OnePerson(long.first)),
      const OwnersPlace(),
      TransactionsPlace(filter: TransactionFilter(whose: OnePerson(long.first))),
    ]) {
      await pumpApp(
        tester,
        ledger,
        place: place,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      );
      expect(tester.takeException(), isNull, reason: '$place');
      expect(find.byType(Segmented<Whose>), findsNothing);
    }
    await pumpApp(tester, ledger, size: const Size(Sizes.leastWidth, Sizes.leastHeight));
    await tap(tester, find.bySemanticsLabel('Whose money: Everyone'));
    await tap(tester, find.text('Theo').last);
    expect(find.text('Theo’s net worth, 30 November'), findsOne);
  });

  testPhone('the person stays from tab to tab', (tester) async {
    shareAccounts(ledger);
    await pumpPhone(tester, ledger);
    await tap(tester, find.byType(PageButton).hitTestable());
    await tap(tester, find.text('Mei').hitTestable().last);
    expect(find.text('Mei’s net worth, 30 Nov'), findsOne);
    await tap(tester, 'Accounts');
    expect(find.text('OCBC •••• 2333'), findsOne);
    expect(find.text('UOB One'), findsNothing);
    await tap(tester, 'Transactions');
    expect(find.textContaining('Mei’s part of everything, '), findsOne);
  });

  testPhone('whose each account is can be said, on the smallest phone with large text', (
    tester,
  ) async {
    shareAccounts(ledger);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await pumpPhone(tester, ledger, size: smallPhone);
    for (final place in [
      const OverviewPlace(whose: OnePerson('Adrian')),
      const AccountsPlace(whose: OnePerson('Adrian')),
      const TransactionsPlace(filter: TransactionFilter(whose: OnePerson('Adrian'))),
      const OwnersPlace(),
    ]) {
      app.places.reset(place);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$place');
    }
    await tester.enterText(add, 'Grandma');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final list = find.byKey(const PageStorageKey('owners'));
    await tester.dragUntilVisible(beside('Cash', 'Grandma'), list, const Offset(0, -80));
    await tester.pumpAndSettle();
    await tap(tester, beside('Cash', 'Grandma'));
    expect(find.text('Cash belongs to Grandma'), findsOne);
  });
}
