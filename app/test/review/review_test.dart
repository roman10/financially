import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, MatchReason, Posting, Transaction;

import '../support.dart';

void main() {
  /// A ledger with a question for each of [entries], and nothing else.
  Ledger withQuestions(List<(Day day, String title)> entries) {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    for (final (day, title) in entries) {
      ledger.enter(
        'Added $title',
        Transaction(
          Head(day),
          flag: '*',
          payee: title,
          postings: [
            Posting('Expenses:To-Review', number: Decimal.one, currency: 'SGD'),
            Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
          ],
        ),
      );
    }
    return ledger;
  }

  Ledger demo() {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    return ledger;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  /// The question on the screen, which is the only large text with a question mark in it.
  Finder question(String text) =>
      find.descendant(of: find.byType(CustomScrollView), matching: find.textContaining(text));

  /// A shop that was paid from two accounts, and a third account.
  Ledger paidFromTwo() {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    for (final (day, payee, to, from) in [
      (Day(2030, 9, 3), 'Finch', 'Expenses:To-Review', 'Assets:Kestrel'),
      (Day(2030, 11, 4), 'Finch', 'Expenses:To-Review', 'Assets:Wren'),
      (Day(2030, 11, 5), 'Plover', 'Assets:Heron', 'Income:Salary'),
    ]) {
      ledger.enter(
        'Added',
        Transaction(
          Head(day),
          flag: '*',
          payee: payee,
          postings: [
            Posting(to, number: Decimal.one, currency: 'SGD'),
            Posting(from, number: -Decimal.one, currency: 'SGD'),
          ],
        ),
      );
    }
    return ledger;
  }

  testApp('rows of several accounts each say theirs, and none of them can be the answer', (
    tester,
  ) async {
    await pumpApp(tester, paidFromTwo(), place: const ReviewPlace.everywhere());
    expect(find.textContaining(RegExp('^2 accounts, ')), findsOne);
    expect(find.text('Kestrel'), findsOne);
    expect(find.text('Wren'), findsOne);
    await tester.tap(find.text('My own account…'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Choice, 'Heron'), findsOne);
    expect(find.widgetWithText(Choice, 'Kestrel'), findsNothing);
    expect(find.widgetWithText(Choice, 'Wren'), findsNothing);
  });

  testApp('the keyboard is enough to answer every kind of question', (tester) async {
    final ledger = demo();
    await pumpApp(tester, ledger, place: const ReviewPlace());
    expect(question('Are these 33 the same as before?'), findsOne);

    // The nearest deposit is chosen, and right is the other one.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(question('Which deposit is your'), findsOne);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Matched as one transfer'), findsOne);
    final matched = ledger.transfers.singleWhere((t) => t.reason == MatchReason.said);
    expect((ledger.entry(matched.to)! as Transaction).narration, 'INCOMING PAYNOW');

    expect(question('Which one is the “Dinner” you entered?'), findsOne);
    await press(tester, LogicalKeyboardKey.keyN);
    expect(find.text('Kept as two'), findsOne);

    // Any letter starts to type what it was for.
    while (question('What was “TINDER').evaluate().isEmpty) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    await press(tester, LogicalKeyboardKey.keyT);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 't');
    await tester.enterText(find.byType(EditableText), 'tra');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Filed under Travel'), findsOne);
    expect(question('TINDER'), findsNothing);
    expect(find.byType(EditableText).evaluate(), hasLength(lessThan(2)));

    await pressCommand(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.enter);
    // One more, that could have been the dinner.
    expect(find.text('34 transactions filed'), findsOne);
    expect(question('the same as before?'), findsNothing);

    // Taken back, it is asked again.
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(question('Are these 34 the same as before?'), findsOne);
  });

  testApp('proposals of all months are filed at once, and Undo asks them again', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 9, 4), 'Alder Taxi'),
      (Day(2030, 10, 4), 'Birch Bakery'),
      (Day(2030, 11, 4), 'Cedar Hotel'),
      (Day(2030, 11, 3), 'Elder'),
    ]);
    await pumpApp(tester, ledger, place: const ReviewPlace(), size: const Size(1000, 680));
    await tester.tap(find.text('All months at once'));
    await tester.pumpAndSettle();
    expect(question('Are these 3 guesses right?'), findsOne);

    // One can still be asked by itself, and stays here.
    await tester.tap(find.text('Alder Taxi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask about it by itself'));
    await tester.pumpAndSettle();
    expect(question('What was “Alder Taxi” for?'), findsOne);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Filed under Transport'), findsOne);
    expect(question('Are these 2 guesses right?'), findsOne);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('2 transactions filed'), findsOne);
    expect(question('What was “Elder” for?'), findsOne);
    expect(ledger.questions, hasLength(1));

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(question('Are these 2 guesses right?'), findsOne);
    await tester.tap(find.text('Month by month'));
    await tester.pumpAndSettle();
    expect(find.text('November'), findsWidgets);
  });

  testApp('the next question doesn’t wait for the ledger, and answers wait together', (
    tester,
  ) async {
    final ledger = withQuestions([
      (Day(2030, 11, 4), 'Alder'),
      (Day(2030, 11, 3), 'Birch'),
      (Day(2030, 11, 2), 'Cedar'),
      (Day(2030, 11, 1), 'Elder'),
    ]);
    final slow = SlowLink(LedgerDesk(ledger));
    await pumpApp(tester, ledger, place: const ReviewPlace(), link: slow);
    for (final name in ['Alder', 'Birch', 'Cedar']) {
      expect(question('What was “$name” for?'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowRight);
      // No more than a frame.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
    }
    expect(question('What was “Elder” for?'), findsOne);
    expect(slow.sent, hasLength(1));

    // The third isn't on its way yet, so taking it back is free.
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(find.text('Cedar'), findsOne);
    expect(find.text('Birch'), findsNothing);

    // Another screen in between loses nothing.
    await pressCommand(tester, LogicalKeyboardKey.digit6);
    slow.release();
    await tester.pumpAndSettle();
    expect((slow.sent[1] as FileAnswers).answers, hasLength(1));
    await pressCommand(tester, LogicalKeyboardKey.digit5);
    expect(find.text('Birch'), findsNothing);
    slow.release();
    await tester.pumpAndSettle();
    expect(ledger.questions, hasLength(2));
    expect(find.text('Birch'), findsNothing);
    expect(find.text('Cedar'), findsOne);
  });

  testApp('Undo in the message leads back to the question', (tester) async {
    final ledger = withQuestions([(Day(2030, 11, 4), 'Alder'), (Day(2030, 11, 3), 'Birch')]);
    await pumpApp(tester, ledger, place: const ReviewPlace());
    await tester.tap(find.text('Books'));
    await tester.pumpAndSettle();
    expect(question('Birch'), findsWidgets);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(question('What was “Alder” for?'), findsOne);
    expect(ledger.questions, hasLength(2));
  });

  testApp('one of many is asked by itself, and then the others again', (tester) async {
    await pumpApp(tester, demo(), place: const ReviewPlace());
    await tester.tap(find.bySemanticsLabel(RegExp('^KITE CAFE SINGAPORE, 4 times')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask about it by itself'));
    await tester.pumpAndSettle();
    expect(question('What were these from “KITE CAFE SINGAPORE” for?'), findsOne);
    expect(find.text('29 transactions'), findsOne);
    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    expect(find.text('4 transactions filed under Shopping'), findsOne);
    expect(question('Are these 29 the same as before?'), findsOne);
  });

  testApp('after a month comes the one before it, and then there is nothing left', (tester) async {
    final app = await pumpApp(
      tester,
      withQuestions([(Day(2030, 11, 4), 'Alder'), (Day(2030, 9, 3), 'Birch')]),
      place: const ReviewPlace(),
    );
    Future<void> answer() async {
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
    }

    await answer();
    expect(find.text('Nothing left in November'), findsOne);
    await press(tester, LogicalKeyboardKey.enter);
    expect(app.places.current, isA<ReviewPlace>().having((p) => p.month, 'month', '2030-09'));
    expect(question('What was “Birch” for?'), findsOne);
    await answer();
    expect(find.text('Nothing left to review'), findsOne);
  });

  testApp('what was matched can be separated, and a row opens its line in the file', (
    tester,
  ) async {
    final ledger = demo(), count = ledger.transfers.length;
    final app = await pumpApp(tester, ledger, place: const ReviewPlace());
    await tester.tap(find.text('Transfer').first);
    await tester.pumpAndSettle();
    expect(question('One transfer, seen from both sides'), findsOne);
    await tester.tap(find.bySemanticsLabel(RegExp('Show in the file')).first);
    await tester.pumpAndSettle();
    expect(app.places.current, isA<FilesPlace>().having((p) => p.line, 'line', isNotNull));

    // The way back leads to the same one.
    await pressKeys(tester, CommandKey.back);
    expect(question('One transfer, seen from both sides'), findsOne);
    await press(tester, LogicalKeyboardKey.keyN);
    expect(find.text('Separated'), findsOne);
    expect(ledger.transfers, hasLength(count - 1));
  });

  testApp('VoiceOver hears each question, and what every button does', (tester) async {
    await pumpApp(tester, demo(), place: const ReviewPlace());
    tester.takeAnnouncements();
    final row = find.bySemanticsLabel(RegExp(r'^Which deposit is it\?, S\$800.00, '));
    expect(tester.getSemantics(row), isSemantics(isButton: true, isSelected: false));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(tester.getSemantics(row), isSemantics(isButton: true, isSelected: true));
    expect(
      tester.takeAnnouncements().single.message,
      startsWith(r'Which deposit is your S$800.00? It left DBS •••• 2225 on 3 November.'),
    );
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.takeAnnouncements().single.message, '4 Nov deposit');
    expect(tester.getSemantics(question('Which deposit is your')), isSemantics(isHeader: true));
    expect(
      find.bySemanticsLabel(r'INCOMING PAYNOW, S$800.00, 4 Nov, a day later. Show in the file'),
      findsOne,
    );
    expect(find.bySemanticsLabel('Older: October'), findsOne);
  });

  testApp('everything fits in the smallest window, with large text too', (tester) async {
    final ledger = demo();
    ledger.undo(ledger.changes.log().firstWhere((batch) => batch.label.startsWith('Sorted')).id);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, ledger, place: const ReviewPlace(), size: const Size(1000, 680));
    // Something that doesn't fit makes the test fail.
    final seen = <String>{};
    for (var i = 0; i < 25; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
      seen.add(
        tester
            .widget<Text>(
              find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Text)).first,
            )
            .data!,
      );
    }
    expect(seen.length, greaterThan(10));
  });

  testApp('a matched transfer says whose the accounts are and marks what proves it', (
    tester,
  ) async {
    final ledger = demo();
    shareAccounts(ledger);
    await pumpApp(tester, ledger, place: const ReviewPlace());
    final pairs = const ReviewQuery(null).answer(LedgerNow(ledger)).matched;
    final pair = pairs.firstWhere((pair) => pair.isProven && pair.other.owners.isNotEmpty);
    await tester.tap(find.text(pair.subtitle));
    await tester.pumpAndSettle();
    expect(question(pair.question), findsOne);
    expect(find.text(pair.toDo), findsOne);
    // VoiceOver hears it with the name of the account.
    expect(find.bySemanticsLabel('${pair.other.wentWhere}\n${pair.other.account}'), findsOne);
    expect(marked(tester), hasLength(greaterThan(0)));
    expect(find.byType(Highlight).evaluate(), hasLength(2));
    expect(tester.widgetList<Highlight>(find.byType(Highlight)).map((h) => h.isOn), [false, false]);
  });

  testApp('a guess says what it goes by, to VoiceOver too', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 10, 4), 'Alder'),
      (Day(2030, 11, 4), 'Alder'),
      (Day(2030, 11, 3), 'Birch Bakery'),
    ]);
    final october = ledger.questions.firstWhere((q) => q.about.entry.day.month == Month(2030, 10));
    ledger.categorise({october.about.entry.id!: 'Expenses:Books'});
    await pumpApp(tester, ledger, place: const ReviewPlace());
    const reason = 'You filed the same under Books on 4 October.';
    expect(find.text(reason), findsOne);
    expect(find.bySemanticsLabel(RegExp('Cash. $reason Change')), findsOne);
    expect(find.text('This looks like Eating out, by the text alone.'), findsOne);
  });

  group('One of many that is changed', () {
    /// A list of two guesses.
    Ledger twoGuesses() =>
        withQuestions([(Day(2030, 11, 4), 'Alder Taxi'), (Day(2030, 11, 3), 'Birch Bakery')]);

    String accountOf(Ledger ledger, String title) => ledger.entries
        .whereType<Transaction>()
        .lastWhere((entry) => entry.payee == title)
        .postings
        .first
        .account;

    /// The row, which is what opens the menu.
    Finder row(String title) => find.bySemanticsLabel(RegExp('^$title, .* Change\$'));
    Finder field() =>
        find.byWidgetPredicate((it) => it is EditableText && it.focusNode.debugLabel == 'Change');
    Future<void> click(WidgetTester tester, Finder what) async {
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    Future<void> changeTo(WidgetTester tester, String title, String typed) async {
      await click(tester, row(title));
      await tester.enterText(field(), typed);
      await press(tester, LogicalKeyboardKey.enter);
    }

    testApp('stays in its place, and all are filed as one change', (tester) async {
      final ledger = twoGuesses();
      await pumpApp(tester, ledger, place: const ReviewPlace());
      final batches = ledger.changes.log().length;
      expect(find.text('Change'), findsNWidgets(2));
      await click(tester, find.text('Change').last);
      final at = tester.getTopLeft(find.text('Birch Bakery'));
      await click(tester, find.text('Groceries'));

      expect(field(), findsNothing);
      expect(tester.getTopLeft(find.text('Birch Bakery')).dx, at.dx);
      expect(find.text('Groceries'), findsOne);
      expect(find.text('Instead of Eating out.'), findsOne);
      expect(question('Are these 2 right now?'), findsOne);
      expect(question('You changed one. The other goes by the text alone.'), findsOne);
      expect(ledger.changes.log(), hasLength(batches));
      expect(ledger.questions, hasLength(2));

      // Opened with the pointer, so Return is still for the list.
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('2 transactions filed'), findsOne);
      expect(
        ledger.changes.log().where((batch) => batch.label.startsWith('Filed')).single.label,
        'Filed 2 transactions',
      );
      expect(accountOf(ledger, 'Birch Bakery'), 'Expenses:Groceries');
      expect(accountOf(ledger, 'Alder Taxi'), 'Expenses:Transport');

      // One Undo asks both again, as they were proposed.
      await pressCommand(tester, LogicalKeyboardKey.keyZ);
      expect(ledger.questions, hasLength(2));
      expect(question('Are these 2 guesses right?'), findsOne);
      expect(find.textContaining('Instead of'), findsNothing);
    });

    testApp('goes back with Undo, and with what was proposed', (tester) async {
      await pumpApp(tester, twoGuesses(), place: const ReviewPlace());
      await changeTo(tester, 'Birch Bakery', 'groc');
      expect(find.text('Instead of Eating out.'), findsOne);
      await click(tester, find.text('Undo'));
      expect(question('Are these 2 guesses right?'), findsOne);
      expect(find.text('Change'), findsNWidgets(2));

      await changeTo(tester, 'Birch Bakery', 'groc');
      await changeTo(tester, 'Birch Bakery', 'eating');
      expect(question('Are these 2 guesses right?'), findsOne);
      expect(find.textContaining('Instead of'), findsNothing);
    });

    testApp('of several rows changes as a whole', (tester) async {
      final ledger = demo();
      final all = const ReviewQuery(null).answer(LedgerNow(ledger)).asked.first as AskedAll;
      final kites = all.parts.singleWhere((part) => part.title == 'KITE CAFE SINGAPORE').entryIds;
      await pumpApp(tester, ledger, place: const ReviewPlace());
      await changeTo(tester, 'KITE CAFE SINGAPORE', 'groc');
      expect(question('Are these 33 right now?'), findsOne);
      expect(question('You changed 4 of them.'), findsOne);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('33 transactions filed'), findsOne);
      final accounts = [
        for (final id in kites) (ledger.entry(id)! as Transaction).postings.last.account,
      ];
      expect(accounts, List.filled(4, 'Expenses:Groceries'));
    });

    testApp('gets a new category, which is made once for several', (tester) async {
      final ledger = twoGuesses();
      await pumpApp(tester, ledger, place: const ReviewPlace());
      await changeTo(tester, 'Birch Bakery', 'gifts');
      await click(tester, row('Alder Taxi'));
      await tester.enterText(field(), 'gif');
      await tester.pumpAndSettle();
      // Found by its start, although it isn't in the ledger yet.
      expect(find.text('New: Gifts'), findsOne);
      expect(find.text('New: Gif'), findsOne);
      await press(tester, LogicalKeyboardKey.enter);
      expect(question('You changed both. Nothing is filed until you say so.'), findsOne);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('2 transactions filed under Gifts'), findsOne);
      expect(accountOf(ledger, 'Birch Bakery'), 'Expenses:Gifts');
      expect(accountOf(ledger, 'Alder Taxi'), 'Expenses:Gifts');
    });

    testApp('is changed with the keys alone, and none of them files the list', (tester) async {
      final ledger = twoGuesses();
      await pumpApp(tester, ledger, place: const ReviewPlace());
      final button = tester.getSemantics(row('Birch Bakery')).id;
      bool isThere() =>
          tester.getSemantics(row('Birch Bakery')).flagsCollection.isFocused == Tristate.isTrue;
      expect(button, isNotNull);
      for (var i = 0; i < 40 && !isThere(); i++) {
        await press(tester, LogicalKeyboardKey.tab);
      }
      expect(isThere(), isTrue);

      // Held down, the key that opens the menu takes nothing in it.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(field(), findsOne);
      await press(tester, LogicalKeyboardKey.escape);
      expect(field(), findsNothing);
      expect(isThere(), isTrue);

      // The arrows move in it. Nothing that fits is no answer.
      await press(tester, LogicalKeyboardKey.enter);
      await tester.enterText(field(), '?');
      await press(tester, LogicalKeyboardKey.enter);
      expect(field(), findsOne);
      expect(ledger.questions, hasLength(2));
      await tester.enterText(field(), '');
      await tester.pumpAndSettle();
      tester.takeAnnouncements();
      await press(tester, LogicalKeyboardKey.arrowDown);
      final marked = tester.takeAnnouncements().single.message;
      expect(question('Are these 2 guesses right?'), findsOne);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.takeAnnouncements().single.message,
        'Birch Bakery: $marked instead of Eating out',
      );
      expect(field(), findsNothing);
      expect(isThere(), isTrue);
      expect(ledger.questions, hasLength(2));
    });

    testApp('a click beside the menu only closes it', (tester) async {
      final ledger = twoGuesses();
      await pumpApp(tester, ledger, place: const ReviewPlace());
      await click(tester, row('Alder Taxi'));
      await tester.tapAt(tester.getTopLeft(question('Are these 2')) + const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      expect(ledger.questions, hasLength(2));
      await press(tester, LogicalKeyboardKey.enter);
      expect(ledger.questions, isEmpty);
    });

    testApp('stays changed at other questions, in other months and when more comes', (
      tester,
    ) async {
      final ledger = withQuestions([
        (Day(2030, 11, 4), 'Alder Taxi'),
        (Day(2030, 11, 3), 'Birch Bakery'),
        (Day(2030, 11, 2), 'Elder'),
        (Day(2030, 11, 1), 'Cedar Hotel'),
        (Day(2030, 10, 1), 'Finch'),
      ]);
      final desk = LedgerDesk(ledger);
      final app = await pumpApp(tester, ledger, place: const ReviewPlace(), link: desk);
      final change = find.text('Instead of Eating out.');
      await changeTo(tester, 'Birch Bakery', 'groc');
      expect(change, findsOne);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(question('What was “Elder” for?'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(change, findsOne);

      app.places.replace(ReviewPlace(month: Month(2030, 10)));
      await tester.pumpAndSettle();
      expect(question('What was “Finch” for?'), findsOne);
      // Another list doesn't know of it.
      app.places.replace(const ReviewPlace.everywhere());
      await tester.pumpAndSettle();
      expect(question('Are these 3 guesses right?'), findsOne);
      app.places.replace(ReviewPlace(month: Month(2030, 11)));
      await tester.pumpAndSettle();
      expect(change, findsOne);

      // Another device answers for one, then for the next, and the one that was changed stays.
      Future<void> elsewhere(String title) async {
        final entry = ledger.entries.whereType<Transaction>().singleWhere((t) => t.payee == title);
        await desk.change(FileUnder([entry.id!], 'Expenses:Books'));
        await tester.pumpAndSettle();
      }

      await elsewhere('Cedar Hotel');
      expect(question('Are these 2 right now?'), findsOne);
      expect(change, findsOne);
      await elsewhere('Alder Taxi');
      expect(question('Is this right now?'), findsOne);
      expect(change, findsOne);
      // Without its change it is a question like the others.
      await click(tester, find.text('Undo'));
      expect(question('What was “Birch Bakery” for?'), findsOne);
      expect(ledger.questions, hasLength(3));
    });

    testApp('forgets the change once another device has the answer', (tester) async {
      final ledger = twoGuesses(), desk = LedgerDesk(ledger);
      await pumpApp(tester, ledger, place: const ReviewPlace(), link: desk);
      await changeTo(tester, 'Birch Bakery', 'groc');
      final birch = ledger.entries.whereType<Transaction>().singleWhere(
        (t) => t.payee == 'Birch Bakery',
      );
      // Also while its menu is open.
      await click(tester, row('Birch Bakery'));
      final filed = await desk.change(FileUnder([birch.id!], 'Expenses:Books'));
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      expect(question('What was “Alder Taxi” for?'), findsOne);
      await desk.change(TakeBack(filed.undo!));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowUp, 2);
      expect(find.textContaining('Instead of'), findsNothing);
    });

    testApp('forgets the change if something else is proposed by now', (tester) async {
      final ledger = withQuestions([
        (Day(2030, 11, 4), 'Alder Taxi'),
        (Day(2030, 11, 3), 'Birch Bakery'),
        (Day(2030, 10, 3), 'Birch Bakery'),
      ]);
      final desk = LedgerDesk(ledger);
      await pumpApp(tester, ledger, place: const ReviewPlace(), link: desk);
      await changeTo(tester, 'Birch Bakery', 'groc');
      await changeTo(tester, 'Alder Taxi', 'trav');
      final october = ledger.entries.whereType<Transaction>().singleWhere(
        (t) => t.payee == 'Birch Bakery' && t.day.month == Month(2030, 10),
      );
      await desk.change(FileUnder([october.id!], 'Expenses:Books'));
      await tester.pumpAndSettle();
      expect(find.text('You filed the same under Books on 3 October.'), findsOne);
      expect(find.text('Instead of Eating out.'), findsNothing);
      expect(find.text('Instead of Transport.'), findsOne);
      expect(question('You changed one.'), findsOne);
    });

    testApp('VoiceOver hears what it is now, and what each button does', (tester) async {
      await pumpApp(tester, twoGuesses(), place: const ReviewPlace());
      await changeTo(tester, 'Birch Bakery', 'groc');
      final now = find.bySemanticsLabel(
        r'Birch Bakery, 3 Nov, S$1.00, Cash. Groceries instead of Eating out. Change',
      );
      expect(tester.getSemantics(now), isSemantics(isButton: true, hasTapAction: true));
      final undo = find.bySemanticsLabel('Undo: Birch Bakery is Eating out again');
      expect(tester.getSemantics(undo), isSemantics(isLink: true, hasTapAction: true));
      await click(tester, now);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Groceries')),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(find.bySemanticsLabel('Ask about it by itself'), findsOne);
      expect(find.bySemanticsLabel('Find or make a category'), findsOne);
    });

    testApp('fits in the smallest window with owners and large text', (tester) async {
      final ledger = demo();
      shareAccounts(ledger, people: ['Adrian Alexander', 'Mei Lin', 'Theodore']);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, ledger, place: const ReviewPlace(), size: const Size(1000, 680));
      final kite = row('KITE CAFE SINGAPORE');
      await tester.ensureVisible(kite);
      await changeTo(tester, 'KITE CAFE SINGAPORE', 'Gifts for the whole family');
      await tester.ensureVisible(kite);
      await tester.pumpAndSettle();
      expect(find.text('Gifts for the whole family'), findsOne);
      await click(tester, kite);
      final menu = tester.getRect(find.text('Ask about it by itself'));
      expect(menu.bottom, lessThan(680));
      expect(menu.right, lessThan(1000));
    });
  });
}

/// The texts under the marker.
List<String> marked(WidgetTester tester) {
  final found = <String>[];
  for (final text in tester.widgetList<Text>(find.byType(Text))) {
    text.textSpan?.visitChildren((span) {
      if (span case TextSpan(:final text?, :final style?)
          when style.backgroundColor == Tones.mark) {
        found.add(text);
      }
      return true;
    });
  }
  return found;
}
