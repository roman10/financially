import 'package:pursefolk/src/files/import_progress.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/shell/sidebar.dart';
import 'package:pursefolk/src/shell/start.dart';
import 'package:pursefolk/src/shell/window_frame.dart';
import 'package:pursefolk/src/shell/with_sidebar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'files_support.dart';
import 'sharing_support.dart';

const _least = Size(Sizes.leastWidth, Sizes.leastHeight);

/// Where `MainFlutterWindow.swift` puts the window's three buttons, and `WindowMenu` its own.
Rect get _buttons => defaultTargetPlatform == TargetPlatform.macOS
    ? const Rect.fromLTWH(15, 15, 54, 16)
    : const Rect.fromLTWH(12, 17, 30, 31);

/// Under a title bar the app has nothing to move the window by.
List<String> get _dragged => [if (defaultTargetPlatform == TargetPlatform.macOS) 'drag'];

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  /// That nothing to read or to press is under the buttons.
  void expectRoom(WidgetTester tester, String reason) {
    expect(tester.takeException(), isNull, reason: reason);
    for (final kind in [Text, Pressable, EditableText, Image]) {
      for (final element in find.byType(kind).evaluate()) {
        if (element.widget case Pressable(label: 'Menu')) continue;
        final place = tester.getRect(find.byElementPredicate((other) => other == element));
        expect(place.overlaps(_buttons), isFalse, reason: '$reason: ${element.widget} at $place');
      }
    }
  }

  /// What the window was asked for when it is dragged right beside its buttons.
  Future<List<String>> dragBar(WidgetTester tester) async {
    final asked = <String>[];
    const window = MethodChannel('pursefolk/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (call) async {
      asked.add(call.method);
      return null;
    });
    await tester.dragFrom(const Offset(76, 10), const Offset(40, 40));
    await tester.pump(kDoubleTapTimeout);
    messenger.setMockMethodCallHandler(window, null);
    return asked;
  }

  testApp('the menu and its keys hide the sidebar and bring it back, and it is kept', (
    tester,
  ) async {
    final kept = <Map<String, Object>>[];
    final layout = WindowLayout(
      kept: const {'detailWidth': 400},
      keep: (layout) async => kept.add(layout),
    );
    await pumpApp(tester, demo, layout: layout);
    final before = tester.getTopLeft(find.byType(TopBar)).dx;
    expect(before, Sizes.sidebar);
    final item = menus(tester)['Hide Sidebar']!;
    expect(item.keys, CommandKey.sidebar);

    item.act!();
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(tester.getRect(find.byType(TopBar)).width, Sizes.windowWidth);
    expect(menus(tester).keys, isNot(contains('Hide Sidebar')));

    await pressKeys(tester, CommandKey.sidebar);
    expect(find.byType(Sidebar), findsOne);
    expect(menus(tester), contains('Hide Sidebar'));
    await pressKeys(tester, CommandKey.sidebar);
    expect(find.byType(Sidebar), findsNothing);
    expect(kept, [
      {'detailWidth': 400.0, 'isSidebarHidden': true},
      {'detailWidth': 400.0},
      {'detailWidth': 400.0, 'isSidebarHidden': true},
    ]);

    // The next time.
    await pumpApp(tester, demo, layout: WindowLayout(kept: kept.last));
    expect(find.byType(Sidebar), findsNothing);
    menus(tester)['Show Sidebar']!.act!();
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsOne);
  });

  test('only true hides it', () {
    for (final value in [null, false, 1, 'true']) {
      expect(WindowLayout(kept: {'isSidebarHidden': value}).isSidebarHidden, isFalse);
    }
  });

  testApp('the keys change screens without the sidebar, and what is there stays as it was', (
    tester,
  ) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(SearchField), 'kopi');
    await tester.pumpAndSettle();
    await pressKeys(tester, CommandKey.sidebar);
    expect(find.text('kopi'), findsOne);
    expect(app.search.hasPrimaryFocus, isTrue);

    await pressCommand(tester, LogicalKeyboardKey.digit1);
    expect(app.places.section, Section.overview);
    await pressCommand(tester, LogicalKeyboardKey.digit7);
    expect(app.places.section, Section.files);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(app.places.current, isA<FilesPlace>().having((p) => p.fileId, 'fileId', isNotNull));
  });

  testApp('the keyboard goes to the screen if it was in the sidebar, and not into it again', (
    tester,
  ) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    final list = primaryFocus!;
    bool isInSidebar() => primaryFocus?.context?.findAncestorWidgetOfExactType<Sidebar>() != null;
    var last = list;
    for (var i = 0; i < 60 && !isInSidebar(); i++) {
      // The window's buttons come before the sidebar.
      if (primaryFocus!.context!.findAncestorWidgetOfExactType<SidebarButton>() == null &&
          primaryFocus!.debugLabel != 'Menu') {
        last = primaryFocus!;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(isInSidebar(), isTrue);
    await pressKeys(tester, CommandKey.sidebar);
    expect(primaryFocus, last);
    expect(find.bySemanticsLabel(RegExp('^Review, ')), findsNothing);

    // Once around everything.
    var isBack = false;
    for (var i = 0; i < 60 && !isBack; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(primaryFocus!.context!.findAncestorWidgetOfExactType<WindowFrame>(), isNotNull);
      isBack = primaryFocus == list;
    }
    expect(isBack, isTrue);
    await pressCommand(tester, LogicalKeyboardKey.digit2);
    expect(app.places.section, Section.accounts);
  });

  testApp('every screen leaves room for the window’s buttons, and can be moved by its bar', (
    tester,
  ) async {
    for (final size in [_least, const Size(Sizes.windowWidth, Sizes.windowHeight)]) {
      for (final place in [
        for (final section in Section.values) section.start,
        const OwnersPlace(),
      ]) {
        await pumpApp(
          tester,
          demo,
          place: place,
          size: size,
          sharing: PretendedSharing(),
          layout: WindowLayout(kept: const {'isSidebarHidden': true}),
        );
        expectRoom(tester, '$place at $size');
        expect(find.byType(TopBar), findsOne);
        expect(await dragBar(tester), _dragged, reason: '$place');
      }
    }
  });

  testApp('so does a window that has no bar', (tester) async {
    final empty = Ledger.inMemory();
    addTearDown(empty.close);
    for (final (name, sharing) in [
      ('first import', PretendedSharing()),
      (
        'code',
        PretendedSharing()
          ..isAwaiting = true
          ..code = 'pursefolk-test:${'x' * 200}',
      ),
      (
        'trouble',
        PretendedSharing()
          ..isAwaiting = true
          ..trouble = 'Phones can’t connect to this ${ThisDevice.name} now.',
      ),
    ]) {
      await pumpApp(
        tester,
        empty,
        size: _least,
        sharing: sharing,
        layout: WindowLayout(kept: const {'isSidebarHidden': true}),
      );
      expect(find.byType(TopBar), findsNothing);
      expectRoom(tester, name);
      expect(await dragBar(tester), _dragged, reason: name);
      expect(menus(tester)['Show Sidebar']!.act, isNotNull);
    }
  });

  testApp('so does an import, and what came of it', (tester) async {
    final own = Ledger.inMemory();
    addTearDown(own.close);
    final folder = writeFiles(Demo().files.take(2).toList());
    final app = await pumpApp(
      tester,
      own,
      place: const FilesPlace(),
      size: _least,
      layout: WindowLayout(kept: const {'isSidebarHidden': true}),
    );
    final edge = find.descendant(of: find.byType(EmptyState), matching: find.byType(CustomPaint));
    expect(tester.getRect(edge.first).overlaps(_buttons), isFalse);
    await tester.runAsync(() async {
      final done = app.imports.take(TakenFiles([folder.path]));
      await tester.pump();
      expect(find.byType(ImportRunning), findsOne);
      expectRoom(tester, 'import');
      await done;
    });
    await tester.pumpAndSettle();
    expect(find.text('Show my money'), findsOne);
    expectRoom(tester, 'report');
    // Nor when it is scrolled.
    await tester.drag(find.byType(ListView), const Offset(0, -45));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ListView)).overlaps(_buttons), isFalse);
    expect(await dragBar(tester), _dragged);
  });

  testApp('a ledger that can’t be opened still says so, and the sidebar can come back', (
    tester,
  ) async {
    await setUpView(tester, size: _least);
    await tester.pumpWidget(
      Pursefolk(
        home: Start(
          () async => throw const LedgerTrouble('The Keychain is locked.'),
          layout: WindowLayout(kept: const {'isSidebarHidden': true}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The Keychain is locked.'), findsOne);
    expect(find.byType(Sidebar), findsNothing);
    expectRoom(tester, 'trouble');
    expect(await dragBar(tester), _dragged);
    await pressKeys(tester, CommandKey.sidebar);
    expect(find.byType(Sidebar), findsOne);
    expect(find.text('Try again'), findsOne);
  });
}
