import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/shell/sidebar.dart';
import 'package:pursefolk/src/shell/with_sidebar.dart';
import 'package:pursefolk/src/transactions/transaction_detail.dart';
import 'package:pursefolk/src/transactions/transaction_list.dart';

import 'support.dart';

const _least = Size(Sizes.leastWidth, Sizes.leastHeight);

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  /// What was kept, one after the other.
  late List<Map<String, Object>> kept;
  setUp(() => kept = []);
  WindowLayout layoutOf([Map<Object?, Object?> before = const {}]) =>
      WindowLayout(kept: before, keep: (layout) async => kept.add(layout));

  double sidebar(WidgetTester tester) => tester.getSize(find.byType(Sidebar)).width;
  double screen(WidgetTester tester) => tester.getTopLeft(find.byType(TopBar)).dx;
  Finder button() => find.byType(SidebarButton);

  /// Takes hold of the edge. What it moves by after that is from where it was pressed.
  Future<TestGesture> press(WidgetTester tester) async {
    final edge = Offset(sidebar(tester) - 0.5, 400);
    final mouse = await tester.startGesture(edge, kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(10, 0));
    await mouse.moveBy(const Offset(-10, 0));
    await tester.pump();
    return mouse;
  }

  Future<void> drag(WidgetTester tester, double by) async {
    final mouse = await press(tester);
    await mouse.moveBy(Offset(by, 0));
    await mouse.up();
    await tester.pumpAndSettle();
  }

  bool isOnEdge() => primaryFocus?.debugLabel == 'Divider of the sidebar';
  Future<void> tabToEdge(WidgetTester tester) async {
    for (var i = 0; i < 60 && !isOnEdge(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(isOnEdge(), isTrue);
  }

  testApp('the edge goes with the pointer between both ends, and is kept once it is let go', (
    tester,
  ) async {
    await pumpApp(tester, demo, layout: layoutOf());
    expect(sidebar(tester), Sizes.sidebar);
    final mouse = await press(tester);
    await mouse.moveBy(const Offset(40.4, 0));
    await tester.pump();
    expect((sidebar(tester), screen(tester)), (248, 248));
    await mouse.moveBy(const Offset(300, 0));
    await tester.pump();
    expect(sidebar(tester), Sizes.mostSidebar);
    await mouse.moveBy(const Offset(-390.4, 0));
    await tester.pump();
    expect(sidebar(tester), Sizes.leastSidebar);
    expect(kept, isEmpty);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(kept, [
      {'sidebarWidth': 180.0},
    ]);
    await pumpApp(tester, demo, layout: WindowLayout(kept: kept.last));
    expect(sidebar(tester), 180);
  });

  testApp('far to the left it hides the sidebar, which comes back as wide as it was', (
    tester,
  ) async {
    final layout = layoutOf({'sidebarWidth': 260});
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    final mouse = await press(tester);
    await mouse.moveBy(const Offset(-200, 0));
    await tester.pump();
    expect(find.byType(Sidebar), findsNothing);
    expect(screen(tester), 0);
    // Not until it is let go.
    expect(layout.isSidebarHidden, isFalse);
    await mouse.moveBy(const Offset(180, 0));
    await tester.pump();
    expect(sidebar(tester), 240);
    await mouse.moveBy(const Offset(-180, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(kept, [
      {'sidebarWidth': 260.0, 'isSidebarHidden': true},
    ]);
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(sidebar(tester), 260);
  });

  testApp('the keyboard doesn’t go with a sidebar that is dragged away', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    bool isIn<T extends Widget>() =>
        primaryFocus?.context?.findAncestorWidgetOfExactType<T>() != null;
    final list = primaryFocus!;
    // From the screen right into the sidebar.
    Focus.of(
      tester.element(find.descendant(of: find.byType(Sidebar), matching: find.text('Files'))),
    ).requestFocus();
    await tester.pump();
    expect(isIn<Sidebar>(), isTrue);
    await drag(tester, -190);
    expect(find.byType(Sidebar), findsNothing);
    expect(primaryFocus, list);
  });

  testApp('the keys can hide it while its edge is dragged', (tester) async {
    final layout = layoutOf();
    await pumpApp(tester, demo, layout: layout);
    final mouse = await press(tester);
    await mouse.moveBy(const Offset(50, 0));
    await tester.pump();
    await pressKeys(tester, CommandKey.sidebar);
    await mouse.moveBy(const Offset(50, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    await pressKeys(tester, CommandKey.sidebar);
    expect(sidebar(tester), Sizes.sidebar);
    expect(tester.takeException(), isNull);
    expect(layout.sidebarWidth, isNull);
  });

  testApp('a narrow window leaves every screen its room, and doesn’t change what was chosen', (
    tester,
  ) async {
    final layout = layoutOf({'sidebarWidth': 320, 'detailWidth': 560});
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout, size: _least);
    expect(sidebar(tester), Sizes.sidebar);
    expect(tester.getSize(find.byType(TransactionListView)).width, Sizes.leastBesideDetail);
    await drag(tester, 60);
    expect(layout.sidebarWidth, 320);
    expect(kept, isEmpty);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(sidebar(tester), 308);
    tester.view.physicalSize = const Size(1336, 846);
    await tester.pumpAndSettle();
    expect(sidebar(tester), 320);
    expect(tester.takeException(), isNull);
  });

  testApp('nothing overflows with the narrowest and the widest sidebar', (tester) async {
    for (final width in [Sizes.leastSidebar, Sizes.mostSidebar]) {
      for (final size in [_least, const Size(1112, 680), const Size(1336, 846)]) {
        for (final section in Section.values) {
          await pumpApp(
            tester,
            demo,
            place: section.start,
            size: size,
            layout: layoutOf({'sidebarWidth': width}),
          );
          expect(tester.takeException(), isNull, reason: '$section, $width at $size');
        }
      }
    }
  });

  testApp('a double click makes it as wide as usual, and the menu does that to both', (
    tester,
  ) async {
    final layout = layoutOf({'sidebarWidth': 300, 'detailWidth': 400});
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(const Offset(299.5, 400), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect((sidebar(tester), layout.detailWidth), (Sizes.sidebar, 400));

    layout.sidebarWidth = 300;
    await tester.pumpAndSettle();
    kept.clear();
    menus(tester)['Reset Panel Widths']!.act!();
    await tester.pumpAndSettle();
    expect(sidebar(tester), Sizes.sidebar);
    expect(tester.getSize(find.byType(TransactionDetailView)).width, 372);
    expect(kept, [<String, Object>{}]);
    expect(menus(tester)['Reset Panel Widths']!.act, isNull);
  });

  testApp('Tab comes to the edge after the screens, and keys move it', (tester) async {
    await pumpApp(tester, demo, layout: layoutOf());
    await tabToEdge(tester);
    for (final (key, width) in [
      (LogicalKeyboardKey.arrowRight, 224.0),
      (LogicalKeyboardKey.arrowLeft, 208.0),
      (LogicalKeyboardKey.home, 180.0),
      (LogicalKeyboardKey.arrowLeft, 180.0),
      (LogicalKeyboardKey.end, 320.0),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(sidebar(tester), width, reason: '$key');
      expect(isOnEdge(), isTrue);
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle();
    expect(primaryFocus!.context!.findAncestorWidgetOfExactType<Sidebar>(), isNotNull);
  });

  testApp('the keyboard goes to the screen if it was on the edge', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    await tabToEdge(tester);
    await pressKeys(tester, CommandKey.sidebar);
    expect(primaryFocus!.context!.findAncestorWidgetOfExactType<ResizableSplit>(), isNotNull);
  });

  testApp('the button hides the sidebar and brings it back, from the same place', (tester) async {
    final layout = layoutOf();
    final app = await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    final place = tester.getRect(button());
    expect(place, SidebarButton.place);
    expect(find.bySemanticsLabel('Hide Sidebar'), findsOne);
    await tester.tap(button(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(find.bySemanticsLabel('Show Sidebar'), findsOne);
    expect(tester.getRect(button()), place);
    final title = find.descendant(of: find.byType(TopBar), matching: find.byType(Text)).first;
    expect(tester.getTopLeft(title).dx, greaterThan(place.right));
    // Whoever types goes on.
    expect(app.search.hasPrimaryFocus, isTrue);
    await tester.tap(button(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(sidebar(tester), Sizes.sidebar);
    expect(kept, [
      {'isSidebarHidden': true},
      <String, Object>{},
    ]);
  });

  testApp('a drag asks nothing again, and builds neither the sidebar nor the screen', (
    tester,
  ) async {
    final link = SlowLink(LedgerDesk(demo));
    await pumpApp(tester, demo, link: link, place: const TransactionsPlace());
    final asked = link.asked.length, mouse = await press(tester), built = <Object>{};
    debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget.runtimeType);
    try {
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(sidebar(tester), 248);
    expect(built, isNot(contains(Sidebar)));
    expect(built, isNot(contains(TransactionListView)));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(link.asked, hasLength(asked));
  });

  testApp('the cursor says that the edge can be dragged', (tester) async {
    await pumpApp(tester, demo);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse, pointer: 1);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(Sizes.sidebar - 0.5, 400));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.resizeLeftRight,
    );
  });

  test('a kept width is used only if it makes sense', () {
    for (final (value, width) in <(Object?, double?)>[
      (180, 180),
      (320.0, 320),
      (179, null),
      (321, null),
      (double.nan, null),
      ('200', null),
      (null, null),
    ]) {
      expect(WindowLayout(kept: {'sidebarWidth': value}).sidebarWidth, width, reason: '$value');
    }
  });
}
