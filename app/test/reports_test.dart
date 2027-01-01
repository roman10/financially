import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, Posting;
import 'package:pursefolk/src/reports/report_bars.dart';
import 'package:pursefolk/src/reports/report_chart.dart';

import '../tool/scenes/reports.dart' show companyLedger, homeLedger, travel;
import 'support.dart';

const ReportLine rent = (kind: ReportLineKind.wentOut, key: 'Expenses:Rent');

void main() {
  // Long enough for a year before.
  late Ledger demo;
  setUpAll(() {
    demo = demoLedger(Demo(months: 28));
    shareAccounts(demo);
  });
  tearDownAll(() => demo.close());

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  ReportsPlace shown(App app) => app.places.current as ReportsPlace;
  Finder said(Pattern label) => find.bySemanticsLabel(label);

  testApp('the arrow keys and return choose a month, and Escape lets go of it', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    expect(find.textContaining('You kept S'), findsOne);
    final chart = said('Cash flow by month');
    expect(tester.getSemantics(chart).value, startsWith('All of it, Dec 2029'));
    await press(tester, LogicalKeyboardKey.arrowLeft, 2);
    expect(tester.getSemantics(chart).value, startsWith('October 2030, Came in S'));
    await press(tester, LogicalKeyboardKey.enter);
    expect(shown(app).month, Month(2030, 10));
    expect(find.textContaining(' in October 2030'), findsOne);
    await press(tester, LogicalKeyboardKey.escape);
    expect(shown(app).month, isNull);
  });

  testApp('a company has a balance sheet, and its words everywhere', (tester) async {
    final ledger = companyLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const ReportsPlace(kind: ReportKind.assets));
    for (final text in ['Balance sheet', 'Assets', 'Liabilities', 'Net assets', 'Profit']) {
      expect(find.text(text), findsAtLeast(1), reason: text);
    }
    expect(said(RegExp(r'^Total assets, S\$')), findsOne);
    expect(said(RegExp(r'^Total liabilities, S\$')), findsOne);
    expect(find.textContaining('et worth'), findsNothing);
    expect(find.text('Kept'), findsNothing);
    app.places.replace(const ReportsPlace(kind: ReportKind.income));
    await tester.pumpAndSettle();
    expect(said(RegExp(r'^Total income, S\$')), findsOne);
    expect(said(RegExp(r'^Total costs, S\$')), findsOne);
    app.places.replace(const ReportsPlace());
    await tester.pumpAndSettle();
    for (final text in ['The owner', 'Put in by owner', 'Loan from owner', 'At the end']) {
      expect(find.text(text), findsAtLeast(1), reason: text);
    }
    app.places.open(const OverviewPlace());
    await tester.pumpAndSettle();
    expect(find.textContaining('Net assets, '), findsOne);
    expect(find.textContaining('et worth'), findsNothing);
    expect(find.text('Kept'), findsNothing);
  });

  testApp('VoiceOver can go through the months too', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    final chart = find.semantics.byLabel('Cash flow by month');
    tester.semantics.decrease(chart);
    await tester.pumpAndSettle();
    tester.semantics.tap(chart);
    await tester.pumpAndSettle();
    expect(shown(app).month, isNotNull);
  });

  testApp('a click on a bar chooses its month, and another click lets go', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    // The bar is right above the name of its month.
    final bar = tester.getCenter(find.text('Mar')) - const Offset(4, 40);
    await tester.tapAt(bar);
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 3));
    await tester.tapAt(bar);
    await tester.pumpAndSettle();
    expect(shown(app).month, isNull);
  });

  testApp('what stands out opens its amount, down to the line of the bank', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    await tap(tester, find.textContaining('Travel in May 2030: '));
    expect(shown(app).cell, travel);
    expect(find.textContaining('Ryokan Matsu'), findsNWidgets(2));
    await tap(tester, find.textContaining('Ryokan Umi').first);
    expect(shown(app).entryId, isNotNull);
    expect(find.textContaining('Ryokan Umi'), findsNWidgets(2));
    await tap(tester, find.text('Open'));
    expect(app.places.current, isA<FilesPlace>());

    app.places.back();
    await tester.pumpAndSettle();
    expect(shown(app).cell, travel);
    await tap(tester, find.text('Show in Transactions'));
    final filter = (app.places.current as TransactionsPlace).filter;
    expect((filter.category, filter.period), ('Expenses:Travel', travel.month.only));
  });

  testApp('the table can be walked through with the keyboard', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    await tap(tester, said(RegExp('^Rent in December 2029')));
    expect(shown(app).cell?.month, Month(2029, 12));
    await press(tester, LogicalKeyboardKey.escape);
    expect(shown(app).cell, isNull);
    // All of a line opens in its place, and leads on from there.
    await tap(tester, said('Rent, partly proposed'));
    expect(shown(app).cell, (line: rent, month: null));
    expect(
      find.textContaining(
        RegExp(r'^Rent, Dec 2029 – Nov 2030: S\$[\d,.]+, about S\$2,400 a month$'),
      ),
      findsOne,
    );
    await tap(tester, find.text('Show in Transactions'));
    final place = app.places.current as TransactionsPlace;
    expect(place.filter.category, 'Expenses:Rent');
    expect(place.filter.period, MonthRange(Month(2029, 12), Month(2030, 11)));
    // The list has what is only proposed, too, so it adds up to the line.
    expect(place.filter.isAsInReport, isTrue);
  });

  testApp('a kind of account opens what is in it', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace(kind: ReportKind.assets));
    expect(find.text('What changed it'), findsOne);
    await tap(tester, said(RegExp('^Cash in November 2030')));
    expect(find.textContaining('Cash on 30 Nov 2030: '), findsOne);
    await tap(tester, said(RegExp('^OCBC •••• 2333, ')));
    expect((app.places.current as AccountsPlace).account, 'Assets:OCBC:2333');
  });

  testApp('the reports, the months and the person are chosen at the top', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    await tap(tester, said(RegExp('^Income, ')));
    expect(find.textContaining(RegExp(r'^S\$[\d,]+ came in$')), findsOne);
    await tap(tester, find.text('Year'));
    expect(find.text('2030 so far'), findsOne);
    await tap(tester, said('Earlier'));
    expect((shown(app).back, shown(app).kind), (1, ReportKind.income));
    expect(find.text('2029'), findsOne);
    await tap(tester, said('Later'));
    await tap(tester, find.text('Mei'));
    expect(shown(app).whose, const OnePerson('Mei'));
    await tap(tester, said(RegExp('^Net worth, S')));
    expect(find.text('Change since 30 Nov 2028'), findsNothing);
    expect(find.textContaining('Change since '), findsOne);
    expect(find.textContaining('Mei has S'), findsOne);
  });

  testApp('while a month is chosen, everything at the top is about it', (tester) async {
    final app = await pumpApp(tester, demo, place: ReportsPlace(month: Month(2029, 12)));
    expect(find.text('December 2029'), findsOne);
    expect(find.text('Dec 2029 – Nov 2030'), findsNothing);
    final one = tester.getSemantics(said(RegExp('^Income, '))).label;
    // Across the end of these months, and back.
    await tap(tester, said('Earlier month'));
    expect((shown(app).back, shown(app).month), (1, Month(2029, 11)));
    expect(find.text('November 2029'), findsOne);
    await tap(tester, said('Later month'));
    expect((shown(app).back, shown(app).month), (0, Month(2029, 12)));
    await tap(tester, find.text('All months'));
    expect(find.text('Dec 2029 – Nov 2030'), findsOne);
    expect(tester.getSemantics(said(RegExp('^Income, '))).label, isNot(one));

    for (final (span, month) in [
      (ReportSpan.three, Month(2030, 9)),
      (ReportSpan.year, Month(2030, 1)),
    ]) {
      app.places.replace(ReportsPlace(span: span, month: month));
      await tester.pumpAndSettle();
      await tap(tester, said('Earlier month'));
      expect(find.text((month + -1).full), findsOne);
      await tap(tester, said('Later month'));
      expect((shown(app).back, shown(app).month), (0, month));
    }

    app.places.replace(ReportsPlace(month: Month(2030, 11)));
    await tester.pumpAndSettle();
    await tester.tap(said('Later month'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 11));
  });

  testApp('what isn’t sorted opens all of it', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    await tap(tester, find.textContaining(RegExp(r'^S\$[\d,]+ isn’t sorted yet$')));
    expect(shown(app).cell, (
      line: const (kind: ReportLineKind.wentOut, key: 'Expenses:To-Review'),
      month: null,
    ));
    expect(find.textContaining('Not sorted yet, Dec 2029 – Nov 2030: '), findsOne);
  });

  testApp('how whole it is takes one line, which opens to the rest', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    expect(find.textContaining('*'), findsNothing);
    expect(find.textContaining('has no file for'), findsNothing);
    await tap(tester, find.textContaining(RegExp('is only proposed, and .* a file')));
    expect(find.textContaining('has no file for'), findsWidgets);
    await tap(tester, find.textContaining('Accept it in Review'));
    expect(app.places.current, isA<ReviewPlace>());
  });

  testApp('what a chart draws can be seen without its text', (tester) async {
    for (final (tones, papers) in [
      (Tones.light, [Tones.light.paper, Tones.light.chosen]),
      (Tones.dark, [Tones.dark.paper, Tones.dark.chosen]),
    ]) {
      for (final fill in Fill.values) {
        for (final paper in papers) {
          final [a, b] = [colorOf(fill, tones).computeLuminance(), paper.computeLuminance()]
            ..sort();
          expect((b + 0.05) / (a + 0.05), greaterThanOrEqualTo(3), reason: '$fill');
        }
      }
    }
  });

  testApp('the year before is beside it, if there is one', (tester) async {
    final app = await pumpApp(tester, demo, place: const ReportsPlace());
    await tap(tester, said('Year before'));
    expect(shown(app).isCompared, isTrue);
    expect(find.textContaining(' than a year before.'), findsOne);

    final short = demoLedger();
    addTearDown(short.close);
    final other = await pumpApp(tester, short, place: const ReportsPlace());
    await tester.tap(said(RegExp('Year before')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(shown(other).isCompared, isFalse);
  });

  for (final width in [Sizes.leastWidth, Sizes.windowWidth, 1900.0]) {
    testApp('every number is whole at a width of $width', (tester) async {
      for (final kind in ReportKind.values) {
        for (final span in ReportSpan.values) {
          final app = await pumpApp(
            tester,
            demo,
            place: ReportsPlace(kind: kind, span: span, isCompared: true),
            size: Size(width, Sizes.leastHeight),
          );
          expect(tester.takeException(), isNull);
          expect(shown(app).kind, kind);
          for (final element in find.byType(RichText).evaluate()) {
            final text = element.widget as RichText, words = text.text.toPlainText();
            if (!RegExp(r'^[+−]?[\d,.]+[KM]?$').hasMatch(words)) continue;
            final box = element.renderObject! as RenderParagraph;
            expect(
              box.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(box.size.width + 0.5),
              reason: '$words of $kind in $span',
            );
          }
        }
      }
    });
  }

  testApp('sums of hundreds of millions are whole or short, and never cut off', (tester) async {
    final rich = Ledger.inMemory();
    addTearDown(rich.close);
    void book(Day day, Map<String, String> amounts) => rich.enter(
      'A',
      Transaction(
        Head(day),
        payee: 'A',
        postings: [
          for (final MapEntry(key: account, value: amount) in amounts.entries)
            Posting(account, number: Decimal.parse(amount), currency: 'SGD'),
        ],
      ),
    );
    for (var month = 1; month <= 11; month++) {
      book(Day(2030, month, 3), {'Income:Salary': '-15000000', 'Assets:Cash': '15000000'});
      book(Day(2030, month, 4), {'Expenses:Food': '11234567', 'Assets:Cash': '-11234567'});
    }
    for (final width in [Sizes.leastWidth, Sizes.windowWidth]) {
      for (final (kind, label) in [
        (ReportKind.cash, 'Food, total 123,580,237'),
        (ReportKind.income, 'Salary, total 165,000,000'),
        (ReportKind.assets, 'Cash, change +41,419,763'),
      ]) {
        await pumpApp(
          tester,
          rich,
          place: ReportsPlace(kind: kind),
          size: Size(width, Sizes.windowHeight),
        );
        final total = find.descendant(of: said(label), matching: find.byType(RichText));
        final box = tester.renderObject<RenderParagraph>(total);
        expect(
          box.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(box.size.width + 0.5),
          reason: '$label at $width',
        );
      }
    }
  });

  testApp('CPF and a home have their own lines, and an overspent month says so', (tester) async {
    final home = homeLedger();
    addTearDown(home.close);
    await pumpApp(tester, home, place: ReportsPlace(month: Month(2030, 6)));
    expect(find.text(r'June 2030 cost S$4,000 more than came in'), findsOne);
    expect(find.text('More than came in'), findsOne);
    expect(said(RegExp(r'^Came in S\$14,000, went out S\$18,000, kept −S\$4,000$')), findsOne);

    await tap(tester, find.text('All months'));
    expect(find.textContaining(' went to CPF.'), findsOne);
    await tap(tester, said(RegExp('^Income, ')));
    expect(find.text('CPF contributions'), findsOne);
    await tap(tester, said(RegExp('^Net worth, S')));
    for (final name in ['Property', 'Retirement', 'Loans', 'What you owe']) {
      expect(find.text(name), findsOne);
    }
    expect(find.text('Not explained'), findsNothing);
  });
}
