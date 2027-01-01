import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/shell/mac_menu_bar.dart';
import 'package:pursefolk/src/shell/window_menu.dart';

import 'support.dart';

void main() {
  /// What each key held means: whether it is that of commands, or another that lists leave alone.
  Future<void> expectHeld(
    WidgetTester tester,
    Map<LogicalKeyboardKey, (bool isCommand, bool isAnother)> means,
  ) async {
    for (final MapEntry(:key, :value) in means.entries) {
      await tester.sendKeyDownEvent(key);
      expect((CommandKey.isPressed, CommandKey.isAnotherPressed), value);
      await tester.sendKeyUpEvent(key);
    }
  }

  (LogicalKeyboardKey, {bool alt, bool control, bool meta}) parts(SingleActivator keys) =>
      (keys.trigger, meta: keys.meta, control: keys.control, alt: keys.alt);

  testMac('on the Mac it is ⌘', (tester) async {
    const s = LogicalKeyboardKey.keyS;
    expect(parts(CommandKey.and(s)), (s, meta: true, control: false, alt: false));
    expect(parts(CommandKey.sidebar), (s, meta: true, control: true, alt: false));
    expect(parts(CommandKey.back), (
      LogicalKeyboardKey.bracketLeft,
      meta: true,
      control: false,
      alt: false,
    ));
    expect(CommandKey.amounts.debugDescribeKeys(), 'Meta + Shift + Key H');
    expect(CommandKey.write('Return'), '⌘ Return');
    expect(CommandKey.write('1', alt: true), '⌥⌘1');
    await expectHeld(tester, {
      LogicalKeyboardKey.meta: (true, false),
      LogicalKeyboardKey.control: (false, true),
      LogicalKeyboardKey.alt: (false, true),
      LogicalKeyboardKey.shift: (false, false),
    });
  });

  testLinux('on Linux it is Ctrl', (tester) async {
    const s = LogicalKeyboardKey.keyS;
    expect(parts(CommandKey.and(s, alt: true)), (s, meta: false, control: true, alt: true));
    expect(parts(CommandKey.sidebar), (
      LogicalKeyboardKey.f9,
      meta: false,
      control: false,
      alt: false,
    ));
    expect(parts(CommandKey.back), (
      LogicalKeyboardKey.arrowLeft,
      meta: false,
      control: false,
      alt: true,
    ));
    expect(CommandKey.amounts.debugDescribeKeys(), 'Control + Shift + Key H');
    expect(CommandKey.write('Return'), 'Ctrl+Return');
    expect(CommandKey.write('1', alt: true), 'Ctrl+Alt+1');
    await expectHeld(tester, {
      LogicalKeyboardKey.meta: (false, true),
      LogicalKeyboardKey.control: (true, false),
      LogicalKeyboardKey.alt: (false, true),
      LogicalKeyboardKey.shift: (false, false),
    });
  });

  testApp('the menus have every command, and no two have the same keys', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    await pumpApp(tester, ledger);
    final commands = defaultTargetPlatform == TargetPlatform.macOS
        ? tester.widget<MacMenuBar>(find.byType(MacMenuBar)).commands
        : tester.widget<WindowMenu>(find.byType(WindowMenu)).commands;
    expect(menus(tester).keys, containsAll([for (final command in commands.all) command.label]));
    for (final command in [...commands.withKeys, ...commands.editing, commands.closeWindow]) {
      expect(menus(tester)[command.label]!.keys, command.keys, reason: command.label);
    }
    final keys = [for (final command in commands.all) ?command.keys?.debugDescribeKeys()];
    expect(keys.toSet(), hasLength(keys.length));
  });
}
