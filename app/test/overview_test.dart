import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:ledger/ledger.dart';

import 'support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  Finder said(Pattern label) => find.bySemanticsLabel(label);
  bool isFocused(WidgetTester tester, Pattern label) =>
      tester.getSemantics(said(label)).flagsCollection.isFocused == Tristate.isTrue;
  final chart = RegExp('^Net worth over 12 months');
  OverviewPlace shown(App app) => app.places.current as OverviewPlace;

  testApp('the arrow keys go through the months, and return shows one', (tester) async {
    final app = await pumpApp(tester, demo);
    expect(find.text('Net worth, 30 November'), findsOne);
    expect(tester.getSemantics(said(chart)).value, startsWith(r'November 2030, S$'));

    await press(tester, LogicalKeyboardKey.arrowLeft, 2);
    expect(find.textContaining('September 2030'), findsOne);
    expect(tester.getSemantics(said(chart)).value, startsWith(r'September 2030, S$'));
    await press(tester, LogicalKeyboardKey.enter);
    expect(shown(app).month, Month(2030, 9));
    expect(find.text('Net worth, 30 September'), findsOne);
    // In the bar at the top, and above what it cost.
    expect(find.text('September'), findsNWidgets(2));

    await tester.tap(find.text('Back to November'));
    await tester.pumpAndSettle();
    expect(shown(app).month, isNull);
    expect(find.text('Net worth, 30 November'), findsOne);
  });

  testApp('VoiceOver can go through the months too', (tester) async {
    final app = await pumpApp(tester, demo);
    final line = find.semantics.byLabel(chart);
    tester.semantics.decrease(line);
    await tester.pump();
    expect(tester.getSemantics(said(chart)).value, startsWith('October 2030, '));
    tester.semantics.tap(line);
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 10));
  });

  testApp('the pointer over the line says how much it was', (tester) async {
    await pumpApp(tester, demo);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final box = tester.getRect(said(chart));
    await mouse.moveTo(Offset(box.right - 4, box.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('November 2030'), findsOne);
    await mouse.moveTo(Offset(box.left + 4, box.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('December 2029'), findsOne);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.textContaining('December 2029'), findsNothing);
  });

  testApp('the table has the same months, and stays when one is chosen', (tester) async {
    final app = await pumpApp(tester, demo);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(shown(app).isTable, isTrue);
    await tester.tap(said(RegExp(r'^October 2030: S\$')));
    await tester.pumpAndSettle();
    expect((shown(app).month, shown(app).isTable), (Month(2030, 10), true));
    expect(find.text('Net worth, 31 October'), findsOne);
  });

  group('looking further back', () {
    late Ledger long;
    setUpAll(() => long = longLedger);
    Finder line(int months) => said(RegExp('^Net worth over $months months'));

    testApp('takes one click, and stays in the table and on another screen', (tester) async {
      final app = await pumpApp(tester, long);
      expect(line(12), findsOne);
      await tester.tap(said('Last 3 years'));
      await tester.pumpAndSettle();
      expect(line(36), findsOne);
      expect(find.textContaining('since November 2027'), findsOne);
      await tester.tap(said('All time'));
      await tester.pumpAndSettle();
      expect(line(85), findsOne);
      expect(find.textContaining('Estimated before September 2026.'), findsOne);

      app.places.show(Section.files);
      await tester.pumpAndSettle();
      app.places.show(Section.overview);
      await tester.pumpAndSettle();
      expect(line(85), findsOne);

      // A line for each year, of which one is open.
      await tester.tap(find.text('Table'));
      await tester.pumpAndSettle();
      expect(shown(app).period, const AllTime());
      expect(said(RegExp('^October 2030: ')), findsOne);
      expect(said(RegExp('^March 2028: ')), findsNothing);
      await tester.tap(said(RegExp(r'^2028: S\$.*, change \+S\$.*, show its months$')));
      await tester.pumpAndSettle();
      final march = said(RegExp('^March 2028: '));
      await tester.ensureVisible(march);
      await tester.pumpAndSettle();
      await tester.tap(march);
      await tester.pumpAndSettle();
      expect(shown(app).month, Month(2028, 3));
      expect(find.text('Net worth, 31 March 2028'), findsOne);
      expect(find.text('March 2028'), findsNWidgets(2));
      // The year above is still open, so that nothing moved.
      expect(said(RegExp('^October 2030: ')), findsOne);
      expect(said(RegExp(r'^2025: about S\$')), findsOne);
    });

    testApp('can have any months', (tester) async {
      final app = await pumpApp(tester, long);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Choose the first month'), findsNothing);

      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      // The last one can be chosen first.
      for (final label in [
        'The year before',
        'The year before',
        'August 2028',
        'The year before',
      ]) {
        await tester.tap(said(label));
        await tester.pumpAndSettle();
      }
      expect(find.text('From August 2028 to …'), findsOne);
      await tester.tap(said('March 2027'));
      await tester.pumpAndSettle();
      expect(find.text('From August 2028 to …'), findsNothing);
      expect(line(18), findsOne);
      expect(find.text('Net worth, 31 August 2028'), findsOne);

      // A whole year, from what is chosen now.
      await tester.tap(find.text('Mar 2027 – Aug 2028'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All of 2028'));
      await tester.pumpAndSettle();
      expect(shown(app).period, Between(Month(2028, 1), Month(2028, 12)));
      expect(find.textContaining('since December 2027'), findsOne);

      await tester.tap(find.text('Back to November'));
      await tester.pumpAndSettle();
      expect(line(12), findsOne);
      expect(shown(app).month, isNull);
    });

    testApp('Escape still closes the choice in a year without the same month', (tester) async {
      final place = OverviewPlace(period: Between(Month(2027, 3), Month(2028, 8)));
      await pumpApp(tester, long, place: place);
      await tester.tap(find.text('Mar 2027 – Aug 2028'));
      await tester.pumpAndSettle();
      // The ledger starts in November 2023.
      for (var i = 0; i < 5; i++) {
        await tester.tap(said('The year before'));
        await tester.pumpAndSettle();
      }
      expect(isFocused(tester, 'November 2023'), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Choose the first month'), findsNothing);
    });

    testApp('goes to the ends and a year at a time with the keyboard', (tester) async {
      await pumpApp(tester, long, place: const OverviewPlace(period: AllTime()));
      String value() => tester.getSemantics(line(85)).value;
      await press(tester, LogicalKeyboardKey.home);
      expect(value(), startsWith(r'November 2023, about S$'));
      await press(tester, LogicalKeyboardKey.end);
      expect(value(), startsWith(r'November 2030, S$'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await press(tester, LogicalKeyboardKey.arrowLeft, 2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      expect(value(), startsWith('November 2028, '));
    });

    testApp('fits every window', (tester) async {
      for (final width in [Sizes.leastWidth, 1200.0, Sizes.windowWidth, 2200.0]) {
        for (final isTable in [false, true]) {
          final place = OverviewPlace(
            period: Between(Month(2027, 9), Month(2028, 11)),
            isTable: isTable,
          );
          await pumpApp(tester, long, place: place, size: Size(width, Sizes.leastHeight));
          await tester.tap(find.textContaining('Sep 2027'));
          await tester.pumpAndSettle();
          expect(find.text('Choose the first month'), findsOne);
          expect(tester.takeException(), isNull);
        }
      }
    });
  });

  testApp('a ledger of a year or less has nothing to choose', (tester) async {
    final ledger = demoLedger(Demo(months: 6));
    addTearDown(ledger.close);
    await pumpApp(tester, ledger);
    expect(find.text('Table'), findsOne);
    expect(find.text('Custom'), findsNothing);
  });

  testApp('it has the total of each kind of account, which opens the first of them', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    shareAccounts(ledger);
    final july = OverviewPlace(whose: const OnePerson('Adrian'), month: Month(2030, 7));
    final app = await pumpApp(tester, ledger, place: july);
    expect(find.text('DBS •••• 2225'), findsNothing);
    await tester.tap(said(RegExp(r'^Cash, S\$[\d,.]+, \d accounts, [+−]S\$[\d,.]+ since June$')));
    await tester.pumpAndSettle();
    final AccountsPlace(:account, :whose, :month) = app.places.current as AccountsPlace;
    expect((account, whose, month), ('Assets:DBS:2225', july.whose, july.month));

    app.places.open(const OverviewPlace());
    await tester.pumpAndSettle();
    expect(find.textContaining('4 of them need a look'), findsOne);
    await tester.tap(find.text('See all accounts'));
    await tester.pumpAndSettle();
    expect((app.places.current as AccountsPlace).account, isNull);
  });

  testApp('what needs a look leads to the first account that does', (tester) async {
    final app = await pumpApp(tester, demo);
    await tester.tap(find.textContaining('4 of them need a look'));
    await tester.pumpAndSettle();
    expect((app.places.current as AccountsPlace).account, 'Assets:Cash');
  });

  testApp('what leads somewhere has a sign at its end, without the pointer', (tester) async {
    await pumpApp(tester, demo);
    for (final label in [
      RegExp(r'^Net worth: S\$'),
      RegExp(r'^Up S\$.* since October$'),
      RegExp(r'^Cash, S\$'),
      'See all accounts',
      RegExp(r'^Came in: S\$'),
      RegExp(r'^Eating out: S\$'),
      RegExp('Accept it in Review'),
      RegExp('questions to review'),
    ]) {
      final sign = find.descendant(of: said(label), matching: find.byType(PressSign));
      expect(sign, findsOne, reason: '$label');
      expect(tester.widget<PressSign>(sign).glyph, Glyph.forward, reason: '$label');
    }
  });

  testApp('every number leads to what it is made of', (tester) async {
    final app = await pumpApp(tester, demo);
    Future<Place> open(Pattern label) async {
      await tester.ensureVisible(said(label));
      await tester.pumpAndSettle();
      await tester.tap(said(label));
      await tester.pumpAndSettle();
      final place = app.places.current;
      app.places.back();
      await tester.pumpAndSettle();
      return place;
    }

    Matcher shows({String? account, String? category, Month? month, bool isUnsorted = false}) =>
        isA<TransactionsPlace>()
            .having((p) => p.filter.account, 'account', account)
            .having((p) => p.filter.category, 'category', category)
            .having((p) => p.filter.period, 'period', month?.only)
            .having((p) => p.filter.isUnsorted, 'isUnsorted', isUnsorted);

    final november = Month(2030, 11);
    expect(await open(RegExp(r'^Up S\$.* since October$')), shows(month: november));
    await tester.tap(find.text('2 things not counted'));
    await tester.pumpAndSettle();
    expect(
      await open(RegExp('^Not counted: Citi card')),
      isA<AccountsPlace>().having((p) => p.account, 'account', 'Liabilities:Citi:Card:7731'),
    );
    expect(
      await open(RegExp(r'^Eating out: S\$')),
      shows(category: 'Expenses:Eating-Out', month: november),
    );
    expect(
      await open(RegExp(r'^Not sorted yet: S\$')),
      shows(category: 'Expenses:To-Review', month: november),
    );
    expect(await open(RegExp('questions to review')), isA<ReviewPlace>());

    // What came in and what was kept are in the reports of that month.
    Matcher reports(ReportKind kind) => isA<ReportsPlace>()
        .having((p) => p.kind, 'kind', kind)
        .having((p) => p.month, 'month', november);
    expect(await open(RegExp(r'^Net worth: S\$')), reports(ReportKind.assets));
    expect(await open(RegExp(r'^Came in: S\$')), reports(ReportKind.income));
    expect(find.textContaining('*'), findsNothing);
    expect(await open(RegExp(r'^Went out: S\$')), shows(category: 'Expenses', month: november));
    expect(await open(RegExp(r'^Kept: S\$')), reports(ReportKind.cash));
  });

  testApp('the arrows beside the title go from month to month, and widen the chart', (
    tester,
  ) async {
    final app = await pumpApp(tester, longLedger);
    Finder step(String to) => said('$to month');
    Future<void> tap(String to) async {
      await tester.tap(step(to));
      await tester.pumpAndSettle();
    }

    expect(tester.getSemantics(step('Later')), isSemantics(isEnabled: false));
    await tap('Earlier');
    expect(find.text('Net worth, 31 October'), findsOne);
    // The spending is about the same month.
    expect(find.text('October'), findsNWidgets(2));
    expect(find.text('The last month that most of your files cover'), findsNothing);
    for (var i = 0; i < 11; i++) {
      await tap('Earlier');
    }
    final OverviewPlace(:month, :period) = app.places.current as OverviewPlace;
    expect((month, period), (Month(2029, 11), const LastYears(3)));
    expect(find.text('Net worth, 30 November 2029'), findsOne);
    await tap('Later');
    expect(find.text('Net worth, 31 December 2029'), findsOne);
    await tester.tap(find.text('Back to November'));
    await tester.pumpAndSettle();
    expect(find.text('Net worth, 30 November'), findsOne);
    expect(find.text('The last month that most of your files cover'), findsOne);
    // None of it was a step to go back from.
    expect(app.places.canGoBack, isFalse);
  });

  testApp('a balance that no file has can be given there', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    await pumpApp(tester, ledger);
    final need = find.textContaining('What is owed on Citi card');
    await tester.tap(need);
    await tester.pumpAndSettle();
    expect(isFocused(tester, 'Amount in SGD'), isTrue);

    await press(tester, LogicalKeyboardKey.escape);
    expect(said('Amount in SGD'), findsNothing);
    // Back on what opened it.
    await press(tester, LogicalKeyboardKey.enter);
    tester.testTextInput.enterText('lots');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Write the amount like 1,234.50.'), findsOne);
    tester.testTextInput.enterText('250.00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(need, findsNothing);
    expect(find.textContaining('balance not known'), findsNothing);
    expect(find.textContaining(r'counts from S$250.00'), findsOne);
    await tester.pump(const Duration(seconds: 30));
  });

  testApp('what is missing is said once, and what else on demand', (tester) async {
    final app = await pumpApp(tester, demo);
    final need = find.textContaining('UOB card •••• 4417 doesn’t add up');
    await tester.tap(need);
    await tester.pumpAndSettle();
    final file = (app.places.current as FilesPlace).fileId;
    app.places.back();
    await tester.pumpAndSettle();
    final missing = said(r'Not counted: −S$1,173.00, missing in UOB card •••• 4417');
    expect(missing, findsNothing);
    await tester.tap(find.text('2 things not counted'));
    await tester.pumpAndSettle();
    await tester.tap(missing);
    await tester.pumpAndSettle();
    expect((app.places.current as FilesPlace).fileId, file);
  });

  testApp('an account can have two gaps, and each leads to its own file', (tester) async {
    StatedBalance held(int month, String amount) =>
        StatedBalance(Day(2030, month, 1), Decimal.parse(amount));
    StatementFile file(int month, String before, String after) => StatementFile(
      name: 'kestrel-$month.csv',
      bytes: Uint8List.fromList([month]),
      format: 'test',
      statements: [
        Statement(
          account: const BankAccount(
            bank: 'Kestrel',
            number: '700001234',
            ledgerAccount: 'Assets:Kestrel',
          ),
          currency: 'SGD',
          proof: Proof.doesNotAddUp,
          stated: [held(month, before), held(month + 1, after)],
          rows: [
            StatementRow(
              line: 2,
              day: Day(2030, month, 9),
              amount: Decimal.parse('-10.00'),
              text: 'SHOP',
            ),
          ],
        ),
      ],
    );
    final ledger = Ledger.inMemory()
      ..importStatements([file(9, '100.00', '80.00'), file(11, '80.00', '50.00')]);
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger);
    final gaps = find.text('Kestrel •••• 1234 doesn’t add up');
    expect(gaps, findsNWidgets(2));
    final opened = <Place>{};
    for (var i = 0; i < 2; i++) {
      await tester.tap(gaps.at(i));
      await tester.pumpAndSettle();
      opened.add(app.places.current);
      app.places.back();
      await tester.pumpAndSettle();
    }
    expect(opened, hasLength(2));
  });

  testApp('a large sum that was spent is seen whole', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    Posting posting(String account, int number) =>
        Posting(account, number: Decimal.parse('$number'), currency: 'SGD');
    ledger.enter(
      'Added',
      Transaction(
        Head(Day(2030, 11, 20)),
        flag: '*',
        payee: 'Yacht',
        postings: [posting('Expenses:Yacht', 88888888), posting('Assets:Cash', -88888888)],
      ),
    );
    await pumpApp(tester, ledger);
    final amount = tester.renderObject<RenderBox>(
      find.descendant(of: find.text('88,888,888'), matching: find.byType(RichText)),
    );
    expect(amount.size.width, greaterThanOrEqualTo(amount.getMaxIntrinsicWidth(double.infinity)));
  });

  testApp('the spending says what isn’t in it', (tester) async {
    Posting baht(String account, int number) =>
        Posting(account, number: Decimal.parse('$number'), currency: 'THB');
    final ledger = demoLedger();
    addTearDown(ledger.close);
    ledger.enter(
      'Added',
      Transaction(
        Head(Day(2030, 11, 20)),
        flag: '*',
        payee: 'Night market',
        postings: [baht('Expenses:Travel', 500), baht('Assets:Cash', -500)],
      ),
    );
    await pumpApp(tester, ledger);
    expect(find.textContaining('Without ฿500.00, which no rate is known for.'), findsOne);
    // The fee of the sale in the demo is known.
    expect(find.textContaining('trade'), findsNothing);
  });

  testApp('it fits every window, with very long names too', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final now = LedgerNow(ledger);
    for (final (i, state) in ledger.bankAccounts.indexed) {
      RenameAccount(state.name, 'Number ${i + 1} ${'of all the accounts ' * 6}').make(now, (_) {});
    }
    for (final width in [Sizes.leastWidth, 1200.0, 1280.0, Sizes.windowWidth, 2200.0]) {
      for (final isTable in [false, true]) {
        await pumpApp(
          tester,
          ledger,
          place: OverviewPlace(isTable: isTable),
          size: Size(width, Sizes.leastHeight),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testApp('the month starts beside the accounts', (tester) async {
    await pumpApp(tester, demo);
    // Below the ones in the bar and in the sidebar.
    double topOf(String text) => tester.getTopLeft(find.text(text).last).dy;
    double topOfMonth() => topOf('November');
    expect(topOfMonth(), topOf('Accounts'));
    await pumpApp(tester, longLedger, place: const OverviewPlace(period: AllTime()));
    expect(topOfMonth(), moreOrLessEquals(topOf('Accounts'), epsilon: 1));
  });
}
