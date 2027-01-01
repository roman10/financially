import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:pursefolk/src/files/table_view.dart';

import '../../packages/views/test/unknown_banks.dart';
import 'files_support.dart';
import 'hidden_support.dart';

/// What a computer asks about files whose layout is new to the app.
void main() {
  late Ledger own;
  setUp(() => own = Ledger.inMemory());
  tearDown(() => own.close());

  List<DemoFile> filesOf(Map<String, String> texts) => [
    for (final MapEntry(key: name, value: text) in texts.entries)
      (name: name, bytes: utf8.encode(text)),
  ];

  Future<App> import(
    WidgetTester tester,
    List<DemoFile> files, {
    Safety? safety,
    Size size = const Size(Sizes.windowWidth, Sizes.windowHeight),
  }) async {
    final folder = writeFiles(files);
    final formats = FormatsFolder(p.join(folder.parent.path, '${p.basename(folder.path)}-formats'));
    addTearDown(() {
      if (Directory(formats.path).existsSync()) Directory(formats.path).deleteSync(recursive: true);
    });
    final app = await pumpApp(
      tester,
      own,
      link: LedgerDesk(own, folder: formats),
      safety: safety,
      size: size,
    );
    await runImport(tester, app, [folder.path]);
    return app;
  }

  /// Waits for an import that a button started, if it did.
  Future<void> untilImported(WidgetTester tester, App app) async {
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pumpAndSettle();
      if (app.imports.progress == null) break;
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, App app, String text) async {
    final it = find.text(text);
    await tester.ensureVisible(it);
    await tester.pumpAndSettle();
    await tester.tap(it);
    await untilImported(tester, app);
  }

  bool canPress(WidgetTester tester, String label) =>
      tester.widget<Button>(find.widgetWithText(Button, label)).onPressed != null;

  testApp('one answer is for all files of a bank, and what was read before stays', (tester) async {
    final demo = Demo(months: 2);
    final app = await import(tester, [
      ...demo.files.where((file) => file.name.startsWith('uob-one')),
      ...filesOf(harbourTrust(months: 12)),
      (name: 'packing-list.csv', bytes: utf8.encode('Item,Count\nSocks,4\n')),
    ]);
    final title = find.textContaining(RegExp(r'^\d files are in\. 12 files need one answer\.$'));
    expect(title, findsOne);
    expect(find.text('Are these 12 files from Harbour Trust?'), findsOne);
    expect(find.text('36 rows in 2030. All 12 files add up.'), findsOne);
    expect(find.textContaining('you got money from SALARY'), findsOne);
    expect(find.text('1 file not read'), findsOne);
    expect(find.text('Label the columns'), findsNothing);
    final before = own.bankAccounts.length;

    // The name is only a guess.
    await tester.enterText(find.byType(EditableText).first, '');
    await tester.pumpAndSettle();
    expect(canPress(tester, 'Yes, add all 12'), isFalse);
    await tester.enterText(find.byType(EditableText).first, 'Harbour');
    await tester.pumpAndSettle();
    await tap(tester, app, 'Yes, add all 12');
    expect(find.text('2 accounts found in 14 files'), findsOne);
    expect(find.textContaining('from Harbour is read without asking.'), findsOne);
    expect(find.textContaining('Are these'), findsNothing);
    expect(find.text('packing-list.csv'), findsOne, reason: 'it still wasn’t read');
    expect(own.bankAccounts, hasLength(before + 1));

    // All of it is one import for whoever did it.
    await tap(tester, app, 'Take it back');
    expect(own.bankAccounts, isEmpty);
  });

  testApp('the return key says yes', (tester) async {
    final app = await import(tester, filesOf(harbourTrust(months: 2)));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await untilImported(tester, app);
    expect(find.text('1 account found in 2 files'), findsOne);
  });

  testApp(
    'a bank that nothing names is typed first, and without a balance one payment is asked about',
    (tester) async {
      final app = await import(tester, filesOf({'export.csv': lanternCard}));
      expect(find.text('Which bank is this from?'), findsOne);
      final bank = tester.widget<EditableText>(find.byType(EditableText).first);
      expect(bank.focusNode.hasFocus, isTrue);
      await tester.enterText(find.byType(EditableText).first, 'Lantern');
      await tester.pumpAndSettle();
      expect(canPress(tester, 'Yes, add it'), isFalse, reason: 'which way money went isn’t said');

      expect(find.text('Did you spend S\$120.00 at KITE CAFE on 28 March?'), findsOne);
      await tap(tester, app, 'Yes, I spent it');
      expect(find.text('28 Mar, you paid KITE CAFE'), findsOne);
      expect(find.text('−S\$120.00'), findsOne);
      await tap(tester, app, 'No, I got it');
      expect(find.text('+S\$120.00'), findsOne);
      await tap(tester, app, 'Yes, I spent it');
      await tap(tester, app, 'Yes, add it');
      expect(find.text('1 account found in 1 file'), findsOne);
      expect(own.bankAccounts.single.name, startsWith('Liabilities:Lantern'));
    },
  );

  testApp('days that can be read in two ways have to be said', (tester) async {
    final app = await import(tester, [Demo(months: 2).toLabel]);
    expect(find.text('Which day is 02/11/2030?'), findsOne);
    expect(canPress(tester, 'Yes, add it'), isFalse);
    await tap(tester, app, '2 November');
    expect(canPress(tester, 'Yes, add it'), isTrue);
    await tap(tester, app, 'Yes, add it');
    expect(find.text('1 account found in 1 file'), findsOne);
    expect(
      {for (final entry in own.entries.whereType<Transaction>()) entry.day.month.short},
      {'Nov'},
    );
  });

  testApp('whoever says no gets the columns, with what they said so far', (tester) async {
    final app = await import(tester, filesOf(harbourTrust(months: 3)));
    await tester.enterText(find.byType(EditableText).first, 'Harbour');
    await tester.pumpAndSettle();
    await tap(tester, app, 'No, show the columns');
    expect(find.byType(LinesView), findsOne);
    expect(tester.widget<EditableText>(find.byType(EditableText).first).controller.text, 'Harbour');
    // The columns of one are those of all.
    await tap(tester, app, 'Import these rows');
    expect(find.text('1 account found in 3 files'), findsOne);
  });

  testApp('labelling one file leaves the others that weren’t read', (tester) async {
    const named =
        'Kind,When,What,Sum\nCARD,Mon 04 Mar 2030,KITE CAFE,-4.50\n'
        'CARD,Tue 05 Mar 2030,OWL BOOKS,-9.50\n';
    final app = await import(tester, filesOf({...harbourTrust(months: 1), 'named.csv': named}));
    await tap(tester, app, 'No, show the columns');
    await tap(tester, app, 'Import these rows');
    expect(find.text('1 of 2 files is in'), findsOne);
    expect(find.text('named.csv'), findsOne);
    expect(find.text('Label the columns'), findsOne);
  });

  testApp('a payment of an account can be seen while amounts are hidden', (tester) async {
    final safety = Safety.passing()..hidesAmounts = true;
    final app = await import(
      tester,
      filesOf({'kite.csv': lanternCard.replaceAll('-20.00', '20.00')}),
      safety: safety,
    );
    await tap(tester, app, 'Money you have');
    expect(find.text('Did S\$•••• leave this account or come in on 28 March?'), findsOne);
    expect(find.text('The file calls it “KITE CAFE”.'), findsOne);
    final link = find.byType(AmountsLink);
    Future<void> press(String text) async {
      await tester.ensureVisible(link);
      await tester.tap(find.descendant(of: link, matching: find.byType(Pressable)));
      await tester.pumpAndSettle();
      expect(find.descendant(of: link, matching: find.textContaining(text)), findsOne);
    }

    await press('Hide them');
    expect(find.text('Did S\$120.00 leave this account or come in on 28 March?'), findsOne);
    await tap(tester, app, 'It left');
    expect(find.text('−S\$120.00'), findsOne);
    expect(safety.hidesAmounts, isTrue);
    await press('Show them here');
    expect(find.text('−S\$••••'), findsWidgets);
    // For what is owed, it is about spending.
    await tap(tester, app, 'Money you owe');
    expect(find.text('Did you spend S\$•••• at KITE CAFE on 28 March?'), findsOne);
    expect(find.text('Yes, I spent it'), findsOne);
    expect(find.textContaining('The file calls it'), findsNothing);
  });

  testApp('its amounts can be hidden, and it fits in a small window', (tester) async {
    final safety = Safety.passing();
    await import(
      tester,
      filesOf({...harbourTrust(months: 2), 'lantern.csv': lanternCard}),
      safety: safety,
      size: const Size(760, 560),
    );
    expect(find.text('3 files need 2 answers'), findsOne);
    Iterable<String> amounts() => wordsOn(tester).where((text) => text.contains(RegExp(r'S\$\d')));
    expect(amounts(), isNotEmpty);
    safety.hidesAmounts = true;
    await pumpPages(tester);
    expect(amounts(), isEmpty);
    // Only one button stands out.
    final main = tester
        .widgetList<Button>(find.byType(Button, skipOffstage: false))
        .where((button) => !button.isQuiet);
    expect(main, hasLength(1));
  });
}
