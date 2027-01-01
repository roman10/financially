import 'dart:convert';
import 'dart:io';

import 'package:pursefolk/src/files/table_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'files_support.dart';
import 'hidden_support.dart';

void main() {
  late Ledger own;
  late Directory folder;
  late TableFile toLabel;
  late String path, formats;
  setUp(() {
    own = Ledger.inMemory();
    final demo = Demo(months: 2);
    folder = writeFiles([demo.toLabel]);
    path = p.join(folder.path, demo.toLabel.name);
    toLabel = TableFile.of(demo.toLabel.name, demo.toLabel.bytes)!;
    formats = p.join(folder.path, 'formats');
  });
  tearDown(() => own.close());

  /// The Files screen, with [toLabel] waiting to have its columns labelled.
  Future<App> pumpLabels(
    WidgetTester tester, {
    Brightness? brightness,
    Safety? safety,
    Size size = const Size(Sizes.windowWidth, Sizes.windowHeight),
  }) => pumpApp(
    tester,
    own,
    place: FilesPlace(toLabel: toLabel),
    link: LedgerDesk(own, folder: FormatsFolder(formats)),
    brightness: brightness ?? Brightness.light,
    safety: safety,
    size: size,
  );

  /// Chooses [choice] from the menu called [label].
  Future<void> choose(WidgetTester tester, String label, String choice) async {
    await tester.tap(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is Semantics && (widget.properties.label ?? '').startsWith('$label: '),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(MenuItemButton), matching: find.text(choice)).last,
    );
    await tester.pumpAndSettle();
  }

  /// Waits for an import that a button started, which reads real files.
  Future<void> untilImported(WidgetTester tester, App app) async {
    for (var i = 0; i < 200 && app.imports.progress != null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }
    await pumpPages(tester);
  }

  /// Everything the file itself can't say: the name of the bank and how its dates read.
  Future<void> sayTheRest(WidgetTester tester) async {
    await tester.enterText(find.byType(EditableText).first, 'Harbour Trust');
    await tester.pumpAndSettle();
    await choose(tester, 'How the dates are written', '02/11/2030 is 2 Nov 2030');
  }

  testApp('shows the file as it is, with a word on each column', (tester) async {
    await pumpLabels(tester);
    expect(find.text('Label the columns'), findsOne);
    expect(find.byType(LinesView), findsOne);

    // What the bank wrote, as it wrote it.
    expect(
      find.descendant(of: find.byType(LinesView), matching: find.text('Harbour Trust Bank')),
      findsOne,
    );
    expect(find.text('Salary — Lantern Labs'), findsOne);
    expect(find.text('Running Balance'), findsWidgets);

    // A word above each of the five columns, guessed from what is in them.
    expect(find.byType(ChoiceMenu<ColumnLabel>), findsNWidgets(5));
    for (final word in ['Date', 'What it was', 'Money out', 'Money in', 'Balance']) {
      expect(find.text(word), findsWidgets, reason: word);
    }

    // The name of the bank is the first thing to look at, and has the keyboard.
    final bank = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(bank.controller.text, 'Harbour Trust Bank', reason: 'the file says it above the names');
    expect(bank.focusNode.hasFocus, isTrue);
  });

  testApp('says what is still needed, and nothing is read until it is there', (tester) async {
    await pumpLabels(tester);
    await tester.enterText(find.byType(EditableText).first, '');
    await tester.pumpAndSettle();
    expect(find.text('Still to say'), findsOne);
    expect(find.text('Write the name of the bank.'), findsOne);
    expect(
      find.text('Say how the dates are written, with the year in them.'),
      findsOne,
      reason: 'every day in the file is below the 13th',
    );
    expect(
      find.text('The dates could be read in more than one way, so say which is right.'),
      findsOne,
    );
    expect(find.text('Import these rows'), findsNothing);
  });

  testApp('shows the rows and that they add up, and imports them when asked', (tester) async {
    final app = await pumpLabels(tester);
    await sayTheRest(tester);

    expect(find.text('7 rows read'), findsOne);
    expect(find.text('Still to say'), findsNothing);
    // The bank's own balance, reached by the rows.
    expect(find.text('Bank says'), findsOne);
    expect(find.text('5,165.15'), findsWidgets);
    expect(find.textContaining('Nothing is imported until you say so.'), findsOne);
    expect(Directory(formats).existsSync(), isFalse, reason: 'nothing is kept yet');

    await tester.tap(find.text('Import these rows'));
    await untilImported(tester, app);
    expect(find.text('1 account found in 1 file'), findsOne);
    expect(p.basename(Directory(formats).listSync().single.path), startsWith('own.harbour-trust-'));

    await tester.tap(find.text('See the files'));
    await pumpPages(tester);
    // With the last digits of its number, which the file gives.
    expect(find.textContaining('Harbour Trust'), findsWidgets);
    expect(app.places.current, isA<FilesPlace>());
  });

  testApp('a word on the wrong column shows that the rows don’t add up', (tester) async {
    await pumpLabels(tester);
    await sayTheRest(tester);
    expect(find.text('7 rows read'), findsOne);

    // Money in and money out the other way round.
    await choose(tester, 'Column 3, Paid Out', 'Money in');
    expect(find.text('Only one column can hold money in, and you have marked 2.'), findsNothing);
    await choose(tester, 'Column 4, Paid In', 'Money out');
    expect(find.textContaining('missing'), findsWidgets);
    expect(find.text('Bank says'), findsOne);
    expect(find.text('Import these rows'), findsOne, reason: 'the person may still import it');
  });

  testApp('the line with the names can be another one', (tester) async {
    await pumpLabels(tester);
    await sayTheRest(tester);
    await choose(tester, 'Which line has the names of the columns', 'No line has the names');
    // Without a line of names the columns are numbered, and this file can't be read at all.
    expect(find.text('Column 1'), findsWidgets);
    expect(
      find.text(
        'Nothing could be read from this file with these words on its columns. Look again at the '
        'line with the names of the columns, and at what each column holds.',
      ),
      findsOne,
    );

    // Saying which line has them again reads it as before, and says nothing about formats.
    await choose(tester, 'Which line has the names of the columns', 'Names are on line 4');
    expect(find.text('7 rows read'), findsOne);
    expect(find.textContaining('format'), findsNothing);
  });

  group('a file whose columns the bank has changed', () {
    setUp(() {
      toLabel = TableFile.of(
        'card.csv',
        utf8.encode('''
Account Number:,1111222233334444,SGD,,,
Account Type:,EXAMPLE CARD,,,,
Statement Date:,12 Mar 2030,,,,
Statement Balance:,55.25,SGD,,,
Posting Date,Bought On,Description,Transaction Amount(Local),Status
12 MAR 2030,11 MAR 2030,EXAMPLE CASHBACK,-4.75,Posted
15 FEB 2030,13 FEB 2030,EXAMPLE CAFE SINGAPORE,20.00,Posted
12 MAR 2030,09 MAR 2030,INVENTED BOOKS LONDON,40.00,Posted
13 MAR 2030,12 MAR 2030,INVENTED TAXI,9.00,Pending
Total of page 1,,,55.25
'''),
      )!;
    });

    testApp('has its words already, and asks only to look at them', (tester) async {
      final app = await pumpLabels(tester);
      expect(find.text('UOB seems to have changed this file'), findsOne);
      expect(find.textContaining('New: Bought On, Status.'), findsOne);
      expect(find.textContaining('Not there any more: Trans Date.'), findsOne);
      expect(find.text('3 rows read'), findsOne);

      expect(find.textContaining('Line 10 isn’t read: Total of page 1'), findsOne);
      await tester.tap(find.text('Leave out lines like it'));
      await tester.pumpAndSettle();
      expect(find.textContaining('isn’t read'), findsNothing);

      await tester.tap(find.text('Import these rows'));
      await untilImported(tester, app);
      expect(find.text('1 account found in 1 file'), findsOne);
    });

    testApp('shows none of its amounts while they are hidden', (tester) async {
      final semantics = tester.ensureSemantics(), safety = Safety.passing();
      await pumpLabels(tester, safety: safety);
      Iterable<String> amounts() =>
          wordsOn(tester)
              .where((text) => ['55.25', '4.75', '20.00', '40.00', '9.00'].any(text.contains));
      expect(amounts(), isNotEmpty);
      safety.hidesAmounts = true;
      await tester.pumpAndSettle();
      expect(amounts(), isEmpty);
      expect(find.text('Line 10 isn’t read'), findsOne);
      semantics.dispose();
    });

    testApp('can be another kind of file after all', (tester) async {
      await pumpLabels(tester);
      await tester.tap(find.text('This is another kind of file'));
      await tester.pumpAndSettle();
      expect(find.text('UOB seems to have changed this file'), findsNothing);
      expect(find.text('Write the name of the bank.'), findsOne);
      expect(find.text('Account 1111222233334444'), findsOne);
      expect(find.text('Statement Balance 55.25'), findsOne);
      await choose(tester, 'Which number is that of the account', 'No account number');
      expect(find.text('Account 1111222233334444'), findsNothing);
    });

    // The second has both parts at the right of the table, and is as low.
    for (final width in [Sizes.leastWidth, Sizes.windowWidth]) {
      testApp('fits the lowest window at a width of $width, up to the import', (tester) async {
        final app = await pumpLabels(tester, size: Size(width, Sizes.leastHeight));
        expect(tester.takeException(), isNull);
        expect(find.text('UOB seems to have changed this file').hitTestable(), findsOne);
        expect(find.text('3 rows read').hitTestable(), findsOne);
        expect(find.text('EXAMPLE CASHBACK').hitTestable(), findsWidgets);
        await tester.tap(find.text('Import these rows').hitTestable());
        await untilImported(tester, app);
        expect(find.text('1 account found in 1 file'), findsOne);
      });
    }
  });

  testApp('“Not now” leaves without keeping anything', (tester) async {
    final app = await pumpApp(tester, own, place: const FilesPlace());
    app.places.open(FilesPlace(toLabel: toLabel));
    await tester.pumpAndSettle();
    expect(find.text('Label the columns'), findsOne);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Label the columns'), findsNothing);
    expect(Directory(formats).existsSync(), isFalse);
  });

  testApp('a PDF that can’t be read has no columns to label', (tester) async {
    final app = await pumpApp(tester, own);
    final letter = File(p.join(folder.path, 'letter.pdf'))
      ..writeAsStringSync('%PDF-1.4 and nothing else');
    await runImport(tester, app, [letter.path]);
    expect(find.text('letter.pdf'), findsOne);
    expect(find.text('Label the columns'), findsNothing);
  });

  testApp('a question about a new layout leads to labelling the columns', (tester) async {
    final app = await pumpApp(tester, own, link: LedgerDesk(own, folder: FormatsFolder(formats)));
    // As from Mail, so the file is gone when its columns are labelled.
    await runImport(tester, app, [path], copies: [path]);
    expect(File(path).existsSync(), isFalse);
    expect(find.text('Is this from Harbour Trust Bank?'), findsOne);

    await tester.tap(find.text('No, show the columns'));
    await tester.pumpAndSettle();
    expect(find.byType(LinesView), findsOne);
    await sayTheRest(tester);
    await tester.tap(find.text('Import these rows'));
    await untilImported(tester, app);
    expect(find.text('1 account found in 1 file'), findsOne);
  });

  testApp('the arrow keys walk from one column to the next', (tester) async {
    await pumpLabels(tester);
    final menus = find.byType(ChoiceMenu<ColumnLabel>);

    /// Whether the keyboard is on the menu of the column at [at].
    bool isFocused(int at) {
      final on = tester.binding.focusManager.primaryFocus?.context;
      return on != null &&
          find
              .descendant(
                of: menus.at(at),
                matching: find.byElementPredicate((element) => element == on),
              )
              .evaluate()
              .isNotEmpty;
    }

    // Escape closes the menu of the first column and leaves the keyboard on it.
    await tester.tap(menus.first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(isFocused(0), isTrue, reason: 'the first column');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(isFocused(1), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(isFocused(0), isTrue);

    // Return opens the one that has the keyboard, and a word can be chosen without the mouse.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(MenuItemButton), matching: find.text('Balance')),
      findsOne,
    );
  });
}
