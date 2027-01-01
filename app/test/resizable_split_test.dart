import 'dart:async';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:pursefolk/src/accounts/account_pane.dart';
import 'package:pursefolk/src/accounts/accounts_list.dart';
import 'package:pursefolk/src/transactions/transaction_detail.dart';
import 'package:pursefolk/src/transactions/transaction_list.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

  double detail(WidgetTester tester) => tester.getSize(find.byType(TransactionDetailView)).width;

  /// The middle of the line, where the list ends.
  Offset line(WidgetTester tester) {
    final split = tester.getRect(find.byType(ResizableSplit));
    return Offset(tester.getRect(find.byType(TransactionListView)).right + 0.5, split.center.dy);
  }

  Future<TestGesture> press(WidgetTester tester) async {
    final mouse = await tester.startGesture(line(tester), kind: PointerDeviceKind.mouse);
    // At once more than what could still be a click.
    await mouse.moveBy(const Offset(-10, 0));
    await mouse.moveBy(const Offset(10, 0));
    await tester.pump();
    return mouse;
  }

  Future<void> drag(WidgetTester tester, double by) async {
    final mouse = await press(tester);
    await mouse.moveBy(Offset(by, 0));
    await mouse.up();
    await tester.pumpAndSettle();
  }

  VoidCallback? reset(WidgetTester tester) => menus(tester)['Reset Panel Widths']!.act;

  bool isOnLine() => primaryFocus?.debugLabel == 'Divider of the right panel';
  Future<void> tabToLine(WidgetTester tester) async {
    for (var i = 0; i < 60 && !isOnLine(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(isOnLine(), isTrue);
  }

  testApp('without a choice the panel is as wide as suits the window', (tester) async {
    for (final (size, width) in [
      (const Size(1336, 846), 372.0),
      (const Size(1208, 846), 372.0),
      (const Size(1207, 846), 320.0),
      (_least, 320.0),
    ]) {
      await pumpApp(tester, demo, place: const TransactionsPlace(), size: size);
      expect(detail(tester), width, reason: '$size');
    }
  });

  testApp('the line goes with the pointer, and is kept once it is let go', (tester) async {
    final layout = layoutOf();
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    final before = line(tester), mouse = await press(tester);
    await mouse.moveBy(const Offset(-60.4, 0));
    await tester.pump();
    expect(detail(tester), 432);
    expect(line(tester).dx, before.dx - 60);
    await mouse.moveBy(const Offset(90.4, 0));
    await tester.pump();
    expect(detail(tester), 342);
    expect(layout.detailWidth, null);
    expect(kept, isEmpty);

    await mouse.up();
    await tester.pumpAndSettle();
    expect(detail(tester), 342);
    expect(kept, [
      {'detailWidth': 342.0},
    ]);
  });

  testApp('it stops at both ends, and waits there for the pointer', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layoutOf());
    final mouse = await press(tester);
    await mouse.moveBy(const Offset(-400, 0));
    await tester.pump();
    expect(detail(tester), Sizes.mostDetail);
    await mouse.moveBy(const Offset(300, 0));
    await tester.pump();
    expect(detail(tester), 472);
    await mouse.moveBy(const Offset(300, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(detail(tester), Sizes.leastDetail);
    expect(kept, [
      {'detailWidth': 320.0},
    ]);
  });

  testApp('in the smallest window the list keeps its room, and nothing overflows', (tester) async {
    for (final place in [const TransactionsPlace(), const AccountsPlace()]) {
      await pumpApp(
        tester,
        demo,
        place: place,
        size: _least,
        layout: layoutOf({'detailWidth': 560}),
      );
      expect(tester.takeException(), isNull);
      final [left, right] = place is AccountsPlace
          ? [find.byType(AccountsList), find.byType(AccountPane)]
          : [find.byType(TransactionListView), find.byType(TransactionDetailView)];
      expect(tester.getSize(left).width, Sizes.leastBesideDetail);
      expect(tester.getSize(right).width, 351);
    }
  });

  testApp('the filters fit beside the widest panel, whatever is chosen', (tester) async {
    final some = TransactionsQuery(
      const TransactionFilter(),
      today: Demo.defaultToday,
    ).answer(LedgerNow(demo));
    for (final filter in [
      TransactionFilter(payeeOf: some.rows.first.entryId),
      TransactionFilter(
        payeeOf: some.rows.first.entryId,
        account: 'Liabilities:UOB:Card:4417',
        category: 'Expenses:Groceries',
        isUnsorted: true,
      ),
    ]) {
      await pumpApp(
        tester,
        demo,
        place: TransactionsPlace(filter: filter, isAdding: true),
        size: _least,
        layout: layoutOf({'detailWidth': 560}),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testApp('a narrow window has a narrower panel, and doesn’t change what was chosen', (
    tester,
  ) async {
    final layout = layoutOf({'detailWidth': 500});
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    expect(detail(tester), 500);
    tester.view.physicalSize = _least;
    await tester.pumpAndSettle();
    expect(detail(tester), 351);
    // It can't be any wider here, which is no choice either.
    await drag(tester, -80);
    await tabToLine(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(layout.detailWidth, 500);
    expect(kept, isEmpty);
    tester.view.physicalSize = const Size(1336, 846);
    await tester.pumpAndSettle();
    expect(detail(tester), 500);
  });

  testApp('both screens have the same width', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layoutOf());
    await drag(tester, -68);
    expect(detail(tester), 440);
    app.places.show(Section.accounts);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AccountPane)).width, 440);
  });

  testApp('a double click goes back to what suits the window, and so does the menu', (
    tester,
  ) async {
    final layout = layoutOf({'detailWidth': 500});
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    Future<void> click() => tester.tapAt(line(tester), kind: PointerDeviceKind.mouse);
    await click();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(detail(tester), 500);

    await click();
    await tester.pump(const Duration(milliseconds: 60));
    await click();
    await tester.pumpAndSettle();
    expect((detail(tester), layout.detailWidth), (372, null));
    expect(kept, [<String, Object>{}]);
    expect(reset(tester), isNull);

    layout.detailWidth = 450;
    await tester.pumpAndSettle();
    expect(detail(tester), 450);
    reset(tester)!();
    await tester.pumpAndSettle();
    expect(detail(tester), 372);
    expect(reset(tester), isNull);
  });

  testApp('Tab leads from the list over the line to the detail, and keys move the line', (
    tester,
  ) async {
    await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layoutOf());
    expect(primaryFocus!.debugLabel, 'Transactions');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(isOnLine(), isTrue);

    for (final (key, width) in [
      (LogicalKeyboardKey.arrowLeft, 388.0),
      (LogicalKeyboardKey.arrowRight, 372.0),
      (LogicalKeyboardKey.home, 560.0),
      (LogicalKeyboardKey.arrowLeft, 560.0),
      (LogicalKeyboardKey.end, 320.0),
      (LogicalKeyboardKey.arrowRight, 320.0),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(detail(tester), width, reason: '$key');
      expect(isOnLine(), isTrue);
    }
    expect(kept, hasLength(4));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      primaryFocus!.context!.findAncestorWidgetOfExactType<TransactionDetailView>(),
      isNotNull,
    );
  });

  testApp('the arrow keys elsewhere pass over the line', (tester) async {
    await pumpApp(tester, demo, place: const AccountsPlace());
    // From the list, the sidebar and the bar at the top, in every direction.
    for (var from = 0; from < 14; from++) {
      final start = primaryFocus!;
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowUp,
      ]) {
        for (var i = 0; i < 3 && !isOnLine(); i++) {
          await tester.sendKeyEvent(key);
          await tester.pump();
          expect(isOnLine(), isFalse, reason: '$key from the ${from}th');
        }
      }
      if (start.context != null) start.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (isOnLine()) await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
  });

  testApp('the caret stays in the search field while the line is dragged', (tester) async {
    final app = await pumpApp(tester, demo, place: const TransactionsPlace());
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    expect(app.search.hasPrimaryFocus, isTrue);
    await drag(tester, -50);
    expect(detail(tester), 422);
    expect(app.search.hasPrimaryFocus, isTrue);
  });

  testApp('VoiceOver can press to make the panel wider and narrower', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final wider = find.bySemanticsLabel('Widen the right panel');
    final narrower = find.bySemanticsLabel('Narrow the right panel');
    void pressIt(Finder button) => tester.semantics.performAction(
      find.semantics.byLabel(tester.getSemantics(button).label),
      SemanticsAction.tap,
    );
    expect(
      tester.getSemantics(wider),
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true, value: '372 points wide'),
    );
    pressIt(wider);
    await tester.pumpAndSettle();
    expect(detail(tester), 388);
    expect(tester.getSemantics(wider).value, '388 points wide');
    for (var i = 0; i < 5; i++) {
      pressIt(narrower);
      await tester.pumpAndSettle();
    }
    expect(detail(tester), 320);
    expect(tester.getSemantics(narrower), isSemantics(isEnabled: false, hasTapAction: false));

    await tabToLine(tester);
    await tester.pump();
    expect(tester.getSemantics(wider).flagsCollection.isFocused, Tristate.isTrue);
  });

  testApp('the cursor says that the line can be dragged, also past its end', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse, pointer: 1);
    addTearDown(mouse.removePointer);
    MouseCursor? cursor() => RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    await mouse.addPointer(location: line(tester) - const Offset(40, 0));
    await tester.pump();
    expect(cursor(), isNot(SystemMouseCursors.resizeLeftRight));
    await mouse.moveTo(line(tester));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.resizeLeftRight);

    await mouse.down(line(tester));
    // Over the sidebar.
    await mouse.moveTo(const Offset(100, 300));
    await tester.pump();
    await tester.pump();
    expect(detail(tester), 560);
    expect(cursor(), SystemMouseCursors.resizeLeftRight);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(cursor(), isNot(SystemMouseCursors.resizeLeftRight));
  });

  testApp('two fingers on a trackpad don’t drag the line', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await fingers.panZoomStart(line(tester));
    await fingers.panZoomUpdate(line(tester), pan: const Offset(-80, 0));
    await fingers.panZoomEnd();
    await tester.pumpAndSettle();
    expect(detail(tester), 372);
  });

  testApp('a drag asks nothing again, and builds neither the list nor the detail', (tester) async {
    final link = SlowLink(LedgerDesk(demo));
    await pumpApp(tester, demo, link: link, place: const TransactionsPlace());
    final asked = link.asked.length, mouse = await press(tester), built = <Object>{};
    debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget.runtimeType);
    try {
      await mouse.moveBy(const Offset(-40, 0));
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(detail(tester), 412);
    expect(built, contains(ResizableSplit));
    expect(built, isNot(contains(TransactionListView)));
    expect(built, isNot(contains(TransactionDetailView)));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(link.asked, hasLength(asked));
  });

  testApp('nothing is kept if the line goes away while it is dragged', (tester) async {
    final layout = layoutOf();
    final app = await pumpApp(tester, demo, place: const TransactionsPlace(), layout: layout);
    final mouse = await press(tester);
    await mouse.moveBy(const Offset(-50, 0));
    await tester.pump();
    app.places.show(Section.overview);
    await tester.pump();
    await tester.pump();
    await mouse.moveBy(const Offset(-50, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(layout.detailWidth, null);
    expect(kept, isEmpty);
    app.places.show(Section.transactions);
    await tester.pumpAndSettle();
    expect(detail(tester), 372);
  });

  group('what was kept', () {
    test('is used only if it makes sense', () {
      for (final (value, width) in <(Object?, double?)>[
        (400, 400),
        (412.0, 412),
        (320, 320),
        (560, 560),
        (319, null),
        (561, null),
        (-1, null),
        (double.nan, null),
        (double.infinity, null),
        ('400', null),
        (true, null),
        (null, null),
      ]) {
        expect(WindowLayout(kept: {'detailWidth': value}).detailWidth, width, reason: '$value');
      }
    });

    test('comes from the Mac, and goes back to it', () async {
      final layout = await WindowLayout.load(
        () async => {'detailWidth': 410.0},
        keep: (layout) async => kept.add(layout),
      );
      expect(layout.detailWidth, 410);
      layout
        ..detailWidth = 410
        ..detailWidth = 420
        ..detailWidth = null;
      expect(kept, [
        {'detailWidth': 420.0},
        <String, Object>{},
      ]);
    });

    test('isn’t missed if the Mac doesn’t give or take it', () async {
      Future<void> fails(Object _) async => throw PlatformException(code: 'failed');
      for (final broken in <Future<Map<Object?, Object?>?> Function()>[
        () async => null,
        () async => throw MissingPluginException(),
        () => throw StateError('failed'),
        () => Completer<Map<Object?, Object?>?>().future,
      ]) {
        final layout = await WindowLayout.load(broken, keep: fails);
        expect(layout.detailWidth, isNull);
        layout.detailWidth = 400;
        await pumpEventQueue();
        expect(layout.detailWidth, 400);
      }
    });
  });
}
