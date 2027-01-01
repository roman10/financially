import 'package:flutter/services.dart';

import 'debts_support.dart';
import 'phone/phone_support.dart';
import 'support.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = ledgerWithHome());
  tearDown(() => ledger.close());

  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text(what as String).hitTestable().first);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate((it) => it is Input && it.label == label);
  Button button(WidgetTester tester, String label) =>
      tester.widget(find.widgetWithText(Button, label).hitTestable());
  Place of(String account) => AccountsPlace(account: account);

  Future<void> edit(WidgetTester tester) => tap(tester, find.widgetWithText(Button, 'Edit'));

  testApp('a loan that rose takes one press, and the home has it all', (tester) async {
    const SetDebt(loan, thing: home).make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger);
    expect(find.text('More is owed on Kite Lodge loan'), findsOne);
    await tap(tester, 'More is owed on Kite Lodge loan');
    // What it most likely paid is chosen, and what is most likely is written.
    expect(find.text('Kite Lodge, not due yet'), findsOne);
    expect(tester.widget<Input>(field('Amount in SGD')).controller!.text, '40,000.00');
    expect(tester.widget<Input>(field('Day')).controller!.text, '15 Nov 2030');
    await tap(tester, 'Save');
    expect(find.text('S\$40,000.00 lent for Kite Lodge, S\$360,000.00 not due yet'), findsOne);
    expect(find.textContaining('More is owed'), findsNothing);

    app.places.open(of(home));
    await tester.pumpAndSettle();
    expect(find.text('Kite Lodge loan'), findsWidgets);
    for (final text in ['−S\$360,000.00', '−S\$45,051.25', 'S\$414,948.75']) {
      expect(find.text(text), findsOne, reason: text);
    }
    // The loan is a press away, and says what it is for.
    await tap(tester, find.widgetWithText(TextLink, 'Kite Lodge loan'));
    expect((app.places.current as AccountsPlace).account, loan);
    expect(find.text('Pays for Kite Lodge.'), findsOne);

    app.places.open(const OverviewPlace());
    await tester.pumpAndSettle();
    await tap(tester, 'Undo');
    expect(find.text('More is owed on Kite Lodge loan'), findsOne);
  });

  testApp('what a home comes to is only there where the figure is about the same', (tester) async {
    const SetOwners(home, ['Adrian', 'Mei']).make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger, place: of(home));
    expect(find.text('Yours'), findsOne);
    for (final place in [
      const AccountsPlace(account: home, whose: OnePerson('Mei')),
      AccountsPlace(account: home, month: Month(2030, 10)),
    ]) {
      app.places.replace(place);
      await tester.pumpAndSettle();
      expect(find.text('Yours'), findsNothing);
    }
  });

  testApp('what a home cost is compared with what it is worth', (tester) async {
    const SetOwners(home, ['Adrian', 'Mei']).make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger, place: of(home));
    expect(find.text('What it cost'), findsOne);
    expect(find.text('Total cost'), findsOne);
    expect(find.text('S\$800,000.00'), findsOne);
    expect(find.text('S\$20,000.00'), findsOne);
    app.places.replace(const AccountsPlace(account: home, whose: OnePerson('Mei')));
    await tester.pumpAndSettle();
    expect(find.text('What it cost'), findsNothing);
  });

  testApp('something else can be chosen, and a wrong amount stays to be put right', (tester) async {
    await pumpApp(tester, ledger);
    await tap(tester, 'More is owed on Wren loan •••• 0000');
    // Nobody has said what the loan is for.
    expect(button(tester, 'Save').onPressed, isNull);
    await tap(tester, find.byType(ChoiceMenu<String>));
    await tap(tester, 'Kite Lodge, not due yet');
    await tester.enterText(field('Amount in SGD'), '50,000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('more is owed, so it can’t be S\$50,000.00.'), findsOne);
    expect(field('Amount in SGD'), findsOne);
    await tester.enterText(field('Amount in SGD'), '40,000');
    await tap(tester, find.byType(ChoiceMenu<String>));
    await tester.ensureVisible(find.text('Household'));
    await tap(tester, 'Household');
    await tap(tester, 'Save');
    expect(find.text('S\$40,000.00 of Wren loan •••• 0000 went to Household'), findsOne);
  });

  testApp('nothing is chosen if nothing says what it was', (tester) async {
    const SetDebt(later, thing: home).make(LedgerNow(ledger), (_) {});
    await pumpApp(tester, ledger);
    await tap(tester, 'More is owed on Wren loan •••• 0000');
    expect(find.text('Choose what it paid'), findsOne);
    expect(button(tester, 'Save').onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field('Day'), findsNothing);
  });

  testApp('what isn’t due yet can be said and changed', (tester) async {
    await pumpApp(tester, ledger, place: of(home));
    expect(find.text('−S\$400,000.00'), findsOne);
    expect(find.text('Change what isn’t due yet'), findsNothing);
    await edit(tester);
    await tap(tester, 'Change what isn’t due yet');
    expect(tester.widget<Input>(field('Amount in SGD')).controller!.text, '400,000.00');
    await tester.enterText(field('Amount in SGD'), '0');
    await tap(tester, 'Save');
    expect(find.text('S\$0.00 for Kite Lodge isn’t due yet'), findsOne);
    expect(find.text('Yours'), findsNothing);
    await tap(tester, 'Say what isn’t due yet');
    await tester.enterText(field('Amount in SGD'), '300000');
    await tester.enterText(field('Since'), '1 Dec 2030');
    await tap(tester, 'Save');
    expect(find.text('−S\$300,000.00'), findsWidgets);
    expect(find.text('Not due yet'), findsWidgets);
  });

  testApp('what a loan pays for can be said, and only of what is owed', (tester) async {
    final app = await pumpApp(tester, ledger, place: of(loan));
    await edit(tester);
    await tap(tester, 'Say what this pays for');
    // The bank has lent it, so it is owed now.
    expect(find.text('Not due yet'), findsNothing);
    await tap(tester, find.widgetWithText(Choice, 'Kite Lodge'));
    await tap(tester, 'Save');
    expect(find.text('Pays for Kite Lodge'), findsWidgets);

    app.places.open(of(later));
    await tester.pumpAndSettle();
    expect(find.text('Pays for Kite Lodge, not due yet.'), findsOne);
    await edit(tester);
    await tap(tester, find.bySemanticsLabel('Change what this pays for'));
    await tap(tester, 'Owed now');
    await tap(tester, 'Save');
    expect(find.textContaining('Pays for Kite Lodge, not due yet'), findsNothing);

    app.places.open(of('Assets:Cash'));
    await tester.pumpAndSettle();
    await edit(tester);
    expect(find.textContaining('due yet'), findsNothing);
    expect(find.textContaining('what this pays for'), findsNothing);
  });

  testPhone('all of it fits the smallest phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await pumpPhone(tester, ledger, size: smallPhone);
    for (final (account, link, asks) in [
      (home, find.text('Change what isn’t due yet'), 'since when is that so?'),
      (loan, find.text('Say what this pays for'), 'What does this pay for?'),
    ]) {
      app.places.open(of(account));
      await tester.pumpAndSettle();
      await tap(tester, 'Edit');
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tap(tester, link);
      expect(tester.takeException(), isNull, reason: account);
      expect(find.textContaining(asks, skipOffstage: false), findsOne);
    }
  });
}
