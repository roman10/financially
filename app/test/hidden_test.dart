import 'package:flutter/widgets.dart' show EditableText, Scrollable, ScrollableState, Size;
import 'package:pursefolk/src/entry/entry_line.dart';
import 'package:pursefolk/src/files/pages_view.dart';
import 'package:pursefolk/src/files/table_view.dart';
import 'package:pursefolk/src/transactions/transaction_list.dart';

import 'files_support.dart';
import 'hidden_support.dart';
import 'phone/phone_support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  Finder eye(String label) => find.byWidgetPredicate((it) => it is Pressable && it.label == label);

  /// The first file of a [kind], such as `PDF`.
  Future<String> fileOf(App app, String kind) async =>
      (await app.ledger.ask(const FilesQuery())).firstWhere((it) => it.kind == kind).id;

  /// Shows each of [places], hides its amounts and shows them again.
  Future<void> sweep(WidgetTester tester, App app, Safety safety, List<Place> places) async {
    final left = <String>{};
    for (final place in places) {
      app.places.reset(place);
      await pumpPages(tester);
      final before = wordsOn(tester);
      expect(amountsIn(before), isNotEmpty, reason: 'There is nothing to hide in $place');

      safety.hidesAmounts = true;
      await pumpPages(tester);
      left.addAll(amountsIn(wordsOn(tester)));

      safety.hidesAmounts = false;
      await pumpPages(tester);
      expect(wordsOn(tester), before, reason: '$place');
    }
    expect(left, isEmpty);
  }

  testApp('no amount is left on any screen while they are hidden, and all come back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics(), safety = Safety.passing();
    final app = await pumpApp(tester, demo, safety: safety);
    final entry = (await app.ledger.ask(
      TransactionsQuery(const TransactionFilter(search: 'converted'), today: app.today),
    )).rows.first;
    final places = <Place>[
      const OverviewPlace(),
      const OverviewPlace(period: AllTime(), isTable: true),
      const AccountsPlace(),
      const AccountsPlace(account: 'Liabilities:UOB:Card:4417'),
      for (final kind in ReportKind.values) ReportsPlace(kind: kind),
      const ReportsPlace(isCompared: true),
      const TransactionsPlace(),
      // The bank wrote an amount into its name.
      TransactionsPlace(entryId: entry.entryId),
      const InvestmentsPlace(),
      const PricesPlace(),
      const FilesPlace(),
      FilesPlace(fileId: await fileOf(app, 'CSV')),
      FilesPlace(fileId: await fileOf(app, 'PDF')),
      const ReviewPlace(),
    ];
    await sweep(tester, app, safety, places);
    semantics.dispose();
  });

  testPhone('nor on any page of a phone', (tester) async {
    final semantics = tester.ensureSemantics(), safety = Safety.passing();
    final app = await pumpPhone(tester, demo, safety: safety);
    final entry = (await app.ledger.ask(
      TransactionsQuery(const TransactionFilter(search: 'converted'), today: app.today),
    )).rows.first;
    await sweep(tester, app, safety, [
      const OverviewPlace(),
      const OverviewPlace(isTable: true),
      const AccountsPlace(),
      const AccountsPlace(account: 'Liabilities:UOB:Card:4417'),
      for (final kind in ReportKind.values) ReportsPlace(kind: kind),
      const ReportsPlace(
        cell: (line: (kind: ReportLineKind.wentOut, key: 'Expenses:Rent'), month: null),
      ),
      const TransactionsPlace(),
      TransactionsPlace(entryId: entry.entryId),
      const ReviewPlace(),
      FilesPlace(fileId: await fileOf(app, 'CSV')),
    ]);
    semantics.dispose();
  });

  testApp('one press hides them, and one shows them', (tester) async {
    final safety = Safety.passing(), app = await pumpApp(tester, demo, safety: safety);
    await tester.tap(eye('Hide amounts'));
    await tester.pumpAndSettle();
    expect(safety.hidesAmounts, isTrue);
    expect(find.text('••••'), findsWidgets);
    await tester.tap(eye('Show amounts'));
    await tester.pumpAndSettle();
    expect(find.text('••••'), findsNothing);

    // The menu and its keys do it on every screen.
    app.places.show(Section.transactions);
    await tester.pumpAndSettle();
    expect(
      menus(tester)['Hide Amounts']!.keys!.debugDescribeKeys(),
      CommandKey.amounts.debugDescribeKeys(),
    );
    await pressKeys(tester, CommandKey.amounts);
    expect(safety.hidesAmounts, isTrue);
    menus(tester)['Show Amounts']!.act!();
    await tester.pumpAndSettle();
    expect(safety.hidesAmounts, isFalse);
  });

  testApp('every screen with amounts has it once, at the same place', (tester) async {
    final own = demoLedger();
    addTearDown(own.close);
    // With people, a bar has the most in it.
    shareAccounts(own);
    final safety = Safety.passing();
    final app = await pumpApp(
      tester,
      own,
      safety: safety,
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    final where = tester.getRect(eye('Hide amounts'));
    for (final place in <Place>[
      const OverviewPlace(),
      const AccountsPlace(),
      for (final kind in ReportKind.values) ReportsPlace(kind: kind, isCompared: true),
      const TransactionsPlace(),
      const InvestmentsPlace(),
      const PricesPlace(),
      const FilesPlace(),
      const ReviewPlace(),
      const ReviewPlace.everywhere(),
    ]) {
      app.places.reset(place);
      await pumpPages(tester);
      expect(tester.takeException(), isNull, reason: '$place');
      expect(tester.getRect(eye('Hide amounts')), where, reason: '$place');
      await tester.tap(eye('Hide amounts'));
      await pumpPages(tester);
      expect(safety.hidesAmounts, isTrue, reason: '$place');
      expect(tester.getRect(eye('Show amounts')), where, reason: '$place');
      await tester.tap(eye('Show amounts'));
      await pumpPages(tester);
    }

    // There is nothing to hide here.
    for (final place in const <Place>[OwnersPlace(), DevicesPlace()]) {
      app.places.reset(place);
      await pumpPages(tester);
      expect(eye('Hide amounts'), findsNothing, reason: '$place');
    }
  });

  testPhone('every tab of a phone has it, with room for a finger', (tester) async {
    final safety = Safety.passing();
    final app = await pumpPhone(tester, demo, safety: safety, size: smallPhone);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final place in const [
      OverviewPlace(),
      AccountsPlace(),
      ReportsPlace(),
      TransactionsPlace(),
    ]) {
      app.places.reset(place);
      await tester.pumpAndSettle();
      expect(tester.getSize(eye('Hide amounts')), const Size.square(44));
      await tester.tap(eye('Hide amounts'));
      await tester.pumpAndSettle();
      await tester.tap(eye('Show amounts'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testApp('nothing is scrolled or typed anew', (tester) async {
    final safety = Safety.passing();
    await pumpApp(tester, demo, safety: safety, place: const TransactionsPlace(isAdding: true));
    final line = find.descendant(of: find.byType(EntryLine), matching: find.byType(EditableText));
    await tester.enterText(line, '4.50 kopi cash');
    await tester.pumpAndSettle();
    final list = find
        .descendant(of: find.byType(TransactionListView), matching: find.byType(Scrollable))
        .first;
    tester.state<ScrollableState>(list).position.jumpTo(400);
    await tester.pumpAndSettle();
    safety.hidesAmounts = true;
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(list).position.pixels, 400);
    // They see what they type, and what comes of it.
    expect(tester.widget<EditableText>(line).controller.text, '4.50 kopi cash');
    expect(find.textContaining(r'S$4.50'), findsOneWidget);
  });

  testApp('a file is covered until somebody wants to see it', (tester) async {
    final safety = Safety.passing()..hidesAmounts = true;
    final app = await pumpApp(tester, demo, safety: safety);
    for (final (kind, view) in [('PDF', PagesView), ('CSV', LinesView)]) {
      app.places.reset(FilesPlace(fileId: await fileOf(app, kind)));
      await pumpPages(tester);
      expect(find.byType(view), findsNothing);
      await tester.tap(find.text('Show this file'));
      await pumpPages(tester);
      expect(find.byType(view), findsOneWidget);
      // Only that. The rows beside it are still hidden, and so is every other file.
      expect(safety.hidesAmounts, isTrue);
      expect(find.textContaining('••••'), findsWidgets);
    }
    app.places.reset(FilesPlace(fileId: await fileOf(app, 'PDF')));
    await pumpPages(tester);
    expect(find.byType(PagesView), findsNothing);
  });

  testApp('what a change says is hidden, and the ledger has all of it', (tester) async {
    final ledger = Ledger.inMemory(), safety = Safety.passing()..hidesAmounts = true;
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, safety: safety);
    final typed = await app.ledger.ask(UnderstandQuery('4.50 kopi', today: app.today));
    await app.ledger.change(AddEntry(typed.entry!));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'S$••••'), findsWidgets);
    expect(find.textContaining('4.50'), findsNothing);
    final undo = menus(tester).keys.singleWhere((label) => label.startsWith('Undo'));
    expect(undo, isNot(contains('4.50')));
    expect(ledger.changes.log().map((batch) => batch.label), contains(contains(r'S$4.50')));
  });
}
