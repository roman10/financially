import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/shell/commands.dart';

import 'support.dart';

/// The menus as the Mac gets them, which only sends back the number of what was chosen.
void main() {
  testWidgets('a menu item still works if the window changed while the menu was open', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var sent = 0;
    Object? last;
    messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
      if (call.method == 'Menu.setMenus') {
        sent++;
        last = call.arguments;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.menu, null));
    tester.binding.platformMenuDelegate = DefaultPlatformMenuDelegate();
    int? idOf(Object? within, String label) => switch (within) {
      {'label': final String of, 'id': final int id} when of == label => id,
      final Map<Object?, Object?> map =>
        map.values.map((one) => idOf(one, label)).nonNulls.firstOrNull,
      final List<Object?> list => list.map((one) => idOf(one, label)).nonNulls.firstOrNull,
      _ => null,
    };

    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    await pumpApp(tester, ledger);
    final id = idOf(last, 'Hide Sidebar')!, before = sent;
    // As after any change, such as one that another device made.
    final menus = tester.element(find.byType(Menus));
    for (var i = 0; i < 3; i++) {
      menus.markNeedsBuild();
      await tester.pumpAndSettle();
    }
    expect(sent, before);
    await messenger.handlePlatformMessage(
      SystemChannels.menu.name,
      SystemChannels.menu.codec.encodeMethodCall(MethodCall('Menu.selectedCallback', id)),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(idOf(last, 'Show Sidebar'), isNotNull);
    expect(sent, greaterThan(before));
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));
}
