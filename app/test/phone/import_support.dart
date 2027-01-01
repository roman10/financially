import 'dart:convert';

import 'package:pursefolk/src/files/import_flow.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';

import '../files_support.dart';
import 'phone_support.dart';

/// Two accounts of one bank, whose files don't say which is which.
final hers = (
  name: 'hers SGD.csv',
  bytes: utf8.encode('25/01/2030,ISLAND RAIL,-10.00,2890.00\n07/01/2030,PAY,900.00,2900.00\n'),
);
final mine = (
  name: 'mine SGD.csv',
  bytes: utf8.encode('20/01/2030,KITE CAFE,-30.00,120.00\n05/01/2030,PAY,100.00,150.00\n'),
);

/// Nothing that a bank wrote.
final odd = (name: 'packing-list.csv', bytes: utf8.encode('Item,Count\nSocks,4\nMap,1\n'));

/// Puts what is in [files] into [ledger].
Future<void> give(WidgetTester tester, Ledger ledger, List<DemoFile> files) =>
    tester.runAsync(() async {
      final paths = [for (final file in writeFiles(files).listSync()) file.path];
      await LedgerDesk(ledger).change(ImportFiles(paths));
    });

/// Copies as the phone makes them, each in a folder of its own.
TakenFiles copies(List<DemoFile> files) => TakenFiles.copied([
  for (final file in files) '${writeFiles([file]).path}/${file.name}',
]);

/// Until nothing is read or saved any more.
Future<void> settle(WidgetTester tester, App app) async {
  for (var i = 0; i < 1000; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
    if (app.imports.progress == null || app.imports.question != null) break;
  }
  await tester.pumpAndSettle();
}

/// Like the phone's own, with every other ledger in memory.
class LedgersInMemory extends PretendedLedgers {
  LedgersInMemory(Map<String, Ledger> others) : super(PretendedLedgers.familyAndCompany, others);
  final takenBack = <String>[];

  @override
  Future<T?> askBeside<T>(NamedLedger ledger, LedgerQuery<T> query) =>
      LedgerDesk(others[ledger.id]!).ask(query);

  @override
  Future<SavedBeside> save(NamedLedger ledger, LedgerChange<ImportReport> change) async {
    final desk = LedgerDesk(others[ledger.id]!), report = await desk.change(change);
    final accounts = await desk.ask(AccountsInFilesQuery(report.fileIds, today: Demo.defaultToday));
    return SavedBeside(ledger, report, accounts: accounts!);
  }

  @override
  Future<TookBack> takeBack(String id, List<String> batchIds) async {
    takenBack.add(id);
    return const TookBack('Taken back', isWhole: true);
  }
}
