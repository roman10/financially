import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/phone/page_button.dart';
import 'package:pursefolk/src/transactions/suggested.dart';

import 'phone/phone_support.dart';
import 'support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  const card = 'Liabilities:UOB:Card:4417', shared = 'Assets:OCBC:2333', mei = OnePerson('Mei');

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Object what) async {
    final found = what is Finder ? what : find.text(what as String);
    await tester.ensureVisible(found.first);
    await tester.pumpAndSettle();
    await tester.tap(found.hitTestable().first);
    await tester.pumpAndSettle();
  }

  Finder said(Pattern label) => find.bySemanticsLabel(label);

  /// Whether one of them is: the months are in the list and beside it.
  bool isFocused(WidgetTester tester, Pattern label) => [
    for (var i = 0; i < said(label).evaluate().length; i++)
      tester.getSemantics(said(label).at(i)).flagsCollection.isFocused,
  ].contains(Tristate.isTrue);
  AccountsPlace shown(App app) => app.places.current as AccountsPlace;

  /// One of its own, with three people.
  Ledger sharedLedger() {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    shareAccounts(ledger);
    const SetOwners(shared, ['Adrian', 'Mei']).make(LedgerNow(ledger), (_) {});
    return ledger;
  }

  testApp('the arrow keys go through the accounts, and all about each is beside them', (
    tester,
  ) async {
    final app = await pumpApp(tester, demo, place: const AccountsPlace());
    expect(isFocused(tester, RegExp('^Cash, −S')), isTrue);
    expect(find.text('Below zero, so something is missing.'), findsOne);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isFocused(tester, RegExp(r'^DBS •••• 2225, S\$')), isTrue);
    expect(shown(app).account, 'Assets:DBS:2225');
    expect(find.text('What is in it'), findsOne);
    expect(app.places.canGoBack, isFalse, reason: 'It is the same screen.');

    // Into its months, and to the nearest one of another account.
    await press(tester, LogicalKeyboardKey.arrowRight, 12);
    await press(tester, LogicalKeyboardKey.arrowDown, 7);
    expect(isFocused(tester, 'UOB card •••• 4417, November 2030: Has a gap'), isTrue);
    expect(shown(app).account, card);

    // Out of it with one Tab, and back to where it was.
    await press(tester, LogicalKeyboardKey.tab);
    expect(isFocused(tester, RegExp(r'^Rate: ¥100 = ')), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await press(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(isFocused(tester, 'UOB card •••• 4417, November 2030: Has a gap'), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(app.places.current, isA<FilesPlace>().having((p) => p.fileId, 'file', isNotNull));
  });

  testApp('what is walked to with the keyboard comes into view', (tester) async {
    const least = Size(Sizes.leastWidth, Sizes.leastHeight);
    void expectInView() {
      final row = tester.getRect(said(RegExp('^UOB card •••• 4417, .*missing')));
      expect(row.bottom, lessThanOrEqualTo(Sizes.leastHeight));
      expect(row.top, greaterThan(Sizes.topBar));
    }

    final app = await pumpApp(tester, demo, place: const AccountsPlace(), size: least);
    for (var i = 0; i < 20 && shown(app).account != card; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(isFocused(tester, RegExp('^UOB card •••• 4417, .*missing')), isTrue);
    expectInView();
    // Also if another screen opens it.
    await pumpApp(
      tester,
      demo,
      place: const AccountsPlace(account: card),
      size: least,
    );
    expectInView();
  });

  testApp('all of a row can be pressed, and the arrow keys go on from there', (tester) async {
    final app = await pumpApp(tester, demo, place: const AccountsPlace());
    final name = tester.getRect(find.text('OCBC •••• 2333').first);
    final change = tester.getRect(find.text('Since Oct').first);
    await tester.tapAt(Offset(change.center.dx, name.center.dy));
    await tester.pumpAndSettle();
    expect(shown(app).account, shared);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(shown(app).account, 'Assets:UOB:3334');

    // Also while the keyboard is somewhere else.
    await tap(tester, find.widgetWithText(Button, 'Edit'));
    await tap(tester, 'DBS •••• 2225');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(shown(app).account, shared);
  });

  testApp('what is missing leads to the file, and the last one to all transactions', (
    tester,
  ) async {
    final app = await pumpApp(tester, demo, place: const AccountsPlace(account: card));
    expect(find.textContaining(r'S$1,173.00 that went out is missing between '), findsOne);
    await tap(tester, 'Open the file');
    expect((app.places.current as FilesPlace).fileId, isNotNull);
    app.places.back();
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining(RegExp(r'^All [\d,]+ transactions$')));
    expect((app.places.current as TransactionsPlace).filter.account, card);
  });

  testApp('a suggested category is taken there, with a click or ⌘ Return', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const AccountsPlace(account: card));
    final suggested = find.byType(Suggested), before = suggested.evaluate().length;
    final kite = said(
      RegExp(r'^Kite Cafe Singapore, 29 Nov, Not sorted yet, suggested Eating out, '),
    );
    final filed = said(RegExp(r'^Kite Cafe Singapore, 29 Nov, Eating out, '));
    await tap(tester, suggested.first);
    expect(find.text('Filed under Eating out'), findsOne);
    expect((kite.evaluate().length, filed.evaluate().length), (0, 1));
    expect(suggested, findsNWidgets(before - 1));
    expect((app.places.current as AccountsPlace).account, card, reason: 'It opens nothing.');
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(suggested, findsNWidgets(before));

    // The keyboard stays on the row.
    for (var i = 0; i < 60 && !isFocused(tester, RegExp('^Kite Cafe Singapore, ')); i++) {
      await press(tester, LogicalKeyboardKey.tab);
    }
    expect(isFocused(tester, RegExp('^Kite Cafe Singapore, ')), isTrue);
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(isFocused(tester, RegExp(r'^Kite Cafe Singapore, 29 Nov, Eating out, ')), isTrue);
    final changes = revisionOf(ledger);
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(revisionOf(ledger), changes, reason: 'There is nothing left to take.');
    await press(tester, LogicalKeyboardKey.enter);
    expect((app.places.current as TransactionsPlace).entryId, isNotNull);
  });

  testApp('a double click on a suggestion files only that, and opens nothing', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const AccountsPlace(account: card));
    final suggested = find.byType(Suggested), at = tester.getCenter(suggested.first);
    final before = revisionOf(ledger);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 120));
    final after = revisionOf(ledger);
    expect(after, isNot(before));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect((revisionOf(ledger), shown(app).account), (after, card));
    // A click after that means the row.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect((app.places.current as TransactionsPlace).entryId, isNotNull);
  });

  testApp('VoiceOver finds what is suggested among the actions', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    await pumpApp(tester, ledger, place: const AccountsPlace(account: card));
    final row = said(RegExp('^Kite Cafe Singapore, 29 Nov, .*suggested Eating out'));
    tester.semantics.customAction(
      find.semantics.byLabel(RegExp('^Kite Cafe Singapore, 29 Nov, .*suggested Eating out')),
      const CustomSemanticsAction(label: 'File under Eating out'),
    );
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('Filed under Eating out'), findsOne);
  });

  testApp('a suggestion that can’t be saved comes back', (tester) async {
    final slow = SlowLink(LedgerDesk(demo));
    await pumpApp(
      tester,
      demo,
      link: slow,
      place: const AccountsPlace(account: card),
    );
    final suggested = find.byType(Suggested), before = suggested.evaluate().length;
    await tap(tester, suggested.first);
    expect(suggested, findsNWidgets(before - 1));
    slow.refuse();
    await tester.pumpAndSettle();
    expect(suggested, findsNWidgets(before));
  });

  testApp('a rate leads to where it is from', (tester) async {
    final app = await pumpApp(tester, demo, place: const AccountsPlace());
    await tap(tester, said(RegExp(r'^Rate: US\$1 = ')));
    expect((app.places.current as TransactionsPlace).entryId, isNotNull);
  });

  testApp('the person stays, and so does the month', (tester) async {
    final app = await pumpApp(
      tester,
      sharedLedger(),
      place: AccountsPlace(account: shared, whose: mei, month: Month(2030, 8)),
    );
    expect(find.textContaining(RegExp(r'^Mei’s net worth on 31 August')), findsOne);
    expect(find.textContaining(RegExp(r'^Mei’s part, half of S\$[\d,.]+$')), findsOne);
    expect(find.textContaining('On 31 August'), findsOne);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect((shown(app).whose, shown(app).month), (mei, Month(2030, 8)));
    app.places.replace(AccountsPlace(account: shared, whose: mei, month: Month(2030, 8)));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Back to November').last);
    expect((shown(app).account, shown(app).whose, shown(app).month), (shared, mei, null));
    await tap(tester, 'Show all of it');
    expect((shown(app).account, shown(app).whose), (shared, const Everyone()));
    expect(find.text('Belongs in equal parts to Adrian and Mei'), findsOne);

    // One that the person has no part of is still the one that was asked for.
    app.places.replace(const AccountsPlace(account: shared, whose: OnePerson('Theo')));
    await tester.pumpAndSettle();
    expect(find.text('Belongs in equal parts to Adrian and Mei'), findsOne);

    // The way back above the list stays with the account too.
    app.places.replace(AccountsPlace(account: card, month: Month(2030, 8)));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Back to November').first);
    expect((shown(app).account, shown(app).month), (card, null));
  });

  testApp('it can be called something else', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    await pumpApp(tester, ledger, place: const AccountsPlace(account: shared));
    final field = find.byWidgetPredicate((it) => it is Input && it.label == 'Name');
    await tap(tester, find.widgetWithText(Button, 'Edit'));
    // The keyboard is there already.
    tester.testTextInput.enterText('UOB One');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field, findsOne, reason: 'Another account is called that.');
    await press(tester, LogicalKeyboardKey.escape);
    expect(field, findsNothing);
    expect(find.text('OCBC •••• 2333'), findsNWidgets(2));

    // Back on what opened it.
    await press(tester, LogicalKeyboardKey.enter);
    tester.testTextInput.enterText('Rent and food');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(find.text('Rent and food'), findsNWidgets(2));
    await tap(tester, 'Undo');
    expect(find.text('OCBC •••• 2333'), findsNWidgets(2));
  });

  testApp('an account is said to be somebody’s, and then of two people', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    AccountsPlace of(String account) => AccountsPlace(account: account);
    Future<void> edit() async {
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    final app = await pumpApp(tester, ledger, place: of('Assets:UOB:3334'));
    // That is only asked where it can be changed.
    expect(find.text('Say whose account this is'), findsNothing);
    await edit();
    final name = find.byWidgetPredicate(
      (it) => it is Input && {'Names', 'Somebody else'}.contains(it.label),
    );
    final mei = find.widgetWithText(Choice, 'Mei');
    await tester.tap(find.text('Say whose account this is'));
    await tester.pumpAndSettle();
    await tester.enterText(name, 'Mei');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Belongs to'), findsOne);
    expect(tester.widget<Choice>(mei).isSelected, isTrue);
    expect(name, findsNothing);

    // What is open for one account isn't about the next.
    await tester.tap(find.text('Somebody else'));
    await tester.pumpAndSettle();
    app.places.replace(of('Assets:DBS:2225'));
    await tester.pumpAndSettle();
    expect(find.text('What do you call it?'), findsNothing);
    await edit();
    expect(name, findsNothing);

    // Somebody known is only chosen, however their name is written. Escape leaves things as they are.
    expect(find.text('Whose is it?'), findsOne);
    await tester.tap(find.text('Somebody else'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(name, findsNothing);
    await tester.tap(find.text('Somebody else'));
    await tester.pumpAndSettle();
    await tester.enterText(name, 'Adrian, MEI');
    await tester.tap(find.widgetWithText(Button, 'Add').last);
    await tester.pumpAndSettle();
    expect(find.text('Belongs in equal parts to'), findsOne);
    expect(find.text('DBS •••• 2225 belongs to Adrian and Mei'), findsOne);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(mei, findsNothing);
    expect(find.text('Belongs in equal parts to Adrian and Mei'), findsOne);
  });

  testApp('what is newer than the balances is said, and opens', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    ledger.enter('Added', lunch);
    final app = await pumpApp(tester, ledger, place: const AccountsPlace());
    expect(find.textContaining('1 later entry isn’t counted'), findsNWidgets(2));
    await tap(tester, find.textContaining('1 later entry isn’t counted').last);
    final TransactionFilter(:account, :period) = (app.places.current as TransactionsPlace).filter;
    expect((account, period), ('Assets:Cash', Month(2030, 12).only));
    expect(find.text('Lunch'), findsWidgets);
  });

  testApp('it fits every window, with very long names too', (tester) async {
    final ledger = sharedLedger(), now = LedgerNow(ledger);
    const RenameAccount(
      'Expenses:Eating-Out',
      'Eating out with all of the family and their friends',
    ).make(now, (_) {});
    for (final (i, state) in ledger.bankAccounts.indexed) {
      RenameAccount(state.name, 'Number ${i + 1} ${'of all the accounts ' * 6}').make(now, (_) {});
    }
    for (final width in [Sizes.leastWidth, 1200.0, 1280.0, Sizes.windowWidth, 2200.0]) {
      for (final whose in [const Everyone(), mei]) {
        await pumpApp(
          tester,
          ledger,
          place: AccountsPlace(account: shared, whose: whose),
          size: Size(width, Sizes.leastHeight),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testPhone('it opens an account for the person who was chosen, and the list stays', (
    tester,
  ) async {
    final app = await pumpPhone(tester, sharedLedger(), place: const AccountsPlace());
    expect(find.text('Net worth on 30 November'), findsOne);
    expect(find.text('4 accounts need a look'), findsOne);
    await tap(tester, find.byType(PageButton).hitTestable());
    await tap(tester, 'Mei');
    await tap(tester, 'OCBC •••• 2333');
    expect((shown(app).account, shown(app).whose), (shared, mei));
    expect(find.textContaining(RegExp(r'^Mei’s part, half of S\$[\d,.]+$')), findsOne);
    // Only those that it belongs to can be chosen.
    expect(find.text('Theo'), findsNothing);
    await tap(tester, 'Everyone');
    expect(find.text('Belongs in equal parts to Adrian and Mei'), findsOne);
    await tap(tester, 'Search');
    expect((app.places.current as TransactionsPlace).filter.account, shared);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((shown(app).account, shown(app).whose), (null, mei));
  });

  testPhone('all of it fits the smallest phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await pumpPhone(
      tester,
      sharedLedger(),
      size: smallPhone,
      place: const AccountsPlace(),
    );
    Future<void> scroll() async {
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView).hitTestable().first, const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }

    await scroll();
    for (final account in [shared, card, 'Assets:Wise']) {
      app.places.open(AccountsPlace(account: account));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: account);
      await scroll();
    }
  });
}
