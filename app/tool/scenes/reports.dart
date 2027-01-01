import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, Posting, expensesToReview, incomeToReview;

import '../../test/support.dart';
import 'scene.dart';

/// What the holiday cost.
final travel = (
  line: (kind: ReportLineKind.wentOut, key: 'Expenses:Travel'),
  month: Month(2030, 5),
);

/// The rent of all months.
const ReportCell rent = (line: (kind: ReportLineKind.wentOut, key: 'Expenses:Rent'), month: null);

final reports = [
  const Scene('reports', ReportsPlace()),
  const Scene('reports-income', ReportsPlace(kind: ReportKind.income)),
  const Scene('reports-assets', ReportsPlace(kind: ReportKind.assets)),
  Scene('reports-month', ReportsPlace(month: Month(2030, 5))),
  Scene('reports-open', ReportsPlace(cell: travel)),
  const Scene('reports-line', ReportsPlace(cell: rent)),
  Scene('reports-month-assets', ReportsPlace(kind: ReportKind.assets, month: Month(2030, 5))),
  const Scene('reports-three', ReportsPlace(span: ReportSpan.three)),
  const Scene('reports-before', ReportsPlace(isCompared: true), act: _goBackLonger),
  const Scene(
    'reports-before-assets',
    ReportsPlace(kind: ReportKind.assets, isCompared: true),
    act: _goBackLonger,
  ),
  const Scene('reports-home', ReportsPlace(), act: _moveHome),
  const Scene('reports-home-income', ReportsPlace(kind: ReportKind.income), act: _moveHome),
  const Scene('reports-home-assets', ReportsPlace(kind: ReportKind.assets), act: _moveHome),
  const Scene('reports-company', ReportsPlace(kind: ReportKind.assets), act: _moveToCompany),
  const Scene('reports-company-cash', ReportsPlace(), act: _moveToCompany),
  const Scene('reports-company-settings', ReportsPlace(), act: _openCompanySettings),
  const Scene('reports-company-rates', PricesPlace(), act: _moveToCompany),
  const Scene('reports-company-accounts', AccountsPlace(), act: _moveToCompany),
  const Scene('reports-company-profit', ReportsPlace(kind: ReportKind.income), act: _moveToCompany),
  const Scene('reports-company-year-end', YearEndPlace(), act: _moveToCompany),
  const Scene('reports-company-year-end-open', YearEndPlace(), act: _moveToMessyCompany),
  const Scene('reports-company-year-end-unsorted', YearEndPlace(), act: _moveToUnsortedCompany),
  const Scene('reports-end', ReportsPlace(kind: ReportKind.assets), act: _toTheEnd),
  const Scene('reports-empty', ReportsPlace(), ledger: 'empty'),
];

/// Three people with files for more than two years.
Future<void> _goBackLonger(WidgetTester tester, App app) async {
  final ledger = demoLedger(Demo(months: 28));
  addTearDown(ledger.close);
  shareAccounts(ledger);
  await pumpApp(
    tester,
    ledger,
    place: app.places.current,
    size: tester.view.physicalSize,
    brightness: tester.platformDispatcher.platformBrightness,
  );
}

/// A year of a household with a home, a loan and the CPF, that spent more than it had in June.
Ledger homeLedger() {
  final ledger = Ledger.inMemory();
  void book(Day day, String payee, Map<String, int> amounts) => ledger.enter(
    payee,
    Transaction(
      Head(day),
      flag: '*',
      payee: payee,
      postings: [
        for (final MapEntry(key: account, value: amount) in amounts.entries)
          Posting(account, number: Decimal.parse('$amount'), currency: 'SGD'),
      ],
    ),
  );
  book(Day(2029, 12, 1), 'What there was', {
    'Assets:Bank:Joint': 92000,
    'Assets:CPF:Ordinary': 210000,
    'Liabilities:Home-Loan': -406400,
    'Equity:Opening-Balances': 104400,
  });
  AddAsset(
    name: 'Bedok flat',
    kind: AssetKind.property,
    units: '1',
    worth: '880000',
    day: '1 Dec 2029',
    currency: 'SGD',
    today: Demo.defaultToday,
  ).make(LedgerNow(ledger), (_) {});
  for (var back = 11; back >= 0; back--) {
    final month = Month(2030, 11) + -back;
    Day on(int day) => month.first.addDays(day - 1);
    book(on(1), 'Salary', {
      'Assets:Bank:Joint': 14000,
      'Assets:CPF:Ordinary': 4500,
      'Income:Salary': -18500,
    });
    book(on(3), 'Home loan', {
      'Assets:Bank:Joint': -2750,
      'Liabilities:Home-Loan': 1800,
      'Expenses:Home-Loan-Interest': 950,
    });
    book(on(9), 'FairPrice', {
      'Expenses:Groceries': 1900 + back * 13,
      'Assets:Bank:Joint': -1900 - back * 13,
    });
    book(on(12), 'School', {'Expenses:Kids': 1650, 'Assets:Bank:Joint': -1650});
    if (month == Month(2030, 6)) {
      const cost = 18000 - 950 - 1900 - 5 * 13 - 1650;
      book(on(20), 'Tokyo', {'Expenses:Travel': cost, 'Assets:Bank:Joint': -cost});
    }
  }
  return ledger;
}

