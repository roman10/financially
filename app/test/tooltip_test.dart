import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart' show MenuAnchor, Tooltip;
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/parts/panel_divider.dart';

import 'support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  // If one that doesn't shows when something turns accessibility on, FlutterMacOS refuses the whole
  // tree, takes a wrong node for its root, and crashes on a later change
  // (flutter/flutter#175041 and #197102).
  for (final (name, place) in const [
    ('Overview', OverviewPlace()),
    ('Reports', ReportsPlace()),
    ('Review', ReviewPlace()),
    ('Files', FilesPlace()),
  ]) {
    testApp('each tooltip of $name belongs to what it is about', (tester) async {
      await pumpApp(tester, demo, place: place, size: const Size(1336, 1846));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final tooltips = find.byType(Tooltip).hitTestable();
      final count = tooltips.evaluate().length;
      expect(count, isPositive);
      var shown = 0;
      for (var i = 0; i < count; i++) {
        final tooltip = tester.widget<Tooltip>(tooltips.at(i));
        final text = tooltip.message ?? tooltip.richMessage!.toPlainText();
        await mouse.moveTo(tester.getCenter(tooltips.at(i)));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(seconds: 1));
        if (find.text(text, findRichText: true).evaluate().isNotEmpty) shown++;
        expect(strays(tester), isEmpty, reason: text);
        await mouse.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(shown, isPositive);
      await mouse.removePointer();
    });
  }

  // While a line is dragged, its cursor is over the whole window, which is just as much of a stray.
  testApp('so does the cursor of each line that can be dragged', (tester) async {
    await pumpApp(tester, demo, place: const TransactionsPlace());
    final lines = find.byType(PanelDivider);
    expect(lines, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final mouse = await tester.startGesture(
        tester.getCenter(lines.at(i)),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(30, 0));
      await tester.pump();
      await tester.pump();
      expect(strays(tester), isEmpty, reason: tester.widget<PanelDivider>(lines.at(i)).panel);
      await mouse.up();
      await tester.pumpAndSettle();
    }
  });

  // Several menus beside each other can each take the place of another one's owner.
  for (final section in Section.values) {
    testApp('so does each menu of ${section.title}', (tester) async {
      await pumpApp(tester, demo, place: section.start);
      final menus = find.byType(MenuAnchor);
      for (var i = 0; i < menus.evaluate().length; i++) {
        final menu = tester.widget<MenuAnchor>(menus.at(i)).controller!..open();
        await tester.pumpAndSettle();
        expect(menu.isOpen, isTrue);
        expect(strays(tester), isEmpty, reason: 'the ${i}th');
        menu.close();
        await tester.pumpAndSettle();
      }
    });
  }
}
