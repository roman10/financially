import 'package:flutter/widgets.dart';

import 'package:pursefolk/src/reports/changed_report.dart';

import '../../tool/scenes/reports.dart' show travel;
import '../support.dart';
import 'phone_support.dart';

/// Reports on a phone.
void main() {
  late Ledger demo;
  setUpAll(() {
    demo = demoLedger(Demo(months: 28));
    shareAccounts(demo);
  });
  tearDownAll(() => demo.close());

  ReportsPlace shown(App app) => app.places.current as ReportsPlace;
  Finder said(Pattern label) => find.bySemanticsLabel(label);
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testPhone('the tab keeps the person, and a report is one tap away', (tester) async {
    final app = await pumpPhone(tester, demo, place: const AccountsPlace(whose: OnePerson('Mei')));
    await tap(tester, find.text('Reports'));
    expect(shown(app).whose, const OnePerson('Mei'));
    await tap(tester, said(RegExp('^Income, ')));
    expect(shown(app).kind, ReportKind.income);
    expect(app.places.canGoBack, isFalse);
  });

  testPhone('a finger on the chart chooses a month, and one that goes up scrolls', (tester) async {
    final app = await pumpPhone(tester, demo, place: const ReportsPlace());
    final chart = tester.getRect(said('Cash flow by month'));
    double at(int month) => chart.left + 40 + (chart.width - 40) / 12 * (month + 0.5);

    await tester.tapAt(Offset(at(2), chart.center.dy));
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 2));
    final finger = await tester.startGesture(Offset(at(2), chart.center.dy));
    for (var month = 3; month <= 8; month++) {
      await finger.moveTo(Offset(at(month), chart.center.dy));
      await tester.pump();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 8));

    await tester.dragFrom(chart.center, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 8));
    expect(tester.getRect(said('Cash flow by month')).top, lessThan(chart.top - 60));
    await tap(tester, find.text('All months'));
    expect(shown(app).month, isNull);
  });

  testPhone('a line opens its months, and then where it came from', (tester) async {
    final app = await pumpPhone(tester, demo, place: const ReportsPlace());
    // The line says it, so there is no card for it.
    expect(find.textContaining('Travel in May 2030: '), findsNothing);
    expect(find.textContaining('all of it in May 2030'), findsOne);
    await tap(tester, said(RegExp('^Travel, ')));
    expect(shown(app).cell, (line: travel.line, month: null));
    await tap(tester, find.textContaining('Ryokan Matsu'));
    expect(find.text('Where this came from'), findsOne);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shown(app).cell, isNull);
    // Where it was left.
    expect(said(RegExp('^Travel, ')).hitTestable(), findsOne);
  });

  testPhone('a line opens with the amount that was tapped, and then month by month', (
    tester,
  ) async {
    final app = await pumpPhone(tester, demo, place: const ReportsPlace());
    final rent = said(RegExp(r'^Rent, S\$28,800, 62%, about S\$2,400 a month$'));
    await tap(tester, rent);
    expect(shown(app).cell?.month, isNull);
    expect(find.text(r'S$28,800'), findsOne);
    expect(find.textContaining(r'Dec 2029 – Nov 2030, about S$2,400 a month'), findsOne);
    expect(find.text('Show in Transactions'), findsOne);

    final chart = find.semantics.byLabel('Cash flow by month');
    tester.semantics.decrease(chart);
    await tester.pumpAndSettle();
    expect(shown(app).cell?.month, Month(2030, 11));
    expect(find.text(r'S$2,400'), findsOne);
    await tap(tester, find.text('All months'));
    expect(shown(app).cell?.month, isNull);
  });

  testPhone('the lines have the largest first, with what isn’t sorted among them', (tester) async {
    await pumpPhone(tester, demo, place: const ReportsPlace(), size: const Size(390, 1900));
    final unsorted = said(
      RegExp(r'^Not sorted yet, S\$[\d,]+, \d+%, nobody has said what it was for$'),
    );
    double top(Finder what) => tester.getRect(what).top;
    expect(top(unsorted), greaterThan(top(said(RegExp('^Rent, ')))));
    expect(top(unsorted), lessThan(top(said(RegExp('^Bills, ')))));
    expect(find.textContaining('isn’t sorted yet'), findsNothing);
    // It isn't there in most months.
    expect(said(RegExp(r'^Fees, S\$\d+, Less than 1%$')), findsOne);
  });

  testPhone('the chart stays where it is, whichever month a finger is on', (tester) async {
    for (final whose in [const Everyone(), const OnePerson('Mei')]) {
      for (final kind in ReportKind.values) {
        for (final width in [390.0, 320.0]) {
          final app = await pumpPhone(
            tester,
            demo,
            place: ReportsPlace(kind: kind, whose: whose),
            size: Size(width, 1900),
          );
          final chart = said(RegExp(r' by month$')), top = tester.getRect(chart).top;
          for (final month in [2, 5, 8, 9, 11]) {
            app.places.replace(ReportsPlace(kind: kind, whose: whose, month: Month(2030, month)));
            await tester.pumpAndSettle();
            expect(tester.getRect(chart).top, top, reason: '$kind $whose $width $month');
          }
        }
      }
    }
  });

  testPhone('what stands out keeps its card unless a line says it', (tester) async {
    const place = ReportsPlace(whose: OnePerson('Mei'));
    final app = await pumpPhone(tester, demo, place: place, size: const Size(390, 1900));
    expect(find.textContaining(' more went out than came in'), findsOne);
    expect(find.textContaining('cost more than came in, mostly for travel'), findsOne);
    expect(find.textContaining('Fees in August 2030: '), findsOne);
    expect(find.textContaining('all of it in May 2030'), findsOne);
    await tap(tester, find.textContaining('mostly for travel'));
    expect(shown(app).month, Month(2030, 5));
    expect(find.text('Went out in May 2030'), findsOne);
  });

  testPhone('what somebody owns is apart from what they owe, down to the net worth', (
    tester,
  ) async {
    const size = Size(390, 1900);
    const all = ReportsPlace(kind: ReportKind.assets);
    final app = await pumpPhone(tester, demo, place: all, size: size);
    double top(Object what) =>
        tester.getRect(what is String ? find.text(what) : what as Finder).top;
    final cash = said(RegExp(r'^Cash, S\$[\d,]+, \d+% of what you own$'));
    final cards = said(RegExp(r'^Cards, S\$[\d,]+$'));
    expect(top('You own'), lessThan(top(cash)));
    expect(top(cash), lessThan(top('You owe')));
    expect(top('You owe'), lessThan(top(cards)));
    expect(top(cards), lessThan(tester.getRect(find.text('Net worth').last).top));
    expect(find.textContaining('Cash is '), findsNothing);
    expect(find.textContaining('Prices took '), findsOne);

    app.places.replace(all.changed(whose: const OnePerson('Mei')));
    await tester.pumpAndSettle();
    expect(find.text('Mei owns'), findsOne);
    expect(find.textContaining('% of what Mei owns'), findsWidgets);
    app.places.replace(all.changed(month: () => Month(2030, 5)));
    await tester.pumpAndSettle();
    expect(find.text('You owned'), findsOne);
    // Why it changed is below the chart, which it would move otherwise.
    final why = find.textContaining(RegExp(r'^S\$[\d,]+ kept'));
    expect(top(why), greaterThan(tester.getRect(said('Net worth by month')).bottom));
  });

  testPhone('fits the smallest phone with the largest text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final whose in [const Everyone(), const OnePerson('Mei')]) {
      for (final kind in ReportKind.values) {
        final place = ReportsPlace(kind: kind, whose: whose);
        await pumpPhone(tester, demo, place: place, size: const Size(320, 4000));
        expect(tester.takeException(), isNull, reason: '$place');
      }
    }
  });

  testPhone('the month stays on screen, and the bar goes through the months', (tester) async {
    final app = await pumpPhone(tester, demo, place: ReportsPlace(month: Month(2030, 5)));
    expect(find.textContaining(' kept in May 2030'), findsOne);
    expect(said(RegExp(r'^Came in S\$[\d,]+, went out S\$[\d,]+, kept S\$[\d,]+$')), findsOne);
    await tester.drag(find.byKey(const PageStorageKey('reports')), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(find.text('May 2030').hitTestable(), findsOne);
    await tester.tap(said('Later month'));
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 6));
    await tester.tap(find.text('June 2030').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('All months').last);
    await tester.pumpAndSettle();
    expect(shown(app).month, isNull);
    expect(find.text('Dec 2029 – Nov 2030').hitTestable(), findsOne);
  });

  testPhone('the months are chosen at the bottom', (tester) async {
    final app = await pumpPhone(tester, demo, place: const ReportsPlace());
    expect(find.text('3 months'), findsNothing);
    await tap(tester, find.text('Dec 2029 – Nov 2030'));
    await tap(tester, find.text('3 months'));
    expect(find.text('Sep – Nov 2030'), findsOne);
    await tap(tester, said('Year before'));
    expect(shown(app).isCompared, isTrue);
    await tap(tester, said('Earlier'));
    expect(find.text('Jun – Aug 2030'), findsOne);
  });

  testPhone('VoiceOver goes through the months', (tester) async {
    final app = await pumpPhone(tester, demo, place: const ReportsPlace());
    final chart = find.semantics.byLabel('Cash flow by month');
    tester.semantics.decrease(chart);
    await tester.pumpAndSettle();
    expect(shown(app).month, Month(2030, 11));
    tester.semantics.increase(chart);
    await tester.pumpAndSettle();
    expect(shown(app).month, isNull);
  });
}
