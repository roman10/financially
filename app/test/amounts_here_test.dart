import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, Posting, Transaction;
import 'package:pursefolk/src/files/label_screen.dart';
import 'package:pursefolk/src/review/question_page.dart';
import 'package:pursefolk/src/review/review_list.dart';
import 'package:pursefolk/src/transactions/split_form.dart';

import 'files_support.dart';
import 'phone/phone_support.dart';

/// A ledger whose files were read again.
class _ReadAgain extends LedgerDesk {
  _ReadAgain(super.ledger);

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async => query is RereadQuery
      ? Reread('b', [
          FileReread(
            id: 'f',
            title: 'Kite Bank',
            name: 'kite.csv',
            isThere: false,
            addsUpNow: false,
            others: 0,
            rows: [(before: _row('-8.50'), now: _row('-85.00'))],
          ),
        ]) as T
      : super.ask(query);

  static RereadRow _row(String amount) => RereadRow(
    day: Day(2030, 3, 5),
    text: 'KITE CAFE',
    money: Money(Decimal.parse(amount), 'SGD'),
    line: 3,
  );
}

/// Amounts in one question, while all others stay hidden.
void main() {
  /// What can be read in [part], without the link itself.
  List<String> wordsIn(Finder part) => [
    for (final element in find.descendant(of: part, matching: find.byType(RichText)).evaluate())
      if (element.findAncestorWidgetOfExactType<AmountsLink>() == null)
        (element.widget as RichText).text.toPlainText(includePlaceholders: false),
    for (final element in find.descendant(of: part, matching: find.byType(Pressable)).evaluate())
      if (element.findAncestorWidgetOfExactType<AmountsLink>() == null)
        ?(element.widget as Pressable).label,
  ];

  Future<void> tapLink(WidgetTester tester, String text) async {
    final link = find.descendant(
      of: find.byType(AmountsLink),
      matching: find.textContaining(text, findRichText: true),
    );
    await tester.ensureVisible(link.first);
    await tester.pumpAndSettle();
    await tester.tap(link.first);
    await pumpPages(tester);
  }

  /// Those of [part] that are hidden. The dots before the end of an account number always are there.
  List<String> hiddenIn(Finder part) => [
    for (final text in wordsIn(part))
      if (text.contains(RegExp(r'••••(?!\s\d{4}\b)'))) text,
  ];

  /// Hides all amounts, shows those of [part], and hides them again.
  Future<void> check(WidgetTester tester, Safety safety, Finder part) async {
    expect(find.descendant(of: part, matching: find.textContaining('hidden')), findsNothing);
    expect(hiddenIn(part), isEmpty);
    safety.hidesAmounts = true;
    await pumpPages(tester);
    expect(hiddenIn(part), isNotEmpty);
    await tapLink(tester, 'Show them here');
    expect(hiddenIn(part), isEmpty);
    expect(safety.hidesAmounts, isTrue);
    await tapLink(tester, 'Hide them');
    expect(hiddenIn(part), isNotEmpty);

    // Whoever shows all and hides them again hides these too.
    await tapLink(tester, 'Show them here');
    safety.hidesAmounts = false;
    await pumpPages(tester);
    safety.hidesAmounts = true;
    await pumpPages(tester);
    expect(hiddenIn(part), isNotEmpty);
    safety.hidesAmounts = false;
    await pumpPages(tester);
  }

  for (final isOnPhone in [false, true]) {
    (isOnPhone ? testPhone : testApp)('each question of a review has its own', (tester) async {
      final ledger = demoLedger(), safety = Safety.passing();
      addTearDown(ledger.close);
      final app = isOnPhone
          ? await pumpPhone(tester, ledger, safety: safety)
          : await pumpApp(tester, ledger, safety: safety);
      final review = await app.ledger.ask(const ReviewQuery.everywhere());
      final kinds = <String>{};
      for (final asked in review.asked) {
        if (kinds.contains('${asked.runtimeType}') && !(asked is AskedFor && asked.isFee)) continue;
        kinds.add('${asked.runtimeType}');
        app.places.reset(ReviewPlace.everywhere(entryId: asked.id));
        await pumpPages(tester);
        await check(tester, safety, find.byType(QuestionPage));
      }
      expect(kinds, {'AskedAll', 'AskedFor', 'AskedWhich'});

      if (isOnPhone) return;
      final month = await app.ledger.ask(ReviewQuery(Month(2030, 11)));
      final pair = month.matched.first;
      app.places.reset(ReviewPlace(month: month.month, entryId: pair.id));
      await pumpPages(tester);
      expect(find.text('Separate them'), findsOne);
      await check(tester, safety, find.byType(QuestionPage));

      // The next question begins hidden, and so does the list beside it all along.
      safety.hidesAmounts = true;
      await pumpPages(tester);
      final list = wordsIn(find.byType(ReviewList));
      await tapLink(tester, 'Show them here');
      expect(wordsIn(find.byType(ReviewList)), list);
      final next = month.asked.firstWhere((asked) => asked is AskedWhich);
      app.places.replace(ReviewPlace(month: month.month, entryId: next.id));
      await pumpPages(tester);
      expect(find.text(next.question), findsOne);
      expect(next.question, contains('S\$••••'));
    });
  }

  for (final isOnPhone in [false, true]) {
    (isOnPhone ? testPhone : testApp)('the same question of another month begins hidden', (
      tester,
    ) async {
      final ledger = demoLedger(), safety = Safety.passing()..hidesAmounts = true;
      addTearDown(ledger.close);
      final app = isOnPhone
          ? await pumpPhone(tester, ledger, safety: safety)
          : await pumpApp(tester, ledger, safety: safety);
      final months = [
        for (final month in [Month(2030, 11), Month(2030, 10)])
          await app.ledger.ask(ReviewQuery(month)),
      ];
      final ids = [
        for (final review in months) {for (final all in review.asked.whereType<AskedAll>()) all.id},
      ];
      final id = ids.first.intersection(ids.last).first;
      app.places.reset(ReviewPlace(month: months.first.month, entryId: id));
      await pumpPages(tester);
      await tapLink(tester, 'Show them here');
      expect(hiddenIn(find.byType(QuestionPage)), isEmpty);
      app.places.replace(ReviewPlace(month: months.last.month, entryId: id));
      await pumpPages(tester);
      expect(hiddenIn(find.byType(QuestionPage)), isNotEmpty);
    });
  }

  testApp('the rows of a file beside its table', (tester) async {
    final own = Ledger.inMemory(), safety = Safety.passing();
    addTearDown(own.close);
    final file = TableFile.of(
      'kite.csv',
      utf8.encode(
        'Posted,Description,Amount\n14/03/2030,OWL BOOKS,-14.50\n'
        '20/03/2030,PAID 1250.00 BY OWL,20.00\n28/03/2030,KITE CAFE,-120.00\n',
      ),
    )!;
    await pumpApp(
      tester,
      own,
      safety: safety,
      place: FilesPlace(toLabel: file),
    );
    await tester.enterText(find.byType(EditableText).first, 'Kite');
    await pumpPages(tester);
    expect(find.text('3 rows read'), findsOne);
    await check(tester, safety, find.byType(LabelScreen));

    // The button in place of the table is for both.
    safety.hidesAmounts = true;
    await pumpPages(tester);
    await tester.tap(find.text('Show this file'));
    await pumpPages(tester);
    expect(find.text('−14.50'), findsOne);
    expect(find.text('-14.50'), findsOne);
  });

  testApp('what changed in files that were read again', (tester) async {
    final own = demoLedger(), safety = Safety.passing();
    addTearDown(own.close);
    await pumpApp(
      tester,
      own,
      link: _ReadAgain(own),
      safety: safety,
      place: const FilesPlace(isReread: true),
    );
    await pumpPages(tester);
    expect(find.text('Was −S\$8.50'), findsOne);
    await check(tester, safety, find.byType(AmountsHere));
  });

  for (final isOnPhone in [false, true]) {
    (isOnPhone ? testPhone : testApp)('the total of a split and what is left', (tester) async {
      final own = Ledger.inMemory(), safety = Safety.passing();
      addTearDown(own.close);
      own.enter(
        'Added',
        Transaction(
          Head(Day(2030, 12, 1)),
          payee: 'Market',
          postings: [
            Posting('Expenses:Groceries', number: Decimal.parse('40.00'), currency: 'SGD'),
            Posting('Assets:Cash', number: Decimal.parse('-40.00'), currency: 'SGD'),
          ],
        ),
      );
      final place = TransactionsPlace(entryId: own.entries.whereType<Transaction>().single.id);
      isOnPhone
          ? await pumpPhone(tester, own, safety: safety, place: place)
          : await pumpApp(tester, own, safety: safety, place: place);
      await tester.tap(find.text('Split it between categories'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('9.50');
      await tester.pumpAndSettle();
      expect(find.text('S\$30.50'), findsOne);
      await check(tester, safety, find.byType(SplitForm));
      expect(find.text('9.50'), findsOne, reason: 'what was typed stays');
      await tester.enterText(
        find.descendant(of: find.byType(SplitForm), matching: find.byType(EditableText)),
        '95.00',
      );
      await tester.pumpAndSettle();
      expect(find.text('The parts are more than S\$40.00.'), findsOne);
      await check(tester, safety, find.byType(SplitForm));
    });
  }
}
