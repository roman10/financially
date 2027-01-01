import 'package:flutter/widgets.dart';
import 'package:views/views.dart';

import 'agents/desktop_agents.dart';
import 'devices/sharing.dart';
import 'files/import_flow.dart';
import 'ledger/ledger_model.dart';
import 'ledger/ledger_switcher.dart';
import 'phone/phone_ledgers.dart';
import 'phone/phone_sync.dart';
import 'prices/price_updates.dart';
import 'shell/places.dart';
import 'shell/toasts.dart';
import 'shell/window_layout.dart';

/// What every screen can reach. None of it is ever replaced by another object, so a widget doesn't
/// have to be built again because of it. Another ledger gets another one, with a key of its own.
class App extends InheritedWidget {
  const App({
    required this.ledger,
    required this.places,
    required this.imports,
    required this.prices,
    required this.toasts,
    required this.search,
    required this.clock,
    this.layout,
    this.sharing,
    this.agents,
    this.sync,
    this.phones,
    this.switcher,
    this.saveKey,
    required super.child,
    super.key,
  });
  final LedgerModel ledger;
  final Places places;

  /// See `Imports` for the Mac and `PhoneImports`.
  final ImportFlow imports;
  final PriceUpdates prices;
  final Toasts toasts;

  /// For the search field of the screen, if it has one. Find in the menu goes there.
  final FocusNode search;
  final Day Function() clock;

  /// How the person arranged the window. Null on a phone.
  final WindowLayout? layout;

  /// Null if this ledger can't be shared with other devices.
  final Sharing? sharing;

  /// Answers AI apps on this computer. Null on a phone.
  final DesktopAgents? agents;

  /// How this phone stays the same as the Mac. Null on a Mac.
  final PhoneSync? sync;

  /// The ledgers of this phone. Null on a Mac.
  final PhoneLedgers? phones;

  /// The person's other ledgers. Null if there can only be this one.
  final LedgerSwitcher? switcher;

  /// Asks where to save the recovery key of this ledger. Null if it has none.
  final Future<void> Function()? saveKey;

  Day get today => clock();

  static App of(BuildContext context) => context.getInheritedWidgetOfExactType<App>()!;

  @override
  bool updateShouldNotify(App oldWidget) => false;
}
