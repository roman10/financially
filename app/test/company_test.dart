import 'package:flutter/services.dart';
import 'package:ledger/ledger.dart';
import 'package:pursefolk/src/prices/key_panel.dart';
import 'package:pursefolk/src/shell/ledger_menu.dart';

import 'phone/phone_support.dart';
import 'support.dart';

/// What the screens of a business have that those of a household haven't, and the other way round.
void main() {
  late Ledger ledger;
  void book(Ledger ledger, Day day, String currency) => ledger.enter(
    'Booked',
    Transaction(
      Head(day),
      flag: '*',
      narration: 'Heron',
      postings: [
        Posting('Assets:Wren', number: Decimal.parse('50'), currency: currency),
        Posting('Income:Sales', number: Decimal.parse('-50'), currency: currency),
      ],
    ),
  );
  setUp(() {
    ledger = Ledger.inMemory();
    const KeepKind(isCompany: true).make(LedgerNow(ledger), (_) {});
    for (var month = 1; month < 12; month++) {
      book(ledger, Month(2030, month).first, 'SGD');
    }
    book(ledger, Month(2030, 11).first, 'USD');
  });
  tearDown(() => ledger.close());

  testApp('a business has its reports early, and only the screens it needs', (tester) async {
    final app = await pumpApp(tester, ledger);
    const order = [
      Section.overview,
      Section.reports,
      Section.accounts,
      Section.review,
      Section.transactions,
      Section.files,
      Section.yearEnd,
    ];
    final tops = [
      for (final section in order) tester.getTopLeft(sidebarRow(section)).dy,
      tester.getTopLeft(find.text('Rates and assets')).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('Prices'), findsNothing);
    expect(find.text('Investments'), findsNothing);
    expect(menus(tester).keys, isNot(contains('Investments')));
    for (final (digit, section) in [
      (LogicalKeyboardKey.digit2, Section.reports),
      (LogicalKeyboardKey.digit7, Section.yearEnd),
      (LogicalKeyboardKey.digit8, Section.prices),
    ]) {
      await pressCommand(tester, digit);
      expect(app.places.section, section);
    }
    await tester.pumpAndSettle();
    expect(find.text('Rates and assets'), findsNWidgets(2), reason: 'Its title says so too.');
    expect(find.byType(KeyPanel), findsNothing);
  });

  testApp('nobody is asked whose the accounts of a business are', (tester) async {
    await pumpApp(tester, ledger, place: const AccountsPlace());
    expect(find.text('See it by person'), findsNothing);
  });

  testApp('the reporting currency and the financial year are in the menu', (tester) async {
    final app = await pumpApp(tester, ledger, place: const ReportsPlace(span: ReportSpan.year));
    expect(find.text('2030 so far'), findsOne);
    menus(tester)['Company Settings…']!.act!();
    await tester.pumpAndSettle();
    expect(strays(tester), isEmpty);
    await tester.tap(find.text('The most used, SGD'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('December'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('March').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('is April to March'), findsOne);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('FY2031 so far'), findsOne);
    expect(LedgerNow(ledger).mainCurrency, 'USD');
    expect(app.toasts.shown, isNotNull);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('2030 so far'), findsOne);
    expect(LedgerNow(ledger).mainCurrency, 'SGD');
  });

  testApp('a household has no such settings', (tester) async {
    final home = Ledger.inMemory();
    addTearDown(home.close);
    book(home, Month(2030, 11).first, 'SGD');
    await pumpApp(tester, home, place: const AccountsPlace());
    expect(menus(tester).keys, isNot(contains('Company Settings…')));
    expect(find.text('See it by person'), findsOne);
    expect(sidebarRow(Section.investments), findsOne);
    expect(find.byType(LedgerMenu), findsNothing);
  });

  testPhone('a phone has them on its Sync page', (tester) async {
    final app = await pumpPhone(tester, ledger);
    app.places.show(Section.accounts);
    await tester.pumpAndSettle();
    expect(find.text('Say whose each account is'), findsNothing);

    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    final link = find.text('Reporting currency and financial year');
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(find.text('December'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('June').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(LedgerNow(ledger).financialYear, const FinancialYear(6));
  });
}
