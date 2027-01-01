import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:ledger/ledger.dart' show Head, Posting, incomeToReview;
import 'package:material_ui/material_ui.dart' show Size;
import 'package:pursefolk/src/safety/device_check.dart';
import 'package:pursefolk/src/shell/sidebar.dart';

import 'files_support.dart';
import 'hidden_support.dart';
import 'phone/phone_support.dart';

/// The page of a business about its financial year.
void main() {
  late Ledger ledger;
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('pursefolk-year');
    ledger = Ledger.inMemory();
    const KeepKind(isCompany: true).make(LedgerNow(ledger), (_) {});
    for (final day in [Day(2029, 5, 1), Day(2030, 11, 1)]) {
      ledger.enter(
        'Booked',
        Transaction(
          Head(day),
          flag: '*',
          narration: 'Heron',
          postings: [
            Posting('Assets:Wren', number: Decimal.parse('1250'), currency: 'SGD'),
            Posting('Income:Sales', number: Decimal.parse('-1250'), currency: 'SGD'),
          ],
        ),
      );
    }
  });
  tearDown(() {
    ledger.close();
    folder.deleteSync(recursive: true);
  });

  testApp('shows a year, goes to another, and to the settings', (tester) async {
    final app = await pumpApp(tester, ledger, place: const YearEndPlace());
    expect(find.text('All of 2030 so far is in order'), findsOne);
    expect(find.text('Net assets'), findsOne);
    await tester.tap(find.byWidgetPredicate((it) => it is Pressable && it.label == 'Earlier year'));
    await tester.pumpAndSettle();
    expect(find.text('2029 is ready for your accountant'), findsOne);
    expect((app.places.current as YearEndPlace).year, 2029);
    await tester.tap(
      find.byWidgetPredicate(
        (it) => it is Pressable && (it.label ?? '').contains('Change the year'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Company settings'), findsOne);
  });

  testApp('says that a profit is provisional, and why', (tester) async {
    ledger.enter(
      'Booked',
      Transaction(
        Head(Day(2030, 11, 3)),
        flag: '!',
        narration: 'Robin Finch',
        postings: [
          Posting('Assets:Wren', number: Decimal.parse('3750'), currency: 'SGD'),
          Posting(incomeToReview, number: Decimal.parse('-3750'), currency: 'SGD'),
        ],
      ),
    );
    final app = await pumpApp(tester, ledger, place: const YearEndPlace());
    expect(find.text('Provisional profit'), findsOne);
    expect(find.text('75% of income and costs isn’t sorted yet'), findsOne);
    await tester.tap(find.text('1 large payment may be the owner’s money'));
    await tester.pumpAndSettle();
    expect(app.places.current, isA<ReviewPlace>());
    expect(find.textContaining('If an owner put it in or lent it'), findsOne);
  });

  testApp('a figure opens its report, about the same year', (tester) async {
    final app = await pumpApp(tester, ledger, place: const YearEndPlace(year: 2029));
    await tester.tap(find.text('Profit'));
    await tester.pumpAndSettle();
    final place = app.places.current as ReportsPlace;
    expect((place.kind, place.span, place.back), (ReportKind.income, ReportSpan.year, 1));
    expect(find.text('2029'), findsWidgets);
  });

  testApp('saves the files once the device knows who it is', (tester) async {
    final check = PretendedCheck(Checked.no);
    final app = await pumpApp(
      tester,
      ledger,
      place: const YearEndPlace(),
      safety: Safety.passing(check: check),
    );
    final path = '${folder.path}/year.zip', saves = _Saves(path);
    FileSelectorPlatform.instance = saves;
    Future<void> save() async {
      await tester.tap(find.text('Save for accountant…'));
      await pumpPages(tester);
    }

    await save();
    expect(check.reasons, ['save a year of the company as a file']);
    expect(File(path).existsSync(), isFalse);

    check.answer = Checked.yes;
    await save();
    expect(saves.suggested, 'Year end 2030.zip');
    expect(File(path).readAsBytesSync().take(2), 'PK'.codeUnits);
    expect(app.toasts.shown!.text, startsWith('2030 saved'));
  });

  testApp('hides its amounts, and lists what is to do in the smallest window', (tester) async {
    final demo = demoLedger(), safety = Safety.passing();
    addTearDown(demo.close);
    const KeepKind(isCompany: true).make(LedgerNow(demo), (_) {});
    final app = await pumpApp(
      tester,
      demo,
      place: const YearEndPlace(),
      safety: safety,
      size: const Size(1000, 680),
    );
    expect(find.textContaining('things to put right in 2030'), findsOne);
    expect(amountsIn(wordsOn(tester)), isNotEmpty);
    safety.hidesAmounts = true;
    await pumpPages(tester);
    expect(amountsIn(wordsOn(tester)), isEmpty);

    await tester.tap(find.text('Give one').first);
    await tester.pumpAndSettle();
    expect(app.places.section, Section.accounts);
  });

  testApp('a household has nothing there', (tester) async {
    const KeepKind(isCompany: false).make(LedgerNow(ledger), (_) {});
    await pumpApp(tester, ledger, place: const YearEndPlace());
    expect(find.text('No year to finish yet'), findsOne);
    expect(
      find.descendant(of: find.byType(Sidebar), matching: find.text('Year end')),
      findsNothing,
    );
  });

  testPhone('a phone says that the computer has it', (tester) async {
    final app = await pumpPhone(tester, ledger);
    app.places.open(const YearEndPlace());
    await tester.pumpAndSettle();
    expect(find.textContaining('files for your accountant'), findsOne);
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
