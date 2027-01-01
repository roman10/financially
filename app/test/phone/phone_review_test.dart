import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, MatchReason, Posting;

import '../support.dart';
import 'phone_support.dart';

/// Review on the phone: one question at a time, each answered with one tap.
void main() {
  Ledger demo() {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    return ledger;
  }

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

  /// Opened from the overview, as a person does.
  Future<App> open(
    WidgetTester tester,
    Ledger ledger, {
    ReviewPlace place = const ReviewPlace(),
    LedgerLink? link,
    Size size = phoneSize,
  }) async {
    final app = await pumpPhone(tester, ledger, link: link, size: size);
    app.places.open(place);
    await tester.pumpAndSettle();
    return app;
  }

  /// Until a tap isn't taken for the second of a double tap any more.
  Future<void> wait(WidgetTester tester) => tester.pump(const Duration(milliseconds: 400));

  Future<void> tap(WidgetTester tester, Object what) async {
    final found = what is Finder ? what : find.text(what as String);
    await tester.ensureVisible(found.last);
    await tester.pumpAndSettle();
    await tester.tap(found.hitTestable().last);
    await tester.pumpAndSettle();
    await wait(tester);
  }

  Finder labelled(Pattern label) => find.bySemanticsLabel(label);

  testPhone('one tap answers each kind of question, until the month is done', (tester) async {
    final ledger = demo();
    final app = await open(tester, ledger);
    expect(find.text('8 left'), findsOne);
    await tap(tester, 'Yes, file all 33');
    expect(find.text('33 transactions filed'), findsOne);

    // Nothing is chosen beforehand, and each has a button of its own.
    expect(find.text(r'Which deposit is your S$800.00?'), findsOne);
    await tap(tester, labelled('This one, 4 Nov deposit'));
    expect(find.text('Matched as one transfer'), findsOne);
    final matched = ledger.transfers.singleWhere((t) => t.reason == MatchReason.said);
    expect((ledger.entry(matched.to)! as Transaction).narration, 'INCOMING PAYNOW');

    expect(find.text('Which one is the “Dinner” you entered?'), findsOne);
    await tap(tester, 'Neither');
    expect(find.text('Kept as two'), findsOne);

    var answers = 0;
    while (find.text('Go on with October').evaluate().isEmpty) {
      final together = find.textContaining('Yes, file');
      await tap(tester, together.evaluate().isEmpty ? 'Shopping' : together);
      expect(++answers, lessThan(12));
    }
    expect(find.text('Nothing left in November'), findsOne);
    expect(ledger.questions.where((q) => q.about.entry.day.month == Month(2030, 11)), isEmpty);

    await tap(tester, 'Go on with October');
    expect(app.places.current, isA<ReviewPlace>().having((p) => p.month, 'month', '2030-10'));
    // All of it is one page, so one step leads back.
    await tap(tester, labelled('Back'));
    expect(app.places.current, isA<OverviewPlace>());
  });

  testPhone('a question says whose the accounts are, and a guess what it goes by', (tester) async {
    final ledger = demo();
    shareAccounts(ledger);
    await open(tester, ledger);
    await tap(tester, 'Later');
    final about = const ReviewQuery(null)
        .answer(LedgerNow(ledger))
        .asked
        .whereType<AskedWhich>()
        .first;
    for (final row in [about.about, ...about.candidates]) {
      expect(row.owners, isNotEmpty);
      expect(labelled('${row.wentWhere}\n${row.account}'), findsWidgets);
    }
    while (find.textContaining('guesses right?').evaluate().isEmpty) {
      await tap(tester, 'Later');
    }
    expect(labelled(RegExp('’s .*(You filed|This looks like) .* Change')), findsWidgets);
  });

  testPhone('the transactions lead to all questions, and back', (tester) async {
    final app = await pumpPhone(tester, demo(), place: const TransactionsPlace());
    final months = await app.ledger.ask(const ToReviewQuery());
    final all = months.values.reduce((sum, count) => sum + count);
    expect(months.length, greaterThan(1));
    final row = labelled('$all questions to review');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    await tap(tester, row);
    expect(app.places.current, const ReviewPlace());
    expect(find.text('8 left'), findsOne);
    await tap(tester, labelled('Back'));
    expect(app.places.trail, [const TransactionsPlace()]);
    expect(row.hitTestable(), findsOne);
  });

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

  testPhone('rows of several accounts each say theirs, and none of them can be the answer', (
    tester,
  ) async {
    await pumpPhone(tester, paidFromTwo(), place: const ReviewPlace.everywhere());
    expect(find.textContaining(RegExp('^2 accounts, ')), findsOne);
    expect(find.textContaining(', Kestrel'), findsOne);
    expect(find.textContaining(', Wren'), findsOne);
    await tap(tester, find.text('My own account…'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Choice, 'Heron'), findsOne);
    expect(find.widgetWithText(Choice, 'Kestrel'), findsNothing);
    expect(find.widgetWithText(Choice, 'Wren'), findsNothing);
  });

  testPhone('they lead to all that is suggested too, to accept it together', (tester) async {
    final app = await pumpPhone(tester, demo(), place: const TransactionsPlace());
    final row = labelled('87 suggestions for categories. Check and accept');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    // Beside the questions, so that the list begins higher up.
    expect(tester.getRect(row).top, tester.getRect(labelled('18 questions to review')).top);
    await tap(tester, row);
    expect(app.places.current, const ReviewPlace.everywhere());
    expect(find.text('Are these 87 the same as before?'), findsOne);
  });

  testPhone('they only do so while the list is about everything', (tester) async {
    final ledger = demo();
    shareAccounts(ledger);
    final app = await pumpPhone(tester, ledger, place: const TransactionsPlace());
    final row = labelled(RegExp('questions? to review')), suggested = find.text('87 suggestions');
    expect(row, findsOne);
    expect(suggested, findsOne);
    for (final filter in const [
      TransactionFilter(search: 'kite'),
      TransactionFilter(isUnsorted: true),
      TransactionFilter(whose: OnePerson('Mei')),
    ]) {
      app.places.replace(TransactionsPlace(filter: filter));
      await tester.pumpAndSettle();
      expect(row, findsNothing, reason: '$filter');
      expect(suggested, findsNothing, reason: '$filter');
      app.places.replace(const TransactionsPlace());
      await tester.pumpAndSettle();
      expect(row, findsOne);
    }
  });

  testPhone('the last question goes and comes without moving the list', (tester) async {
    final ledger = withQuestions([
      for (var day = 1; day <= 28; day++) (Day(2030, 11, day), 'Shop $day'),
    ]);
    final [last, ...others] = [...ledger.entries.whereType<Transaction>().map((e) => e.id!)];
    ledger.categorise({for (final id in others) id: 'Expenses:Books'}, label: 'Sorted');
    final app = await pumpPhone(tester, ledger, place: const TransactionsPlace());
    final row = find.text('1 question to review', skipOffstage: false);
    expect(row, findsOne);
    await tester.drag(find.text('Shop 25'), const Offset(0, -500));
    await tester.pumpAndSettle();
    // From the top of the list. The message with its Undo covers what is further down.
    double below() =>
        tester.getTopLeft(find.text('Shop 20').hitTestable()).dy -
        tester.getTopLeft(find.byType(CustomScrollView)).dy;
    final at = below();

    await app.ledger.change(FileUnder([last], 'Expenses:Books'));
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(below(), at);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(below(), at);
    await tester.drag(find.text('Shop 20'), const Offset(0, 800));
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOne);
  });

  testPhone('the way to the questions is whole on a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPhone(tester, demo(), place: const TransactionsPlace(), size: smallPhone);
    final says = find.textContaining('questions to review'), leads = find.text('Review');
    expect(find.text('Check and accept').hitTestable(), findsOne);
    expect(tester.getTopLeft(leads).dy, greaterThanOrEqualTo(tester.getBottomLeft(says).dy));
    await tap(tester, leads);
    expect(find.text('8 left'), findsOne);
  });

  testPhone('a double tap answers one question, and not the next one too', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 11, 4), 'Alder'),
      (Day(2030, 11, 3), 'Birch'),
      (Day(2030, 11, 2), 'Cedar'),
    ]);
    await open(tester, ledger);
    final books = tester.getCenter(find.text('Books'));
    await tester.tapAt(books);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('What was “Birch” for?'), findsOne);
    await tester.tapAt(books);
    await tester.pumpAndSettle();
    expect(find.text('What was “Birch” for?'), findsOne);
    expect(ledger.questions, hasLength(2));

    await wait(tester);
    await tester.tapAt(books);
    await tester.pumpAndSettle();
    expect(ledger.questions, hasLength(1));
    // Only one is left, so there is nothing to do before it.
    expect(find.text('What was “Cedar” for?'), findsOne);
    expect(find.text('Later'), findsNothing);
  });

  testPhone('“Later” comes round again, and Undo leads back', (tester) async {
    final ledger = withQuestions([(Day(2030, 11, 4), 'Alder'), (Day(2030, 11, 3), 'Birch')]);
    await open(tester, ledger);
    await tap(tester, 'Later');
    expect(find.text('What was “Birch” for?'), findsOne);
    await tap(tester, 'Later');
    expect(find.text('What was “Alder” for?'), findsOne);
    expect(find.text('2 left'), findsOne);

    await tap(tester, 'Books');
    expect(find.text('What was “Birch” for?'), findsOne);
    await tap(tester, 'Undo');
    expect(find.text('What was “Alder” for?'), findsOne);
    expect(ledger.questions, hasLength(2));
  });

  testPhone('one of many is asked by itself, and then the others again', (tester) async {
    await open(tester, demo());
    await tap(tester, labelled(RegExp('^KITE CAFE SINGAPORE, 4 times')));
    await tap(tester, 'Ask about it by itself');
    expect(find.text('What were these from “KITE CAFE SINGAPORE” for?'), findsOne);
    expect(labelled('Eating out, proposed'), findsOne);
    expect(find.text('Eating out'), findsOne);
    await tap(tester, 'Shopping');
    expect(find.text('4 transactions filed under Shopping'), findsOne);
    expect(find.text('Are these 29 the same as before?'), findsOne);
  });

  testPhone('one of many is changed in a sheet, and filed with the others', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 11, 4), 'Alder Taxi'),
      (Day(2030, 11, 3), 'Birch Bakery'),
    ]);
    await open(tester, ledger);
    final birch = labelled(RegExp('^Birch Bakery, .* Change\$'));
    await tap(tester, birch);
    expect(find.text('What was “Birch Bakery” for?'), findsOne);
    // The categories are there at once, and the keyboard only if somebody wants it.
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.getSemantics(labelled('Eating out').last), isSemantics(isSelected: true));

    // The second tap doesn't reach the button that files everything.
    final groceries = tester.getCenter(find.text('Groceries'));
    await tester.tapAt(groceries);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(groceries);
    await tester.pumpAndSettle();
    await wait(tester);
    expect(find.text('Are these 2 right now?'), findsOne);
    expect(find.text('Instead of Eating out.'), findsOne);
    expect(ledger.questions, hasLength(2));

    await tap(tester, 'Undo');
    expect(find.text('Are these 2 guesses right?'), findsOne);
    await tap(tester, birch);
    await tester.enterText(find.byType(EditableText), 'gifts');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(ledger.questions, hasLength(2));
    await tap(tester, 'New: Gifts');
    await tap(tester, 'Yes, file both');
    expect(find.text('2 transactions filed'), findsOne);
    final accounts = {
      for (final entry in ledger.entries.whereType<Transaction>())
        entry.payee: entry.postings.first.account,
    };
    expect(accounts, {'Alder Taxi': 'Expenses:Transport', 'Birch Bakery': 'Expenses:Gifts'});
    await tap(tester, 'Undo');
    expect(ledger.questions, hasLength(2));
    expect(find.text('Are these 2 guesses right?'), findsOne);
  });

  testPhone('a change is there again after other questions, and in the list', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 11, 4), 'Alder Taxi'),
      (Day(2030, 11, 3), 'Birch Bakery'),
      (Day(2030, 11, 2), 'Elder'),
    ]);
    final desk = LedgerDesk(ledger);
    await open(tester, ledger, link: desk);
    await tap(tester, labelled(RegExp('^Birch Bakery, .* Change\$')));
    // Answered on the Mac while the sheet is open, so the list is gone, and with it what to change.
    final alder = ledger.entries.whereType<Transaction>().singleWhere(
      (t) => t.payee == 'Alder Taxi',
    );
    final filed = await desk.change(FileUnder([alder.id!], 'Expenses:Books'));
    await tester.pumpAndSettle();
    await tap(tester, 'Groceries');
    expect(find.textContaining('Instead of'), findsNothing);
    expect(ledger.questions, hasLength(2));

    await desk.change(TakeBack(filed.undo!));
    await tester.pumpAndSettle();
    while (find.text('Are these 2 guesses right?').evaluate().isEmpty) {
      await tap(tester, 'Later');
    }
    await tap(tester, labelled(RegExp('^Birch Bakery, .* Change\$')));
    await tap(tester, 'Groceries');
    await tap(tester, 'Later');
    expect(find.text('What was “Elder” for?'), findsOne);
    await tap(tester, 'Later');
    expect(find.text('Instead of Eating out.'), findsOne);

    // One that only its change kept in the list is still there in the sheet.
    await desk.change(FileUnder([alder.id!], 'Expenses:Books'));
    await tester.pumpAndSettle();
    expect(find.text('Is this right now?'), findsOne);
    await tap(tester, '2 left');
    expect(labelled('Guesses, 1 transaction'), findsOne);
    await tap(tester, labelled('Close'));
    await tap(tester, 'Yes, file it');
    expect(find.text('Filed under Groceries'), findsOne);
  });

  testPhone('typing finds a category or makes one, and can be left', (tester) async {
    final ledger = withQuestions([(Day(2030, 11, 4), 'Alder'), (Day(2030, 11, 3), 'Birch')]);
    await open(tester, ledger);
    await tap(tester, 'Type what it was for');
    await tester.enterText(find.byType(EditableText), 'hou');
    await tester.pumpAndSettle();
    expect(find.text('Household'), findsNWidgets(2));
    expect(find.text('New: Hou'), findsOne);
    await tap(tester, 'Cancel');
    expect(find.text('What was “Alder” for?'), findsOne);
    expect(ledger.questions, hasLength(2));

    await tap(tester, 'Type what it was for');
    await tester.enterText(find.byType(EditableText), 'gifts');
    await tester.pumpAndSettle();
    // The keyboard's own button files nothing.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(ledger.questions, hasLength(2));
    // The sheet closes at the first tap, and the next question is behind it.
    final made = tester.getCenter(find.text('New: Gifts'));
    await tester.tapAt(made);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(made);
    await tester.pumpAndSettle();
    expect(ledger.questions, hasLength(1));
    expect(find.text('Filed under Gifts'), findsOne);
    expect(find.text('What was “Birch” for?'), findsOne);
  });

  testPhone('the person’s own accounts come into sight when asked for', (tester) async {
    await open(tester, demo(), size: const Size(375, 667));
    await tap(tester, '8 left');
    await tap(tester, 'DEPOSIT WISE');
    await tap(tester, 'My own account…');
    expect(find.text('Or my own account'), findsOne);
    await tester.tap(find.text('Wise').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Filed under Wise'), findsOne);
  });

  testPhone('the sheet has every question, the other months and what was matched', (tester) async {
    final ledger = demo(), count = ledger.transfers.length;
    final app = await open(tester, ledger);
    await tap(tester, labelled('8 questions left. Show all'));
    expect(
      tester.getSemantics(labelled(RegExp('^The same as before,'))),
      isSemantics(isSelected: true),
    );
    await tap(tester, labelled('Older: October'));
    expect(find.text('October'), findsOne);
    // Looking around changes nothing.
    await tap(tester, labelled('Close').last);
    expect(find.text('Are these 33 the same as before?'), findsOne);

    await tap(tester, '8 left');
    await tap(tester, 'All months at once');
    expect(find.text('Are these 87 the same as before?'), findsOne);
    await tap(tester, labelled(RegExp(r'^\d+ questions left\. Show all$')));
    await tap(tester, 'Month by month');
    expect(find.text('Are these 33 the same as before?'), findsOne);

    await tap(tester, '8 left');
    await tester.scrollUntilVisible(
      find.text('Transfer').first,
      80,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, find.text('Transfer').first);
    expect(app.places.current, isA<TransactionsPlace>());
    await tap(tester, 'Separate them');
    expect(ledger.transfers, hasLength(count - 1));
    await tap(tester, labelled('Back'));
    expect(app.places.current, isA<ReviewPlace>());
  });

  testPhone('says so when a question was answered on the Mac meanwhile', (tester) async {
    final ledger = withQuestions([
      (Day(2030, 11, 4), 'Alder'),
      (Day(2030, 11, 3), 'Birch'),
      (Day(2030, 11, 2), 'Cedar'),
    ]);
    final desk = LedgerDesk(ledger);
    await open(tester, ledger, link: desk);
    Future<void> onMac(String title) async {
      final entry = ledger.entries.whereType<Transaction>().singleWhere((t) => t.payee == title);
      await desk.change(FileUnder([entry.id!], 'Expenses:Books'));
    }

    // One that isn't open goes without a word.
    await onMac('Cedar');
    await tester.pumpAndSettle();
    expect(find.text('2 left'), findsOne);
    final notice = find.textContaining('The last question has an answer now.');
    expect(notice, findsNothing);

    await onMac('Alder');
    await tester.pumpAndSettle();
    expect(find.text('What was “Birch” for?'), findsOne);
    expect(notice, findsOne);
    await wait(tester);
    await tap(tester, 'Books');
    expect(notice, findsNothing);
    expect(find.text('Nothing left to review'), findsOne);
  });

  testPhone('a question stays when others come before it', (tester) async {
    final ledger = withQuestions([(Day(2030, 11, 4), 'Alder'), (Day(2030, 11, 9), 'Birch')]);
    final desk = LedgerDesk(ledger), birch = ledger.entries.whereType<Transaction>().last;
    expect(birch.payee, 'Birch');
    final filed = await desk.change(FileUnder([birch.id!], 'Expenses:Books'));
    await open(tester, ledger, link: desk);
    expect(find.text('1 left'), findsOne);
    await desk.change(TakeBack(filed.undo!));
    await tester.pumpAndSettle();
    expect(find.text('2 left'), findsOne);
    expect(find.text('What was “Alder” for?'), findsOne);
  });

  testPhone('a transaction that may be the same as another leads to its question', (tester) async {
    final ledger = demo();
    final app = await pumpPhone(tester, ledger);
    final dinner = ledger.entries.whereType<Transaction>().firstWhere(
      (t) => t.payee == 'Dinner' || t.narration == 'Dinner',
    );
    app.places.open(TransactionsPlace(entryId: dinner.id));
    await tester.pumpAndSettle();
    await tap(tester, 'Answer in Review');
    expect(find.text('Which one is the “Dinner” you entered?'), findsOne);
  });

  testPhone('everything a finger touches is large enough, and has a name', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, demo());
    for (var i = 0; i < 8; i++) {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await tap(tester, 'Later');
    }
    await tap(tester, labelled(RegExp('^KITE CAFE SINGAPORE, 4 times')));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await tap(tester, 'Groceries');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await tap(tester, '8 left');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });

  testPhone('nothing is cut off with the largest text on the smallest phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final ledger = demo();
    shareAccounts(ledger, people: ['Adrian Alexander', 'Mei Lin', 'Theodore']);
    await open(tester, ledger, size: smallPhone);
    void whole() {
      expect(tester.takeException(), isNull);
      for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
        expect(text.didExceedMaxLines, isFalse, reason: text.text.toPlainText());
      }
    }

    for (var i = 0; i < 8; i++) {
      whole();
      await tap(tester, 'Later');
    }
    final kite = labelled(RegExp('^KITE CAFE SINGAPORE, 4 times'));
    await tester.scrollUntilVisible(kite, 80, scrollable: find.byType(Scrollable).last);
    await tap(tester, kite);
    whole();
    await tester.enterText(find.byType(EditableText), 'Gifts for the whole family');
    await tester.pumpAndSettle();
    whole();
    await tap(tester, 'New: Gifts for the whole family');
    whole();
    expect(find.text('Undo'), findsOne);
    await tap(tester, '8 left');
    whole();
    final row = find.text('TINDER AND THYME');
    await tester.scrollUntilVisible(row, 80, scrollable: find.byType(Scrollable).last);
    await tap(tester, row);
    await tap(tester, 'Eating out');
    whole();
    // Above the answers, and all of it on the phone.
    expect(tester.getTopLeft(find.text('Filed under Eating out')).dy, greaterThan(0));
    expect(find.text('Undo').hitTestable(), findsOne);
    await tap(tester, 'Type what it was for');
    await tester.enterText(find.byType(EditableText), 'gifts');
    await tester.pumpAndSettle();
    whole();
  });
}
