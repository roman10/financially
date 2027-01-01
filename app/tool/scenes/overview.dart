import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../test/support.dart';
import 'scene.dart';

final overview = [
  const Scene('overview', OverviewPlace()),
  const Scene('overview-table', OverviewPlace(isTable: true)),
  Scene('overview-july', OverviewPlace(month: Month(2030, 7)), act: _look),
  const Scene('overview-years', OverviewPlace(period: AllTime()), act: _goBack),
  const Scene(
    'overview-years-table',
    OverviewPlace(period: AllTime(), isTable: true),
    act: _goBack,
  ),
  const Scene('overview-years-choose', OverviewPlace(period: AllTime()), act: _chooseMonths),
  Scene(
    'overview-years-own',
    OverviewPlace(period: Between(Month(2027, 3), Month(2028, 8))),
    act: _goBack,
  ),
  const Scene('overview-form', OverviewPlace(), act: _giveBalance),
  const Scene('overview-end', OverviewPlace(), act: _toTheEnd),
  const Scene('overview-long', OverviewPlace(), act: nameLongInPicture),
  const Scene('overview-everyone', OverviewPlace(), act: shareInPicture),
  const Scene('overview-person', OverviewPlace(whose: OnePerson('Mei')), act: shareInPicture),
  const Scene(
    'overview-person-transactions',
    TransactionsPlace(filter: TransactionFilter(whose: OnePerson('Mei'))),
    act: shareInPicture,
  ),
  const Scene('overview-empty', OverviewPlace(), ledger: 'empty'),
];

/// Seven years instead of one.
Future<void> _goBack(WidgetTester tester, App app) async {
  await pumpApp(
    tester,
    longLedger,
    place: app.places.current,
    size: tester.view.physicalSize,
    brightness: tester.platformDispatcher.platformBrightness,
  );
}

Future<void> _chooseMonths(WidgetTester tester, App app) async {
  await _goBack(tester, app);
  await tester.tap(find.text('Custom'));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('The year before'));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('March 2029'));
}

/// A family of three, who haven't said yet whose two of the accounts are.
Future<void> shareInPicture(WidgetTester tester, App app) async {
  final ledger = demoLedger();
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

/// Goes to another month in the chart.
Future<void> _look(WidgetTester tester, App app) async {
  for (final key in [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowLeft]) {
    await tester.sendKeyEvent(key);
  }
}

Future<void> _giveBalance(WidgetTester tester, App app) =>
    tester.tap(find.textContaining('What is owed on'));

Future<void> _toTheEnd(WidgetTester tester, App app) =>
    tester.drag(find.byKey(const PageStorageKey('overview')), const Offset(0, -2000));

/// Shows a ledger where people wrote whole sentences as names.
Future<void> nameLongInPicture(WidgetTester tester, App app) async {
  final ledger = demoLedger();
  addTearDown(ledger.close);
  for (final (i, state) in ledger.bankAccounts.indexed) {
    final name = 'The account number ${i + 1} that we only use for the holidays and the school';
    RenameAccount(state.name, name).make(LedgerNow(ledger), (_) {});
  }
  const category = 'Everything that has to do with food outside of our home';
  const RenameAccount('Expenses:Eating-Out', category).make(LedgerNow(ledger), (_) {});
  await pumpApp(
    tester,
    ledger,
    place: app.places.current,
    size: tester.view.physicalSize,
    brightness: tester.platformDispatcher.platformBrightness,
  );
}
