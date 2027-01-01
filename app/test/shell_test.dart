import 'dart:io';
import 'dart:ui' show SemanticsFlag, Tristate;

import 'package:pursefolk/src/parts/toast_view.dart';
import 'package:pursefolk/src/shell/sidebar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  testApp('the sidebar opens the screens, and says how much there is to review', (tester) async {
    final app = await pumpApp(tester, demo);
    expect(app.places.section, Section.overview);
    // The same number as on the overview.
    expect(find.bySemanticsLabel('Review, 18 questions'), findsOne);
    expect(find.text('18 questions to review'), findsOne);

    await tester.tap(find.bySemanticsLabel(RegExp(r'^Review, \d+ questions$')));
    await tester.pumpAndSettle();
    expect(app.places.section, Section.review);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('^Review, '))),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
  });

  testApp('the sidebar, the menu and the keys have one order, with a gap between groups', (
    tester,
  ) async {
    final app = await pumpApp(tester, demo);
    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
    ];
    expect([...Section.main, Section.devices, Section.agents, Section.yearEnd], Section.values);
    expect(
      find.descendant(of: find.byType(Sidebar), matching: find.text('Year end')),
      findsNothing,
      reason: 'Only a business has it.',
    );
    expect(menus(tester).keys, isNot(contains('Year end')));
    expect(Section.main.map((section) => section.title), [
      ...['Overview', 'Accounts', 'Investments', 'Reports'],
      ...['Review', 'Transactions'],
      ...['Files', 'Prices'],
    ]);
    for (final (i, section) in Section.main.indexed) {
      await pressCommand(tester, digits[i]);
      expect(app.places.section, section);
    }

    final rows = [for (final section in Section.main) tester.getRect(sidebarRow(section))];
    expect(
      [for (var i = 1; i < rows.length; i++) rows[i].top - rows[i - 1].bottom],
      [2, 2, 2, 14, 2, 14, 2],
    );
  });

  testApp('the open screen stands out in the sidebar, in the dark too', (tester) async {
    for (final (brightness, color) in [
      (Brightness.light, Tones.light.paper),
      (Brightness.dark, Tones.dark.chosen),
    ]) {
      await pumpApp(tester, demo, brightness: brightness);
      Color? behind(Section section) =>
          (tester.widget<DecoratedBox>(sidebarRow(section)).decoration as BoxDecoration).color;
      expect(behind(Section.overview), color);
      expect(behind(Section.accounts), isNull);
    }
  });

  testApp('the keyboard reaches every screen and what is on it', (tester) async {
    final app = await pumpApp(tester, demo);
    await pressCommand(tester, LogicalKeyboardKey.digit7);
    expect(app.places.section, Section.files);

    // Without a click, straight on to the next file.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(app.places.current, isA<FilesPlace>().having((p) => p.fileId, 'fileId', isNotNull));

    // After the last thing on a screen comes the sidebar.
    await pressCommand(tester, LogicalKeyboardKey.digit5);
    final overview = find.bySemanticsLabel('Overview').first;
    bool isThere() => tester.getSemantics(overview).flagsCollection.isFocused == Tristate.isTrue;
    for (var i = 0; i < 100 && !isThere(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(app.places.section, Section.overview);
  });

  testApp('places keep what was chosen, and lead back', (tester) async {
    final app = await pumpApp(tester, demo);
    const groceries = TransactionsPlace(filter: TransactionFilter(category: 'Expenses:Groceries'));
    app.places.open(groceries);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pearl Minimart'), findsWidgets);
    expect(find.textContaining('Sunbird'), findsNothing);

    await pressCommand(tester, LogicalKeyboardKey.digit1);
    await pressCommand(tester, LogicalKeyboardKey.digit6);
    expect(app.places.current, groceries);
    await pressCommand(tester, LogicalKeyboardKey.digit6);
    expect(app.places.current, Section.transactions.start);
    await pressKeys(tester, CommandKey.back);
    expect(app.places.current, groceries);
    await pressKeys(tester, CommandKey.back);
    expect(app.places.section, Section.overview);
  });

  testApp('Find goes to the search field, and New Entry to its line', (tester) async {
    final app = await pumpApp(tester, demo);
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    expect(app.places.section, Section.transactions);
    expect(app.search.hasPrimaryFocus, isTrue);

    await tester.enterText(find.byType(SearchField), 'kopi');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('kopi'), findsNothing);

    await pressCommand(tester, LogicalKeyboardKey.keyN);
    expect(find.text('4.50 kopi cash'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('4.50 kopi cash'), findsNothing);
  });

  testApp('a field to type in has nothing else of the screen in it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final fields = find.semantics.byFlag(SemanticsFlag.isTextField).evaluate();
    final field = fields.singleWhere((field) => field.label.contains('Search'));
    expect(field.label, 'Search');
    expect(field.childrenCount, 0);
    semantics.dispose();
  });

  testApp('an empty ledger asks for files, and has nowhere else to go', (tester) async {
    final empty = Ledger.inMemory();
    addTearDown(empty.close);
    final app = await pumpApp(tester, empty);
    expect(find.text('Drop your statements here'), findsOne);
    expect(find.text('Your first import'), findsOne);
    expect(find.text('Overview'), findsNothing);
    expect(menus(tester)['Overview']!.act, isNull);
    expect(menus(tester)['Import…']!.act, isNotNull);

    // What arrives changes the window by itself.
    await app.ledger.change(const _Lunch());
    await tester.pumpAndSettle();
    expect(find.text('Drop your statements here'), findsNothing);
    expect(find.text('Overview'), findsWidgets);
  });

  testApp('a change says what it did, and can be taken back in the message and the menu', (
    tester,
  ) async {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const TransactionsPlace());
    expect(menus(tester)['Undo']!.act, isNull);

    await app.ledger.change(const _Lunch());
    await tester.pumpAndSettle();
    expect(find.text('Lunch added'), findsOne);
    expect(find.text('Lunch'), findsWidgets);
    expect(menus(tester).keys, contains('Undo “Add lunch”'));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Took back “Add lunch”'), findsOne);
    expect(find.text('Lunch'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsWidgets);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(find.text('Lunch'), findsNothing);

    // It goes by itself, but not from under the pointer.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.textContaining('Took back')));
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.textContaining('Took back'), findsOne);
    await mouse.moveTo(Offset.zero);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.textContaining('Took back'), findsNothing);
    await mouse.removePointer();
  });

  testApp('a message that appears under a pointer lying still goes by itself', (tester) async {
    final app = await pumpApp(tester, demo);
    app.toasts.show('Read again');
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final place = tester.getCenter(find.text('Read again'));
    app.toasts.dismiss();
    await tester.pumpAndSettle();
    await mouse.addPointer(location: place);
    await tester.pumpAndSettle();

    app.toasts.show('Read again');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);
  });

  testApp('a message goes even if nobody says that the pointer left it', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final app = await pumpApp(tester, demo);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    Future<void> showUnderPointer() async {
      app.toasts.show('Read again');
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(find.text('Read again')));
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Read again'), findsOne);
    }

    await showUnderPointer();
    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);

    // Sooner if another app comes to the front.
    await mouse.moveTo(Offset.zero);
    await showUnderPointer();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);
  });

  testApp('a message can be dismissed without doing what it offers', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    var undone = 0;
    Future<void> show() async {
      app.toasts.show('Read again', [('Undo', () => undone++)]);
      await tester.pumpAndSettle();
      expect(find.text('Read again'), findsOne);
    }

    await show();
    await tester.tap(find.bySemanticsLabel('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);

    await show();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);

    // What has the focus gets the key first.
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(SearchField), 'kopi');
    await tester.pumpAndSettle();
    await show();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('kopi'), findsNothing);
    expect(find.text('Read again'), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Read again'), findsNothing);
    expect(undone, 0);
  });

  testApp('⌘Z in a field takes back what was typed there, and not a change', (tester) async {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger, place: const TransactionsPlace());
    await app.ledger.change(const _Lunch());
    await tester.pumpAndSettle();
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(SearchField), 'kopi');
    await tester.pump(const Duration(seconds: 1));
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    menus(tester)['Undo “Add lunch”']!.act!();
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsWidgets);
  });

  testApp('what can’t be done says why, and stays until it was read', (tester) async {
    final app = await pumpApp(tester, demo);
    expect(await app.ledger.change(const _Refused()), isNull);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Give an amount.'), findsOne);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Give an amount.'), findsNothing);
    expect(find.byType(ToastView), findsOne);
  });

  testApp('files can be dropped anywhere', (tester) async {
    final app = await pumpApp(tester, demo);
    Future<void> tell(String method, Object arguments) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'desktop_drop',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    double shown() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity;
    expect(shown(), 0);
    // Over the sidebar.
    await tell('entered', [40.0, 300.0]);
    expect(shown(), 1);
    await tester.runAsync(
      () => tell('performOperation_macos', [
        {'path': '/a/bill.pdf', 'isDirectory': false},
        {'path': '/a/2030', 'isDirectory': true},
      ]),
    );
    // They are looked for on the disk.
    for (var i = 0; i < 100 && app.imports.progress != null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(shown(), 0);
    expect(app.places.section, Section.files);
    expect(find.text('2 files not read'), findsOne);

    // Mail and browsers give copies, which mustn't stay on the disk as they are.
    final folder = Directory.systemTemp.createTempSync('drops');
    addTearDown(() => folder.deleteSync(recursive: true));
    final own = File('${folder.path}/own.csv')..writeAsStringSync('Item,Count\n');
    final copy = File('${folder.path}/copy.csv')..writeAsStringSync('Item,Count\n');
    await tell('entered', [40.0, 300.0]);
    await tester.runAsync(() async {
      await tell('performOperation_macos', [
        {'path': own.path, 'isDirectory': false, 'fromPromise': false},
        {'path': copy.path, 'isDirectory': false, 'fromPromise': true},
      ]);
      for (var i = 0; i < 100 && copy.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(copy.existsSync(), isFalse);
    expect(own.existsSync(), isTrue);
    expect(find.text('2 files not read'), findsOne);
  });

  testApp('it fits the smallest window', (tester) async {
    for (final section in Section.values) {
      await pumpApp(
        tester,
        demo,
        place: section.start,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      );
      expect(tester.takeException(), isNull, reason: section.title);
    }
  });
}

class _Lunch extends LedgerChange<Message> {
  const _Lunch();
  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    now.ledger.enter('Add lunch', lunch);
    return Message('Lunch added', undo: lastChange(now.ledger)!.batchId);
  }
}

class _Refused extends LedgerChange<Message> {
  const _Refused();
  @override
  Message make(LedgerNow now, void Function(Object) tell) =>
      throw const FormatException('Give an amount.');
}
