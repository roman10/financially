import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../packages/pdf_text/test/pdf_writer.dart' show pdf, typed;
import 'files_support.dart';
import 'phone/phone_support.dart';

/// Files that somebody gave the app, and that aren't in the ledger yet.
void main() {
  late Ledger own;
  setUp(() => own = Ledger.inMemory());
  tearDown(() => own.close());

  /// A statement that no format fits.
  DemoFile unread(String name, String bank) => (
    name: name,
    bytes: pdf([
      typed(
        '$bank\nStatement $name\n\n'
        'Date            Details               Amount\n'
        '4 Mar 2030      KITE CAFE              12.50\n'
        '5 Mar 2030      MARLOW MARKET          30.00\n'
        '6 Mar 2030      ISLAND RAIL             2.10\n',
      ),
    ]),
  );
  DemoFile fixture(String name) => (
    name: '$name.csv',
    bytes: File('../packages/importer/test/fixtures/$name.csv').readAsBytesSync(),
  );
  final files = [
    fixture('stripe.balance'),
    unread('one.pdf', 'Wise Example Ltd'),
    unread('two.pdf', 'Wise Example Ltd'),
    unread('three.pdf', 'Airwallex Example Ltd'),
  ];

  Future<void> tap(WidgetTester tester, Finder it) async {
    await tester.ensureVisible(it);
    await tester.pumpAndSettle();
    await tester.tap(it);
    await pumpPages(tester);
  }

  testApp('are said after an import, and until they are in or left out', (tester) async {
    final app = await pumpApp(tester, own);
    await runImport(tester, app, [writeFiles(files).path]);
    expect(find.text('1 of 4 files is in'), findsOne);
    expect(find.textContaining('until the other 3 are in'), findsOne);
    expect(find.text(r'8 rows in S$, 5 in US$'), findsOne);
    expect(find.text('Wise, 2 files'), findsOne);
    expect(find.textContaining('choose CSV'), findsOne);
    expect(find.textContaining('Overview will remind you'), findsOne);
    expect(tester.widget<Button>(find.widgetWithText(Button, 'Show my money')).isQuiet, isFalse);
    expect(tester.widget<Button>(find.widgetWithText(Button, 'Add CSV')).isQuiet, isTrue);

    await tap(tester, find.bySemanticsLabel('Leave out 1 file from Airwallex'));
    expect(find.text('1 of 3 files is in'), findsOne);
    expect(find.text('Airwallex, 1 file'), findsNothing);
    expect(find.text('Left out 1 file from Airwallex'), findsOne);
    await tap(tester, find.text('Undo'));
    expect(find.text('Airwallex, 1 file'), findsOne);
    await tap(tester, find.bySemanticsLabel('Leave out 1 file from Airwallex'));

    await tap(tester, find.text('Show my money'));
    expect(find.text('Nothing to count yet'), findsOne);
    await tap(tester, find.text('2 files aren’t in yet'));
    expect(find.text('Wise, 2 files'), findsOne);
    await tap(tester, find.bySemanticsLabel('Put back 1 file from Airwallex'));
    expect(find.text('3 files aren’t in yet'), findsOne);
    for (final of in ['1 file from Airwallex', '2 files from Wise']) {
      await tap(tester, find.bySemanticsLabel('Leave out $of'));
    }
    expect(find.text('3 files left out'), findsOne);
    await tap(tester, find.text('See the files'));
    await tap(tester, find.bySemanticsLabel('3 files left out'));
    await tap(tester, find.bySemanticsLabel('Put back 2 files from Wise'));

    await runImport(tester, app, [
      writeFiles([fixture('wise.balance'), fixture('wise.balance.v2')]).path,
    ]);
    expect(find.text('1 account found in 2 files'), findsOne);
    expect(find.text('Not in yet'), findsNothing);
  });

  testApp('a list of payments of Wise leads to the statements to make there', (tester) async {
    final browser = UrlLauncherPlatform.instance = _Browser();
    final history = (
      name: 'wise.pdf',
      bytes: pdf([
        typed(
          'Wise Example Ltd\nTransaction history\n1 January 2030 - 21 December 2030\n\n'
          '${[for (var i = 1; i < 5; i++) '| Kite\n$i March 2030 | Transaction: CARD-$i   1 SGD   $i SGD\n'].join()}',
        ),
      ]),
    );
    final app = await pumpApp(tester, own);
    await runImport(tester, app, [
      writeFiles([files.first, history]).path,
    ]);
    expect(find.text('Make 1 statement in Wise'), findsOne);
    expect(find.text('1 Jan to 21 Dec 2030'), findsOne);
    expect(tester.widget<Button>(find.widgetWithText(Button, 'Show my money')).isQuiet, isTrue);
    final open = find.widgetWithText(Button, 'Open Wise');
    expect(tester.widget<Button>(open).isQuiet, isFalse);
    await tap(tester, open);
    expect(browser.opened.single, startsWith('https://wise.com/'));
    expect(find.textContaining('didn’t open'), findsNothing);
    browser.isThere = false;
    await tap(tester, open);
    expect(find.text('Your browser didn’t open. Go to wise.com yourself.'), findsOne);
    await tap(tester, find.text('Copy the address'));
    await tester.pump(const Duration(seconds: 30));
  });

  testApp('are still known when the app is opened again, and gone once it is taken back', (
    tester,
  ) async {
    final folder = writeFiles(files).path;
    late ImportReport report;
    await tester.runAsync(() async => report = await LedgerDesk(own).change(ImportFiles([folder])));
    final app = await pumpApp(tester, own, place: const FilesPlace());
    await tap(tester, find.bySemanticsLabel('3 files aren’t in yet'));
    expect(find.text('Wise, 2 files'), findsOne);
    await tap(tester, find.text('See the files'));
    expect(find.text('Wise, 2 files'), findsNothing);

    (app.imports as Imports).showReport(report);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Take it back'));
    expect(find.text('Drop your statements here'), findsOne);
    expect(await app.ledger.ask(const NotInQuery()), isEmpty);
  });

  testApp('one balance is asked for while nothing can be counted', (tester) async {
    final app = await pumpApp(tester, own);
    await runImport(tester, app, [writeFiles(files.take(1)).path]);
    app.places.open(const OverviewPlace());
    await tester.pumpAndSettle();
    await tap(tester, find.text('How much is in Stripe SGD?'));
    tester.testTextInput.enterText('100.00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // The import was in real time, and what is said to the ledger waits for it.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to count yet'), findsNothing);
    expect(find.textContaining('Net worth'), findsWidgets);
    await tester.pump(const Duration(seconds: 30));
  });

  testApp('fit a small window', (tester) async {
    final app = await pumpApp(tester, own, size: const Size(Sizes.leastWidth, Sizes.leastHeight));
    await runImport(tester, app, [writeFiles(files).path]);
    app.places.open(const OverviewPlace());
    await tester.pumpAndSettle();
    app.places.open(const FilesPlace(isNotIn: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testPhone('are on the files page of the phone, and can be left out there', (tester) async {
    await tester.runAsync(() => LedgerDesk(own).change(ImportFiles([writeFiles(files).path])));
    final app = await pumpPhone(tester, own);
    expect(find.text('Nothing to count yet'), findsOne);
    app.places.open(const FilesPlace(isNotIn: true));
    await tester.pumpAndSettle();
    expect(find.text('Wise, 2 files'), findsOne);
    await tap(tester, find.bySemanticsLabel('Leave out 2 files from Wise'));
    expect(find.bySemanticsLabel('Leave out 2 files from Wise'), findsNothing);
    expect(find.text('Airwallex, 1 file'), findsOne);
    await tap(tester, find.bySemanticsLabel('Put back 2 files from Wise'));
    expect(find.bySemanticsLabel('Leave out 2 files from Wise'), findsOne);
  });
}

class _Browser extends UrlLauncherPlatform {
  final opened = <String>[];
  bool isThere = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (isThere) opened.add(url);
    return isThere;
  }
}