Future<void> _moveHome(WidgetTester tester, App app) => _moveTo(tester, app, homeLedger());
Future<void> _moveToCompany(WidgetTester tester, App app) => _moveTo(tester, app, companyLedger());

/// The files of the demo, as if they were those of a business.
Future<void> _moveToMessyCompany(WidgetTester tester, App app) {
  final ledger = demoLedger();
  const KeepKind(isCompany: true).make(LedgerNow(ledger), (_) {});
  return _moveTo(tester, app, ledger);
}

/// With a payment in that nobody has said anything about, and that an owner can have made.
Future<void> _moveToUnsortedCompany(WidgetTester tester, App app) {
  final ledger = companyLedger();
  for (final (day, title, amount) in [(4, 'Robin Finch', 12000), (19, 'Heron Pte Ltd', -3100)]) {
    ledger.enter(
      title,
      Transaction(
        Head(Day(2030, 10, day)),
        flag: '!',
        narration: title,
        postings: [
          Posting('Assets:Airwallex', number: Decimal.parse('$amount'), currency: 'SGD'),
          Posting(
            amount > 0 ? incomeToReview : expensesToReview,
            number: Decimal.parse('${-amount}'),
            currency: 'SGD',
          ),
        ],
      ),
    );
  }
  return _moveTo(tester, app, ledger);
}

Future<void> _openCompanySettings(WidgetTester tester, App app) async {
  await _moveToCompany(tester, app);
  menus(tester)['Company Settings…']!.act!();
  await tester.pumpAndSettle();
}

/// A business whose owner put money in and lent it some, and that made a loss at first.
Ledger companyLedger() {
  final ledger = Ledger.inMemory();
  const KeepKind(isCompany: true).make(LedgerNow(ledger), (_) {});
  void book(Day day, String title, Map<String, int> amounts) => ledger.enter(
    title,
    Transaction(
      Head(day),
      flag: '*',
      narration: title,
      postings: [
        for (final MapEntry(key: account, value: number) in amounts.entries)
          Posting(account, number: Decimal.parse('$number'), currency: 'SGD'),
      ],
    ),
  );
  const bank = 'Assets:Airwallex';
  for (var back = 7; back >= 0; back--) {
    final month = Month(2030, 11) + -back;
    Day on(int day) => month.first.addDays(day - 1);
    if (back == 7) book(on(1), 'Capital', {bank: 20000, putInByOwner: -20000});
    if (back == 6) book(on(2), 'Loan', {bank: 15000, loanFromOwner: -15000});
    if (back == 1) book(on(2), 'Loan paid back', {bank: -5000, loanFromOwner: 5000});
    final sales = 1500 + (7 - back) * 1400;
    book(on(9), 'Customers', {bank: sales, 'Income:Sales': -sales});
    book(on(12), 'Contractor', {'Expenses:Contractors': 4200, bank: -4200});
    book(on(15), 'Hosting', {
      'Expenses:Software-And-Hosting': 640 + back * 15,
      bank: -640 - back * 15,
    });
  }
  return ledger;
}

Future<void> _moveTo(WidgetTester tester, App app, Ledger ledger) async {
  addTearDown(ledger.close);
  await pumpApp(
    tester,
    ledger,
    place: app.places.current,
    size: tester.view.physicalSize,
    brightness: tester.platformDispatcher.platformBrightness,
  );
}

Future<void> _toTheEnd(WidgetTester tester, App app) =>
    tester.drag(find.byKey(const PageStorageKey('reports')), const Offset(0, -2000));
