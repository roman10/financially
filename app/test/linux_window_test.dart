import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/shell/sidebar.dart';
import 'package:pursefolk/src/shell/window_menu.dart';
import 'package:pursefolk/src/shell/with_sidebar.dart';

import 'support.dart';

/// What is another way on Linux than on the Mac.
void main() {
  /// What the window was asked for.
  final asked = <String>[];

  void testWindow(String name, Future<void> Function(WidgetTester) body) =>
      testLinux(name, (tester) async {
        asked.clear();
        final messenger = tester.binding.defaultBinaryMessenger;
        const window = MethodChannel('pursefolk/window');
        messenger.setMockMethodCallHandler(window, (call) async {
          asked.add(call.method);
          return call.method.startsWith('choose') ? const <String>[] : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(window, null));
        await body(tester);
      });

  Ledger ledger([Ledger? ledger]) {
    final it = ledger ?? Ledger.inMemory();
    addTearDown(it.close);
    return it;
  }

  Finder button() => find.bySemanticsLabel('Menu');
  Finder item(String label) => find.widgetWithText(MenuItemButton, label);

  /// Opens the menu, and in it [menu], with a mouse.
  Future<void> open(WidgetTester tester, String menu) async {
    await tester.tap(button(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    if (menu != 'File') await tester.tap(find.widgetWithText(SubmenuButton, menu));
    await tester.pumpAndSettle();
  }

  testWindow('nothing moves the window, and the menu stays without the sidebar', (tester) async {
    final layout = WindowLayout();
    await pumpApp(tester, ledger(demoLedger()), layout: layout);
    expect(find.byType(PlatformMenuBar), findsNothing);
    final place = tester.getRect(button());

    layout.isSidebarHidden = true;
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(tester.getRect(button()), place);
    final title = find.descendant(of: find.byType(TopBar), matching: find.text('Overview'));
    expect(tester.getTopLeft(title).dx, greaterThan(place.right));
    expect(tester.getCenter(title).dy, closeTo(place.center.dy, 1));
    await tester.dragFrom(const Offset(400, 10), const Offset(40, 40));
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, isEmpty);
  });

  testWindow('a click in the menu does it, and shows the keys', (tester) async {
    final app = await pumpApp(tester, ledger(demoLedger()));
    await open(tester, 'View');
    expect(find.text('Ctrl+7'), findsOne);
    expect(find.text('Alt+Left'), findsOne);
    expect(find.text('F9'), findsOne);
    await tester.tap(item('Files'));
    await tester.pumpAndSettle();
    expect(app.places.section, Section.files);
    expect(find.byType(MenuItemButton), findsNothing);
  });

  testWindow('all of it can be reached with the keyboard, which Escape gives back', (tester) async {
    final app = await pumpApp(tester, ledger(demoLedger()), place: const TransactionsPlace());
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    expect(app.search.hasFocus, isTrue);
    await pressKeys(tester, const SingleActivator(LogicalKeyboardKey.f10));
    expect(find.byType(SubmenuButton), findsNWidgets(3));
    expect(item('New Entry'), findsOne);
    for (var i = 0; i < 2 && find.byType(SubmenuButton).evaluate().isNotEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    expect(find.byType(SubmenuButton), findsNothing);
    expect(app.search.hasFocus, isTrue);

    await pressKeys(tester, const SingleActivator(LogicalKeyboardKey.f10));
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(app.places.section, Section.overview);
  });

  testWindow('Select All, Copy and Paste are for the field that was typed in', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      switch (call.method) {
        case 'Clipboard.setData':
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        case 'Clipboard.getData':
          return {'text': copied};
        case 'Clipboard.hasStrings':
          return {'value': copied != null};
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final app = await pumpApp(tester, ledger(demoLedger()), place: const TransactionsPlace());
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(SearchField), 'kopi');
    await tester.pumpAndSettle();
    for (final label in ['Select All', 'Copy', 'Paste', 'Paste']) {
      await open(tester, 'Edit');
      await tester.tap(item(label));
      await tester.pumpAndSettle();
      expect(app.search.hasFocus, isTrue, reason: label);
    }
    expect(copied, 'kopi');
    // The first replaced what was chosen, and the second came after it.
    expect(find.text('kopikopi'), findsOne);
  });

  testWindow('Ctrl+Q and Ctrl+W close the window, also over About', (tester) async {
    await pumpApp(tester, ledger());
    await pressCommand(tester, LogicalKeyboardKey.keyW);
    expect(asked, ['close']);
    await tester.tap(button());
    await tester.pumpAndSettle();
    await tester.tap(item('About $appName'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Copyright © 2026 Pursefolk'), findsOne);
    await pressCommand(tester, LogicalKeyboardKey.keyQ);
    expect(asked, ['close', 'close']);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Copyright'), findsNothing);
  });

  testWindow('files and folders are asked for apart', (tester) async {
    await pumpApp(tester, ledger());
    await tester.tap(find.text('Choose files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose folders'));
    await tester.pumpAndSettle();
    menus(tester)['Import…']!.act!();
    menus(tester)['Import Folders…']!.act!();
    await tester.pumpAndSettle();
    expect(asked, ['chooseFiles', 'chooseFolders', 'chooseFiles', 'chooseFolders']);
  });

  testWindow('the menu can be used in the smallest window', (tester) async {
    await pumpApp(
      tester,
      ledger(demoLedger()),
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    await open(tester, 'View');
    expect(tester.takeException(), isNull);
    expect(tester.getRect(item('Reset Panel Widths')).bottom, lessThan(Sizes.leastHeight));
    expect(find.byType(WindowMenu), findsOne);
  });

  testApp('the sidebar is as high as the window, also while nothing is in it', (tester) async {
    await tester.pumpWidget(
      Pursefolk(
        home: WithSidebar(
          layout: WindowLayout(),
          sidebar: const Sidebar(null),
          child: const SizedBox.expand(),
        ),
      ),
    );
    expect(tester.getSize(find.byType(Sidebar)).height, tester.getSize(find.byType(Row)).height);
    expect(tester.getSize(find.byType(Sidebar)).height, greaterThan(300));
  });
}
