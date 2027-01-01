import 'dart:async';
import 'dart:convert';

import 'package:pursefolk/src/files/password_question.dart';
import 'package:pursefolk/src/files/pages_view.dart';
import 'package:pursefolk/src/files/row_list.dart';
import 'package:pursefolk/src/files/table_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../packages/importer/test/pdf_test.dart' show cards;
import 'files_support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  /// The files of an account, newest first.
  Future<List<FileInList>> filesOf(App app, String title) async => [
    for (final file in await app.ledger.ask(const FilesQuery()))
      if (file.title == title) file,
  ];
  Finder chosenRow(String label) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        (widget.properties.selected ?? false) &&
        (widget.properties.label ?? '').contains(label),
  );

  Matcher isAt(String fileId, [int? line]) => isA<FilesPlace>()
      .having((place) => place.fileId, 'fileId', fileId)
      .having((place) => place.line, 'line', line);

  /// The page of a PDF with only one.
  final paper = find.descendant(
    of: find.byType(PagesView),
    matching: find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter != null),
  );

  testApp('the file that needs somebody comes first, with what is missing', (tester) async {
    await pumpApp(tester, demo, place: const FilesPlace());
    expect(find.text('Needs you'), findsOne);
    expect(find.text('S\$1,173.00 missing'), findsOne);
    expect(
      tester.getSemantics(chosenRow('UOB card')),
      isSemantics(
        label: 'UOB card •••• 4417, PDF, 15 Nov to 29 Nov, S\$1,173.00 missing',
        isButton: true,
        isSelected: true,
        isFocused: true,
        hasTapAction: true,
      ),
    );
    for (final (label, amount) in [
      ('Last bill', '552.96'),
      ('Charges', '275.45'),
      ('Paid, refunded', '520.21'),
      ('Your rows', '308.20'),
      ('Bank says', '1,481.20'),
    ]) {
      expect(find.text(label), findsOne);
      expect(find.text(amount), findsOne, reason: label);
    }
    expect(find.textContaining('is missing.', findRichText: true), findsOne);
    final tick = find.byWidgetPredicate(
      (widget) => widget is GlyphIcon && widget.glyph == Glyph.tick && widget.size == 18,
    );
    expect(tick, findsNothing);
    await tester.tap(find.text('PDF, 15 Oct to 12 Nov'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Proven.', findRichText: true), findsOne);
    expect(tick, findsOne);
  });

  testApp('the keyboard goes through the files, then the rows, and opens one', (tester) async {
    final app = await pumpApp(tester, demo, place: const FilesPlace());
    final files = await app.ledger.ask(const FilesQuery());
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    final first = files.firstWhere((file) => !file.state.needsYou);
    expect(app.places.current, isAt(first.id));
    await press(LogicalKeyboardKey.end);
    expect(app.places.current, isAt(files.last.id));
    expect(chosenRow(files.last.title).hitTestable(), findsOne, reason: 'it scrolls along');
    await press(LogicalKeyboardKey.home);
    await press(LogicalKeyboardKey.arrowDown);

    // Past “Enlarge”, “Take back import” and whose the account is, which is above the rows.
    for (var i = 0; i < 4; i++) {
      await press(LogicalKeyboardKey.tab);
    }
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    final FileShown(:rows) = (await app.ledger.ask(FileQuery(first.id)))!;
    final row = rows.elementAt(1);
    expect(app.places.current, isAt(first.id, row.line));
    final said = tester.getSemantics(chosenRow('${row.title}, ${row.purpose}'));
    expect(said, isSemantics(isSelected: true, isFocused: true));
    expect(said.label, endsWith(', ${row.amount}'));

    await press(LogicalKeyboardKey.enter);
    expect(
      app.places.current,
      isA<TransactionsPlace>().having((place) => place.entryId, 'entryId', row.entryId),
    );
    app.places.back();
    await tester.pumpAndSettle();
    expect(app.places.current, isAt(first.id, row.line));
    expect(chosenRow(row.title), findsWidgets);
    // From there it goes on through the rows, and not through the files.
    await press(LogicalKeyboardKey.arrowDown);
    expect(app.places.current, isAt(first.id, rows.elementAt(2).line));
  });

  testApp('other screens open a file at a line, which is marked and in sight', (tester) async {
    final app = await pumpApp(
      tester,
      demo,
      // Too low for a whole page.
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    // Of each kind of source, the last row.
    for (final title in ['UOB One', 'UOB card •••• 4417', 'OCBC securities •••• 4567']) {
      final file = (await filesOf(app, title)).last;
      final FileShown(:rows, :source) = (await app.ledger.ask(FileQuery(file.id)))!;
      app.places.open(FilesPlace(fileId: file.id, line: rows.last.line));
      await pumpPages(tester);
      final lines = find.descendant(
        of: find.byType(LinesView),
        matching: find.byWidgetPredicate(
          (widget) => switch (widget) {
            DecoratedBox(decoration: BoxDecoration(:final color)) => color == Tones.mark,
            _ => false,
          },
        ),
      );
      if (source is PagesSource) {
        expect(tester.renderObject(paper), paints..rect(color: Tones.mark));
        final at = tester.getRect(paper), view = tester.getRect(find.byType(PagesView));
        final PagePlace(:top, :bottom) = rows.last.places.first;
        expect(at.top + top * at.height, greaterThan(view.top));
        expect(at.top + bottom * at.height, lessThan(view.bottom));
      } else {
        // A row about shares takes two lines.
        expect(lines.hitTestable(), title.startsWith('OCBC') ? findsNWidgets(2) : findsOne);
      }
      expect(find.byWidgetPredicate((w) => w is Highlight && w.isOn), findsOne);
    }
  });

  testApp('a click on a line of the file chooses its row', (tester) async {
    final app = await pumpApp(tester, demo);
    final table = (await filesOf(app, 'UOB One')).first;
    app.places.open(FilesPlace(fileId: table.id));
    await tester.pumpAndSettle();
    final FileShown(:rows) = (await app.ledger.ask(FileQuery(table.id)))!;
    final row = rows.elementAt(3);
    await tester.tap(
      find.descendant(
        of: find.byType(LinesView),
        matching: find.bySemanticsLabel(RegExp(r'^26 Nov 2030, Inward Credit')),
      ),
    );
    await tester.pumpAndSettle();
    expect(app.places.current, isAt(table.id, row.line));

    final page = (await filesOf(app, 'UOB card •••• 4417')).first;
    app.places.open(FilesPlace(fileId: page.id));
    await pumpPages(tester);
    final shown = (await app.ledger.ask(FileQuery(page.id)))!;
    final PagePlace(:left, :top, :bottom) = shown.rows.elementAt(4).places.first;
    expect(find.bySemanticsLabel('Page 1 of 1'), findsOne);
    final at = tester.getRect(paper);
    await tester.tapAt(
      at.topLeft + Offset((left + 0.01) * at.width, (top + bottom) / 2 * at.height),
    );
    await tester.pumpAndSettle();
    expect(app.places.current, isAt(page.id, shown.rows.elementAt(4).line));
  });

  group('importing', () {
    late Ledger own;
    setUp(() => own = Ledger.inMemory());
    tearDown(() => own.close());

    testApp('the first import shows how far it is and what came of it', (tester) async {
      final app = await pumpApp(tester, own);
      final folder = writeFiles([...Demo().files.take(20), ...Demo().others]);
      await runImport(tester, app, [folder.path], until: 7);
      expect(find.text('7 of 22 files read'), findsOne);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Import')),
        isSemantics(label: 'Import', value: '31%'),
      );
      // Another drop doesn't get lost without a word.
      await app.imports.take(TakenFiles([folder.path]));
      await tester.pumpAndSettle();
      expect(find.textContaining('still being read'), findsOne);

      await finishImport(tester, app);
      expect(find.textContaining(RegExp(r'^\d accounts found in 20 files$')), findsOne);
      // It is from a year after the last one, and could be somebody else's.
      expect(find.textContaining('don’t go on from Wise'), findsOne);
      expect(find.text('1 file not read'), findsOne);
      expect(app.toasts.shown, isNull, reason: 'it would say the same again');
      expect(find.text('packing-list.csv'), findsOne);
      expect(find.textContaining('doesn’t look like a statement'), findsOne);
      expect(find.bySemanticsLabel(RegExp(r'^DBS •••• 2225, \d files, ')), findsOne);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(app.places.section, Section.overview);

      // What couldn't be read can still be looked up.
      await pressCommand(tester, LogicalKeyboardKey.digit7);
      await tester.tap(find.bySemanticsLabel('1 file couldn’t be read'));
      await tester.pumpAndSettle();
      expect(find.text('packing-list.csv'), findsOne);

      await tester.tap(find.text('Take it back'));
      await pumpPages(tester);
      expect(find.text('Drop your statements here'), findsOne);
      expect(own.entries, isEmpty);
    });

    testApp('an import can be cancelled while it reads, with the button or with Esc', (
      tester,
    ) async {
      final app = await pumpApp(tester, own, place: const TransactionsPlace());
      final folder = writeFiles(Demo().files.take(8));
      for (final withKey in [false, true]) {
        await runImport(tester, app, [folder.path], until: 3);
        expect(app.places.section, Section.files);
        expect(find.widgetWithText(Button, 'Cancel'), findsOne);
        withKey
            ? await tester.sendKeyEvent(LogicalKeyboardKey.escape)
            : await tester.tap(find.text('Cancel'));
        await tester.pump();
        expect(find.text('Cancel'), findsNothing, reason: 'it was heard');
        await finishImport(tester, app);
        expect(app.places.current, isA<TransactionsPlace>());
        expect(app.toasts.shown!.text, 'Nothing was added');
        expect(own.changes.length, 0);
        app.toasts.dismiss();
        await tester.pumpAndSettle();
      }
      // The next one is as ever.
      await runImport(tester, app, [folder.path]);
      expect(find.textContaining('found in 8 files'), findsOne);
    });

    testApp('once it saves, there is no way to cancel it', (tester) async {
      final link = SlowLink(LedgerDesk(own)), app = await pumpApp(tester, own, link: link);
      final folder = writeFiles(Demo().files.take(1));
      Future<void> until(bool Function() isSo) async {
        for (var i = 0; i < 200 && !isSo(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(isSo(), isTrue);
      }

      unawaited(app.imports.take(TakenFiles([folder.path])));
      await tester.pumpAndSettle();
      expect(find.text('Looking for files'), findsOne);
      expect(find.text('Cancel'), findsOne);
      link.release();
      await until(() => link.sent.last is SaveFiles);
      await tester.pump();
      expect(find.text('Putting them together'), findsOne);
      expect(find.text('Cancel'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      link.release();
      await until(() => app.imports.progress == null);
      await tester.pumpAndSettle();
      expect(own.changes.all('file'), hasLength(1));
    });

    testApp('cancelling leaves what was asked before, and the report', (tester) async {
      final link = SlowLink(LedgerDesk(own)), app = await pumpApp(tester, own, link: link);
      Future<void> settle({required int changes}) async {
        for (var i = 0; i < 100; i++) {
          if (changes > 0 && link.sent.isNotEmpty) {
            link.sent.clear();
            link.release();
            changes--;
          }
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump(const Duration(milliseconds: 5));
        }
        await tester.pumpAndSettle();
      }

      unawaited(
        app.imports.take(
          TakenFiles([
            writeFiles([Demo().files.first, locked('cards.pdf', cards, 'kite')]).path,
          ]),
        ),
      );
      await settle(changes: 2);
      expect(find.text('1 file needs a password'), findsOne);
      final report = (app.imports as Imports).report, count = own.changes.length;

      await tester.enterText(
        find.descendant(of: find.byType(PasswordQuestion), matching: find.byType(EditableText)),
        'kite',
      );
      await tester.pump();
      await tester.tap(find.text('Open'));
      await settle(changes: 0);
      expect(find.text('Cancel'), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(changes: 1);
      expect(app.toasts.shown!.text, 'Nothing was added');
      expect((app.imports as Imports).report, same(report));
      expect(find.text('1 file needs a password'), findsOne);
      expect(find.text('Take it back'), findsOne);
      expect(own.changes.length, count);
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });

    testApp('an import of several changes is taken back as a whole', (tester) async {
      final app = await pumpApp(tester, own);
      final books = writeFiles([
        (
          name: 'books.beancount',
          bytes: utf8.encode(
            '2030-01-01 open Assets:Tin SGD\n2030-01-01 open Expenses:Food SGD\n'
            '2030-01-02 * "Bakery"\n  Assets:Tin  -4 SGD\n  Expenses:Food  4 SGD\n',
          ),
        ),
      ]);
      await runImport(tester, app, [
        writeFiles(Demo().files.take(4)).path,
        '${books.path}/books.beancount',
      ]);
      final report = (app.imports as Imports).report!;
      expect(report.batches, hasLength(2));
      expect(report.undo, isNull);
      await tester.ensureVisible(find.text('Take it back'));
      await tester.tap(find.text('Take it back'));
      await pumpPages(tester);
      expect(own.entries, isEmpty);
      expect(own.changes.all('file'), isEmpty);
      expect(app.toasts.shown!.text, 'Everything was taken back');
      expect(find.text('Drop your statements here'), findsOne);
      app.toasts.dismiss();
      await tester.pumpAndSettle();

      // One change can be brought back from the message, as ever.
      await runImport(tester, app, [writeFiles(Demo().files.take(2)).path]);
      await tester.tap(find.text('Take it back'));
      await pumpPages(tester);
      expect(app.toasts.shown!.actions.single.$1, 'Undo');
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });

    testApp('files and whole folders can be chosen together, also after the first', (tester) async {
      final [first, second, third, ...] = Demo().files;
      final folder = writeFiles([first, second]), other = writeFiles([third]);
      var chosen = const <String>[], asked = 0;
      const window = MethodChannel('pursefolk/window');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(window, (call) async {
        if (call.method != 'chooseFiles') return null;
        asked++;
        return chosen;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(window, null));

      final app = await pumpApp(tester, own);
      await tester.tap(find.textContaining('Choose files'));
      await tester.pumpAndSettle();
      expect((asked, app.imports.progress), (1, null), reason: 'nothing was chosen');

      chosen = [folder.path, '${other.path}/${third.name}'];
      await tester.tap(find.textContaining('Choose files'));
      await tester.pump();
      expect(app.imports.progress, isNotNull);
      for (var i = 0; i < 200 && app.imports.progress != null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(r'found in 3 files$')), findsOne);

      chosen = const [];
      await tester.tap(find.text('See the files'));
      await pumpPages(tester);
      await tester.tap(find.text('Import…'));
      await tester.pumpAndSettle();
      expect(asked, 3);
    });

    testApp('nothing readable says why, and leads on without a sidebar', (tester) async {
      final app = await pumpApp(tester, own);
      await runImport(tester, app, [
        writeFiles([Demo().others.last]).path,
      ]);
      expect(find.text('None of it could be read'), findsOne);
      expect(find.text('Choose other files'), findsOne);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Drop your statements here'), findsOne);
    });

    testApp('a file that doesn’t say whose it is asks, and goes where it was told', (tester) async {
      DemoFile hsbc(String name, String rows) => (name: '$name SGD.csv', bytes: utf8.encode(rows));
      final app = await pumpApp(tester, own);
      await runImport(tester, app, [
        writeFiles([
          hsbc('mine', '20/01/2030,KITE CAFE,-30.00,120.00\n05/01/2030,PAY,100.00,150.00\n'),
        ]).path,
      ]);
      final hers = writeFiles([
        hsbc('hers', '25/01/2030,RAIL,-10.00,2890.00\n07/01/2030,PAY,900.00,2900.00\n'),
      ]).listSync().single;
      // A copy that Mail made is deleted at once, and can still be imported once it is answered.
      await runImport(tester, app, [hers.path], copies: [hers.path]);
      expect(hers.existsSync(), isFalse);
      expect(find.text('Which account is this?'), findsOne);
      expect(find.textContaining('don’t go on from HSBC'), findsOne);
      expect(find.text('Choose other files'), findsNothing);

      Future<void> submit() async {
        await tester.runAsync(() async {
          await tester.tap(find.text('Import with these accounts'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await pumpPages(tester);
      }

      await submit();
      expect(own.bankAccounts, hasLength(1), reason: 'it has no answer yet');
      await tester.enterText(find.byType(EditableText), 'Mei');
      await tester.pumpAndSettle();
      await submit();
      expect(find.text('hers SGD.csv'), findsOne);
      expect([for (final state in own.bankAccounts) state.account.label], ['Mei', '']);
      expect(find.text('HSBC Mei'), findsWidgets);
    });

    testApp('a locked file asks for its password, and other questions stay meanwhile', (
      tester,
    ) async {
      final app = await pumpApp(tester, own);
      final asked = [
        (
          name: 'mine SGD.csv',
          bytes: utf8.encode('20/01/2030,KITE CAFE,-30.00,120.00\n05/01/2030,PAY,100.00,150.00\n'),
        ),
        (
          name: 'hers SGD.csv',
          bytes: utf8.encode('25/01/2030,RAIL,-10.00,2890.00\n07/01/2030,PAY,900.00,2900.00\n'),
        ),
      ];
      await runImport(tester, app, [
        writeFiles([locked('cards.pdf', cards, 'kite'), ...asked]).path,
      ]);
      expect(find.text('1 file needs a password'), findsOne);
      final question = find.textContaining('which account is this?');
      final questions = question.evaluate().length;
      expect(questions, isPositive);

      final field = find.descendant(
        of: find.byType(PasswordQuestion),
        matching: find.byType(EditableText),
      );
      Future<void> submit(String password) async {
        await tester.enterText(field, password);
        await tester.pump();
        await tester.runAsync(() async {
          await tester.tap(find.text('Open'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await pumpPages(tester);
      }

      await submit('Kite');
      expect(find.text('That password doesn’t open it.'), findsOne);
      await submit('kite');
      expect(find.byType(PasswordQuestion), findsNothing);
      expect(own.filePasswords, {'kite'});
      expect(question.evaluate(), hasLength(questions));
    });

    testApp('one more file opens by itself, and can be taken back there', (tester) async {
      final [first, second, ...] = Demo().files;
      final app = await pumpApp(tester, own);
      await runImport(tester, app, [
        writeFiles([first]).path,
      ]);
      await runImport(tester, app, [
        writeFiles([second]).path,
      ]);
      expect(find.text(second.name), findsOne);
      expect(find.textContaining('1 file read, with'), findsOne);

      await tester.tap(find.text('Take back import'));
      await pumpPages(tester);
      expect(find.text(second.name), findsNothing);
      expect(find.text(first.name), findsOne, reason: 'the one that is left');
    });

    testApp('a line that wasn’t read is outlined, and can be chosen', (tester) async {
      final app = await pumpApp(tester, own);
      final bill = withoutDays(Demo().files.lastWhere((file) => file.name.startsWith('uob-visa')));
      await runImport(tester, app, [
        writeFiles([bill]).path,
      ]);
      await tester.tap(find.text('See the files'));
      await pumpPages(tester);
      expect(
        tester.renderObject(paper),
        paints..rect(color: Tones.light.gap, style: PaintingStyle.stroke),
      );
      await tester.tap(find.textContaining('This line has no day'));
      await tester.pumpAndSettle();
      expect(tester.renderObject(paper), paints..rect(color: Tones.mark));
    });
  });

  testApp('long names and small windows cut nothing off that matters', (tester) async {
    final own = Ledger.inMemory();
    addTearDown(own.close);
    final long = 'Savings for the house and everything the bank ever adds to it ' * 3;
    final app = await pumpApp(tester, own, size: const Size(Sizes.leastWidth, Sizes.leastHeight));
    await runImport(tester, app, [
      writeFiles([
        (name: '$long.csv', bytes: Demo().files.first.bytes),
        (name: '$long 2.csv', bytes: utf8.encode('Item,Count\nSocks,4\n')),
      ]).path,
    ]);
    await tester.runAsync(() => app.ledger.change(RenameAccount('Assets:DBS:2225', long)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    (app.imports as Imports).closeReport();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Take back import').hitTestable(), findsOne);
    expect(find.text('Bank says').hitTestable(), findsOne);
  });

  testApp('it can be said whose the account of a file is, in the smallest window', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final id = FilesQuery()
        .answer(LedgerNow(ledger))
        .firstWhere((f) => f.title.startsWith('DBS'))
        .id;
    await pumpApp(
      tester,
      ledger,
      place: FilesPlace(fileId: id),
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    await pumpPages(tester);
    await tester.tap(find.text('Say whose account this is'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(
      find.byWidgetPredicate((it) => it is Input && it.label == 'Names'),
      'Mei',
    );
    await tester.tap(find.widgetWithText(Button, 'Add'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final mei = find.widgetWithText(Choice, 'Mei');
    expect(tester.widget<Choice>(mei).isSelected, isTrue);
    // Right below the name of the account, and above its rows.
    final title = FileQuery(id).answer(LedgerNow(ledger))!.parts.single.title;
    final top = tester.getTopLeft(mei).dy;
    expect(top, greaterThan(tester.getTopLeft(find.text(title).last).dy));
    expect(top, lessThan(tester.getTopLeft(find.byType(RowList)).dy));
  });
}
