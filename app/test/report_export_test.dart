import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:pursefolk/src/reports/report_pdf.dart';
import 'package:pursefolk/src/safety/device_check.dart';

import '../tool/scenes/reports.dart' show companyLedger, homeLedger;
import 'files_support.dart';
import 'phone/phone_support.dart';

/// Saving a report or transactions as a file.
void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('pursefolk-report'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> choose(WidgetTester tester, String format) async {
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(format));
    // Pictures are only made in real time.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testApp('saves what is on the screen, once the device knows who it is', (tester) async {
    final ledger = companyLedger();
    addTearDown(ledger.close);
    final check = PretendedCheck(Checked.no);
    final app = await pumpApp(
      tester,
      ledger,
      place: const ReportsPlace(kind: ReportKind.income),
      safety: Safety.passing(check: check),
    );
    final path = '${folder.path}/report', saves = _Saves(path);
    FileSelectorPlatform.instance = saves;
    await choose(tester, 'Excel workbook…');
    expect(check.reasons, ['save a report as a file']);
    expect(File(path).existsSync(), isFalse);

    check.answer = Checked.yes;
    await choose(tester, 'Excel workbook…');
    expect(saves.suggested, endsWith('Profit and loss Apr – Nov 2030.xlsx'));
    expect(File(path).readAsBytesSync().take(2), 'PK'.codeUnits);
    expect(app.toasts.shown!.text, 'Profit and loss saved. The file isn’t encrypted');

    await choose(tester, 'PDF to print or send…');
    expect(saves.suggested, endsWith('.pdf'));
    expect(File(path).readAsBytesSync().take(4), '%PDF'.codeUnits);
  });

  testApp('fits in the smallest window, also with a year before', (tester) async {
    final ledger = demoLedger(Demo(months: 28));
    addTearDown(ledger.close);
    await pumpApp(
      tester,
      ledger,
      place: const ReportsPlace(isCompared: true),
      size: const Size(1000, 680),
    );
    expect(find.text('Export').hitTestable(), findsOne);
  });

  testApp('saves the transactions that the list shows', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(
      tester,
      ledger,
      place: const TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Groceries')),
      size: const Size(1000, 680),
    );
    final path = '${folder.path}/transactions', saves = _Saves(path);
    FileSelectorPlatform.instance = saves;
    await tester.tap(find.text('Export…'));
    await pumpPages(tester);
    expect(saves.suggested, endsWith('Transactions Groceries.csv'));
    expect(File(path).readAsStringSync(), contains('Date,Description,Category'));
    expect(app.toasts.shown!.text, endsWith('saved. The file isn’t encrypted'));
  });

  testPhone('a phone doesn’t have it', (tester) async {
    final ledger = homeLedger();
    addTearDown(ledger.close);
    final app = await pumpPhone(tester, ledger);
    app.places.open(const ReportsPlace());
    await tester.pumpAndSettle();
    expect(find.text('Export'), findsNothing);
  });

  testWidgets('a PDF has names that its fonts can’t write, and goes on over pages', (tester) async {
    final ledger = homeLedger();
    addTearDown(ledger.close);
    for (final (name, isLong) in [('Home', false), ('陈家', false), ('Home ' * 2500, true)]) {
      final paper = ReportPaper(
        ReportQuery(today: Demo.defaultToday).answer(LedgerNow(ledger))!,
        ReportKind.assets,
        ledger: name,
        today: Demo.defaultToday,
      );
      final bytes = (await tester.runAsync(() => pdfOf(paper)))!;
      final pages = RegExp('/Type/Page/').allMatches(String.fromCharCodes(bytes)).length;
      final pictures = RegExp('/Subtype/Image').allMatches(String.fromCharCodes(bytes)).length;
      expect(pages > 1, isLong);
      // That of the chart, and one for the name.
      expect(pictures, name == '陈家' ? 2 : 1);
    }
  });
}

class _Saves extends FileSelectorPlatform {
  _Saves(this.path);
  final String path;
  String? suggested;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggested = options.suggestedName;
    return FileSaveLocation(path);
  }
}
