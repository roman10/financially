import 'package:flutter/services.dart';
import 'package:ledger/ledger.dart' show Head, Posting, Transaction;

import '../../test/support.dart';
import 'scene.dart';

const transactions = [
  Scene('transactions', TransactionsPlace()),
  Scene('transactions-ledger', TransactionsPlace(), act: _ledgerOfTransfer),
  Scene(
    'transactions-category',
    TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Groceries')),
  ),
  Scene(
    'transactions-account',
    TransactionsPlace(filter: TransactionFilter(account: 'Liabilities:UOB:Card:4417')),
    act: _pick,
  ),
  Scene('transactions-long', TransactionsPlace(), act: _longNames),
  Scene(
    'transactions-payee',
    TransactionsPlace(filter: TransactionFilter(search: 'orchid cabs')),
    act: _othersLikeIt,
  ),
  Scene('transactions-menu', TransactionsPlace(), act: _openMenu),
  Scene('transactions-panel', TransactionsPlace(), act: _widestPanel),
  // Something a person entered, which its bank may never say.
  Scene(
    'transactions-typed',
    TransactionsPlace(filter: TransactionFilter(search: 'kopi'), isAdding: true),
  ),
  Scene('transactions-nothing', TransactionsPlace(filter: TransactionFilter(search: 'zebra'))),
];

Future<void> _ledgerOfTransfer(WidgetTester tester, App app) async {
  await tester.enterText(find.byType(SearchField), 'transfer to ocbc');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ledger view'));
}

/// As wide as it can be, with the keyboard on the line beside it.
Future<void> _widestPanel(WidgetTester tester, App app) async {
  app.layout!.detailWidth = Sizes.mostDetail;
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
}

Future<void> _othersLikeIt(WidgetTester tester, App app) async {
  await tester.tap(find.text('Others like this'));
}

Future<void> _pick(WidgetTester tester, App app) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.end);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
}

/// Three people, two of whom share the account.
/// Names as long as some banks write them, and an amount that hardly fits.
Future<void> _longNames(WidgetTester tester, App app) async {
  final ledger = Ledger.inMemory();
  addTearDown(ledger.close);
  const shop = 'THE VERY LONG NAME OF A SHOP THAT NEVER ENDS AND HAS NO BREAKS-IN-THE-MIDDLE-OF-IT';
  const cash = 'Assets:The-Envelope-Under-The-Mattress-In-The-Bedroom-Upstairs';
  const presents = 'Expenses:Presents-For-Everybody-Who-Has-A-Birthday-In-The-Same-Month';
  for (final (day, amount, currency) in [
    (3, '1234567.89', 'SGD'),
    (9, '12.50', 'CHF'),
    (9, '98765432101.25', 'IDR'),
  ]) {
    ledger.enter(
      'Added',
      Transaction(
        Head(Day(2030, 12, day)),
        payee: shop,
        postings: [
          Posting(presents, number: Decimal.parse(amount), currency: currency),
          Posting(cash, number: -Decimal.parse(amount), currency: currency),
        ],
      ),
    );
  }
  await pumpApp(
    tester,
    ledger,
    place: const TransactionsPlace(filter: TransactionFilter(account: cash)),
    size: tester.view.physicalSize,
    brightness: tester.platformDispatcher.platformBrightness,
  );
  await tester.tap(find.text('Ledger view'));
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
}

Future<void> _openMenu(WidgetTester tester, App app) => tester.tap(find.text('All categories'));
