import 'package:pursefolk/src/entry/entry_line.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ledger/ledger.dart' show Head, Posting, Transaction;
import 'package:pursefolk/src/transactions/suggested.dart';
import 'package:pursefolk/src/transactions/transaction_list.dart';

import 'phone/phone_support.dart';
import 'support.dart';

void main() {
  /// For tests that change nothing.
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  TransactionsPlace placeOf(App app) => app.places.current as TransactionsPlace;

  /// What VoiceOver says of the chosen row.
  String chosenRow(WidgetTester tester) => tester
      .widgetList<Semantics>(find.byType(Semantics))
      .map((semantics) => semantics.properties)
      .where((it) => it.selected == true && RegExp(r'^\d+ \w{3}\b.*, ').hasMatch(it.label ?? ''))
      .map((it) => it.label!)
      .single;

  testApp('the account that is shown is a press away, for the same person', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    const shared = 'Assets:OCBC:2333', mei = OnePerson('Mei');
    const SetOwners(shared, ['Adrian', 'Mei']).make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(
        filter: TransactionFilter(account: shared, whose: mei),
      ),
    );
    expect(find.textContaining(RegExp(r', half of S\$[\d,.]+\.')), findsOne);
    await tester.tap(find.text('See the account'));
    await tester.pumpAndSettle();
    final AccountsPlace(:account, :whose) = app.places.current as AccountsPlace;
    expect((account, whose), (shared, mei));

    app.places.open(const TransactionsPlace(filter: TransactionFilter(category: 'Expenses')));
    await tester.pumpAndSettle();
    expect(find.text('See the account'), findsNothing);
  });

  testApp('the keyboard goes through the list and files one under a category', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(filter: TransactionFilter(isUnsorted: true)),
    );
    final first = chosenRow(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    final second = chosenRow(tester), id = placeOf(app).entryId;
    expect(second, isNot(first));
    await press(tester, LogicalKeyboardKey.arrowDown);
    final third = chosenRow(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(chosenRow(tester), second);

    // Return, a few letters, Return.
    await press(tester, LogicalKeyboardKey.enter);
    tester.testTextInput.enterText('health');
    await tester.pumpAndSettle();
    expect(find.text('Return files it under Health'), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Filed under Health'), findsOne);

    // It has left the list, but its detail stays, so that a mistake can be seen.
    expect(placeOf(app).entryId, id);
    expect(find.bySemanticsLabel('Health, change'), findsOne);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(chosenRow(tester), third);

    await pressCommand(tester, LogicalKeyboardKey.arrowDown);
    final last = chosenRow(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(chosenRow(tester), last);
    await press(tester, LogicalKeyboardKey.home);
    expect(chosenRow(tester), first);
  });

  testApp('a new category gets its name from what was typed, and Escape leaves all as it was', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Books')),
    );
    await tester.tap(find.bySemanticsLabel('Books, change'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Find or make a category'), findsOne);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.bySemanticsLabel('Find or make a category'), findsNothing);

    // The list has the keyboard again. The first one was chosen by nobody, and is still shown after
    // it left.
    await press(tester, LogicalKeyboardKey.enter);
    tester.testTextInput.enterText('Comic books');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New: Comic books'));
    await tester.pumpAndSettle();
    expect(find.text('Filed under Comic books'), findsOne);
    expect(find.bySemanticsLabel('Comic books, change'), findsOne);
    expect(placeOf(app).entryId, isNotNull);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(find.bySemanticsLabel('Books, change'), findsOne);
  });

  testApp('another screen can open it with a filter, or one of thousands chosen', (tester) async {
    final app = await pumpApp(tester, demo);
    const books = TransactionFilter(category: 'Expenses:Books');
    app.places.open(const TransactionsPlace(filter: books));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Category: Books'), findsOne);
    expect(find.textContaining(RegExp(r'^\d+ transactions, S\$')), findsOne);
    await pressCommand(tester, LogicalKeyboardKey.arrowDown);
    final id = placeOf(app).entryId!, row = chosenRow(tester);

    // The oldest of them is far down in the whole list.
    await pressCommand(tester, LogicalKeyboardKey.digit1);
    app.places.open(TransactionsPlace(entryId: id));
    await tester.pumpAndSettle();
    expect(chosenRow(tester), row);
    expect(find.text('All categories'), findsOne);

    // And stays in sight when a filter goes.
    app.places.open(TransactionsPlace(filter: books, entryId: id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.isEmpty, isTrue);
    expect(chosenRow(tester), row);
  });

  testApp('filters are menus, and add up', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    await tester.tap(find.bySemanticsLabel('Category: All categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Groceries'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.category, 'Expenses:Groceries');

    // After a menu the arrow keys belong to the list.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(placeOf(app).entryId, isNotNull);

    // With the keyboard: several months at once come first, then each month, the newest first.
    Future<MonthRange?> choose(int down) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^Period: ')));
      await tester.pumpAndSettle();
      for (var i = 0; i < down; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.enter);
      expect(placeOf(app).filter.category, 'Expenses:Groceries');
      return placeOf(app).filter.period;
    }

    expect(await choose(1), MonthRange(Month(2030, 9), Month(2030, 11)));
    expect(find.text('Groceries from September to November'), findsOne);
    // From that one: the last 12 months, 2030, 2029 and then November.
    expect(await choose(4), Month(2030, 11).only);
  });

  testApp('search narrows the list while typing, and says when there is nothing', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    await press(tester, LogicalKeyboardKey.slash);
    expect(app.search.hasPrimaryFocus, isTrue);
    tester.testTextInput.enterText('sunbird');
    await tester.pumpAndSettle();
    expect(chosenRow(tester), contains('Sunbird'));
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(placeOf(app).entryId, isNotNull);
    expect(placeOf(app).filter.search, 'sunbird');

    await pressCommand(tester, LogicalKeyboardKey.keyF);
    tester.testTextInput.enterText('zebra');
    await tester.pumpAndSettle();
    expect(find.text('No transactions match “zebra”'), findsOne);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.text('zebra'), findsNothing);
    expect(chosenRow(tester), isNotEmpty);
  });

  testApp('VoiceOver hears what each part is', (tester) async {
    final app = await pumpApp(
      tester,
      demo,
      place: const TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Groceries')),
    );
    // Said in full, though the screen has the account without its dots and the day only once.
    final row = find.bySemanticsLabel(RegExp(r'^\d+ \w+( 2029)?, .+, Groceries, .+, −[\d,.]+\d$'));
    expect(row, findsAtLeast(10));
    expect(
      tester.getSemantics(row.first),
      isSemantics(isButton: true, isSelected: true, isFocused: true, hasTapAction: true),
    );
    expect(tester.getSemantics(row.at(1)), isSemantics(isSelected: false, isFocused: false));
    tester.semantics.tap(find.semantics.byLabel(tester.getSemantics(row.at(1)).label).first);
    await tester.pumpAndSettle();
    expect(placeOf(app).entryId, isNotNull);

    final ledgerView = find.bySemanticsLabel('Ledger view');
    expect(tester.getSemantics(ledgerView), isSemantics(hasToggledState: true, isToggled: false));

    // From the number to its line in the file.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Open .+, \w+')));
    await tester.pumpAndSettle();
    expect(
      app.places.current,
      isA<FilesPlace>()
          .having((place) => place.fileId, 'fileId', isNotNull)
          .having((place) => place.line, 'line', isNotNull),
    );
  });

  testApp('the Ledger view has postings and Beancount text, and stays on', (tester) async {
    final app = await pumpApp(
      tester,
      demo,
      place: const TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Groceries')),
    );
    expect(find.text('Debit'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Ledger view'));
    await tester.pumpAndSettle();
    expect(find.text('Debit'), findsOne);
    expect(find.textContaining('  Expenses:Groceries '), findsOne);

    app.places.show(Section.overview);
    await tester.pumpAndSettle();
    app.places.show(Section.transactions);
    await tester.pumpAndSettle();
    expect(find.text('Debit'), findsOne);
  });

  testApp('what was taken for one transfer can be taken apart, and what was typed deleted', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    ledger.enter('Added', lunch);
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(filter: TransactionFilter(search: 'transfer to ocbc')),
    );
    expect(find.text('Moved'), findsOne);
    await tester.tap(find.text('Separate them'));
    await tester.pumpAndSettle();
    expect(find.text('Moved'), findsNothing);

    app.places.open(const TransactionsPlace());
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown);
    final next = chosenRow(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(chosenRow(tester), startsWith('1 Dec, Lunch, '));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsNothing);
    expect(chosenRow(tester), next);
  });

  testApp('a new entry stays open while others are looked at', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace(isAdding: true));
    final line = find.descendant(of: find.byType(EntryLine), matching: find.byType(EditableText));
    await tester.enterText(line, '4.50 kopi');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^30 Nov, ')).at(1));
    await tester.pumpAndSettle();
    expect(placeOf(app).entryId, isNotNull);
    expect(tester.widget<EditableText>(line).controller.text, '4.50 kopi');
  });

  testApp('a suggested category is taken with a click or ⌘ Return, and comes back with Undo', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const TransactionsPlace());
    final suggested = find.byType(Suggested);
    expect(chosenRow(tester), contains('Not sorted yet, suggested Interest'));
    expect(find.text('${CommandKey.write('Return')} files it under Interest'), findsOne);
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(find.text('Filed under Interest'), findsOne);
    expect(chosenRow(tester), isNot(contains('suggested')));
    expect(find.bySemanticsLabel('Interest, change'), findsOne);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(chosenRow(tester), contains('suggested Interest'));

    // Return opens the others, and Return again takes it.
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Return files it under Interest'), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(chosenRow(tester), isNot(contains('suggested')));

    await tester.tap(suggested.at(3));
    await tester.pumpAndSettle();
    expect(chosenRow(tester), allOf(contains('Eating out'), isNot(contains('suggested'))));
    expect(placeOf(app).entryId, isNotNull);

    // It works from the search field too, and in the picker it takes what was typed there.
    app.places.replace(const TransactionsPlace(filter: TransactionFilter(search: 'kite cafe')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SearchField));
    await tester.pumpAndSettle();
    expect(chosenRow(tester), contains('suggested Eating out'));
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(chosenRow(tester), allOf(contains('Eating out'), isNot(contains('suggested'))));
    await tester.tap(suggested.first);
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(chosenRow(tester), contains('suggested Eating out'));
    await press(tester, LogicalKeyboardKey.enter);
    await tester.enterText(find.widgetWithText(Input, 'Find or make a category'), 'transp');
    await tester.pumpAndSettle();
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(chosenRow(tester), contains('Transport'));

    // Where nothing is suggested, the keys do nothing.
    app.places.replace(const TransactionsPlace(filter: TransactionFilter(search: 'tinder')));
    await tester.pumpAndSettle();
    expect(chosenRow(tester), contains('Not sorted yet, Citi'));
    final changes = revisionOf(ledger);
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(revisionOf(ledger), changes);
  });

  testApp('a suggestion that was taken shows at once, and only once', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final slow = SlowLink(LedgerDesk(ledger));
    await pumpApp(tester, ledger, link: slow, place: const TransactionsPlace());
    await pressCommand(tester, LogicalKeyboardKey.enter);
    await pressCommand(tester, LogicalKeyboardKey.enter);
    expect(slow.sent, hasLength(1));
    expect(chosenRow(tester), contains('Interest Credit, Interest, UOB One'));
    slow.refuse();
    await tester.pumpAndSettle();
    expect(chosenRow(tester), contains('suggested Interest'));
    await pressCommand(tester, LogicalKeyboardKey.enter);
    slow.release();
    await tester.pumpAndSettle();
    expect(chosenRow(tester), isNot(contains('suggested')));
  });

  testApp('all suggestions can be taken together in Review', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    await tester.tap(find.text('Accept them together'));
    await tester.pumpAndSettle();
    expect(app.places.current, isA<ReviewPlace>().having((p) => p.isEverywhere, 'all', isTrue));
    app.places.open(const TransactionsPlace(filter: TransactionFilter(search: 'kite')));
    await tester.pumpAndSettle();
    expect(find.text('Accept them together'), findsNothing);
  });

  testApp('the month stays above its rows, and never over the chosen one', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final top = tester.getTopLeft(find.byType(TransactionListView)).dy;
    final november = tester.getRect(find.text('November'));
    // Far into the list and back up, a row at a time.
    for (var i = 0; i < 6; i++) {
      await press(tester, LogicalKeyboardKey.pageDown);
    }
    expect(find.text('November').hitTestable(), findsNothing);
    for (var i = 0; i < 45; i++) {
      await press(tester, LogicalKeyboardKey.arrowUp);
      final row = find.byWidgetPredicate(
        (it) => it is Semantics && it.properties.label == chosenRow(tester),
      );
      expect(tester.getTopLeft(row).dy, greaterThanOrEqualTo(top + 34));
    }
    await press(tester, LogicalKeyboardKey.home);
    expect(tester.getRect(find.text('November')).top, closeTo(november.top, 4));
  });

  testApp('“Show all” keeps the person, and then shows everyone', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    shareAccounts(ledger);
    const mei = OnePerson('Mei');
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(
        filter: TransactionFilter(whose: mei, category: 'Expenses'),
      ),
    );
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter, const TransactionFilter(whose: mei));
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.isEmpty, isTrue);
  });

  testApp('the search can be emptied with its cross', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    expect(find.bySemanticsLabel('Clear search'), findsNothing);
    final height = tester.getSize(find.byType(SearchField)).height;
    await tester.enterText(find.byType(SearchField), '>1,000');
    await tester.pumpAndSettle();
    expect(find.text('“>1,000”'), findsOne);
    expect(tester.getSize(find.byType(SearchField)).height, height);
    await tester.tap(find.bySemanticsLabel('Clear search'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.isEmpty, isTrue);
  });

  testApp('one account isn’t named in each of its rows, but the other one of a transfer is', (
    tester,
  ) async {
    await pumpApp(
      tester,
      demo,
      place: const TransactionsPlace(filter: TransactionFilter(account: 'Assets:DBS:2225')),
    );
    final list = find.byType(TransactionListView);
    Finder inList(String text) => find.descendant(of: list, matching: find.text(text));
    expect(inList('DBS •••• 2225'), findsNothing);
    expect(inList('To UOB One'), findsWidgets);
    // VoiceOver still hears both.
    expect(find.bySemanticsLabel(RegExp('Transfer, To UOB One')), findsWidgets);
  });

  testApp('a double click on a suggestion files only one, though the rows move up', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    const filter = TransactionFilter(isUnsorted: true);
    final app = await pumpApp(tester, ledger, place: const TransactionsPlace(filter: filter));
    final at = tester.getCenter(find.byType(Suggested).first);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 120));
    final after = revisionOf(ledger), chosen = placeOf(app).entryId;
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect((revisionOf(ledger), placeOf(app).entryId), (after, chosen));
  });

  testApp('a transaction leads to its payee, category and account, and stays chosen', (
    tester,
  ) async {
    const place = TransactionsPlace(filter: TransactionFilter(search: 'orchid cabs'));
    final app = await pumpApp(tester, demo, place: place);
    await press(tester, LogicalKeyboardKey.arrowDown);
    final id = placeOf(app).entryId, link = find.text('Others like this');
    expect(id, isNotNull);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect((placeOf(app).filter.payeeOf, placeOf(app).entryId), (id, id));
    expect(chosenRow(tester), contains('Orchid Cabs'));
    // It is shown already, also by another one of them.
    expect(link, findsNothing);
    await tester.tap(find.byType(TransactionListView));
    await tester.pumpAndSettle();
    expect(placeOf(app).entryId, isNot(id));
    expect(link, findsNothing);

    await tester.tap(find.text('Everything in UOB card •••• 4417'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter, const TransactionFilter(account: 'Liabilities:UOB:Card:4417'));
    app.places.back();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('All payees'));
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.isEmpty, isTrue);
    app.places.back();
    await tester.pumpAndSettle();
    expect(placeOf(app).filter.search, 'orchid cabs');
  });

  testApp('very long names and amounts fit the smallest window', (tester) async {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final name = 'A-Name-That-Never-Ends' * 4, amount = Decimal.parse('98765432101.25');
    ledger.enter(
      'Added',
      Transaction(
        Head(Day(2030, 12, 1)),
        payee: name,
        postings: [
          Posting('Expenses:$name', number: amount, currency: 'IDR'),
          Posting('Assets:$name', number: -amount, currency: 'IDR'),
        ],
      ),
    );
    await pumpApp(
      tester,
      ledger,
      place: TransactionsPlace(filter: TransactionFilter(account: 'Assets:$name')),
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    await tester.tap(find.bySemanticsLabel('Ledger view'));
    await press(tester, LogicalKeyboardKey.enter);
    // Such a name fills the screen above the postings.
    final detail = find.byType(ListView).last;
    await tester.dragUntilVisible(find.text('Credit'), detail, const Offset(0, -100));
    expect(tester.takeException(), isNull);
    // The amounts leave room for the accounts beside them.
    expect(tester.getSize(find.text('Account')).height, tester.getSize(find.text('Debit')).height);
  });

  for (final isOnPhone in [false, true]) {
    (isOnPhone ? testPhone : testApp)(
      'a transaction is split between categories, and Undo puts it back${isOnPhone ? ' on a phone' : ''}',
      (tester) async {
        final ledger = Ledger.inMemory();
        addTearDown(ledger.close);
        for (final (payee, category, amount) in [
          ('Shop', 'Expenses:Shopping', '5.00'),
          ('Market', 'Expenses:Groceries', '40.00'),
        ]) {
          ledger.enter(
            'Added',
            Transaction(
              Head(Day(2030, 12, 1)),
              payee: payee,
              postings: [
                Posting(category, number: Decimal.parse(amount), currency: 'SGD'),
                Posting('Assets:Cash', number: -Decimal.parse(amount), currency: 'SGD'),
              ],
            ),
          );
        }
        final id = ledger.entries
            .whereType<Transaction>()
            .singleWhere((t) => t.payee == 'Market')
            .id!;
        final place = TransactionsPlace(entryId: id);
        isOnPhone
            ? await pumpPhone(tester, ledger, place: place)
            : await pumpApp(tester, ledger, place: place);
        await tester.tap(find.text('Split it between categories'));
        await tester.pumpAndSettle();
        expect(find.text(r'How much of S$40.00 was for what?'), findsOne);
        // The amount has the keyboard already.
        tester.testTextInput.enterText('9.50');
        await tester.pumpAndSettle();
        expect(find.text(r'S$30.50'), findsOne);
        // Not before each part has a category.
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(ledger.partsOf(id), hasLength(1));
        await tester.tap(find.text('Choose a category'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shopping').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Split between Groceries and Shopping'), findsOne);
        expect(ledger.partsOf(id), {
          'Expenses:Groceries': Decimal.parse('30.50'),
          'Expenses:Shopping': Decimal.parse('9.50'),
        });
        expect(find.text('Change the split'), findsOne);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(ledger.partsOf(id), hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
