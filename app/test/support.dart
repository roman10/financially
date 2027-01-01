import 'dart:async';
import 'dart:io';

import 'package:agents/agents.dart' show AgentHost, AgentReply;
import 'package:prices/sources.dart' show Web;
import 'package:pursefolk/src/agents/desktop_agents.dart';
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/phone/phone_imports.dart';
import 'package:pursefolk/src/phone/phone_ledgers.dart';
import 'package:pursefolk/src/phone/phone_sync.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/screen.dart';
import 'package:pursefolk/src/shell/sidebar.dart';
import 'package:pursefolk/src/shell/window_frame.dart';
import 'package:pursefolk/src/shell/window_layout.dart';
import 'package:pursefolk/src/shell/commands.dart';
import 'package:pursefolk/src/shell/window_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/ledger.dart' show Head, Ledger, Posting, Transaction;
import 'package:views/demo.dart';

export 'package:pursefolk/src/screen.dart';
export 'package:pursefolk/src/shell/window_layout.dart';
export 'package:flutter_test/flutter_test.dart';
export 'package:ledger/ledger.dart' show Ledger, Transaction;
export 'package:views/demo.dart';

/// Like `testWidgets`, once on a Mac and once on Linux. What is only about one of them is a [testMac] or
/// a [testLinux].
void testApp(String name, Future<void> Function(WidgetTester) body) => testWidgets(
  name,
  body,
  variant: const TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.linux}),
);

void testMac(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, body, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

void testLinux(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, body, variant: const TargetPlatformVariant({TargetPlatform.linux}));

/// What the menus offer now, by the label. On the Mac it is what the system gets.
Map<String, Command> menus(WidgetTester tester) => {
  if (defaultTargetPlatform == TargetPlatform.macOS)
    for (final menu in tester.widget<PlatformMenuBar>(find.byType(PlatformMenuBar)).menus)
      for (final group in (menu as PlatformMenu).menus)
        for (final item in group.members)
          item.label: (
            label: item.label,
            keys: item.shortcut as SingleActivator?,
            act: item.onSelected,
          )
  else
    for (final command in tester.widget<WindowMenu>(find.byType(WindowMenu)).commands.all)
      command.label: command,
};

/// Like `testWidgets`, once on an iPhone and once on an Android phone.
void testPhone(String name, Future<void> Function(WidgetTester) body) => testWidgets(
  name,
  body,
  variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}),
);

/// The demo's ledger, in memory. It takes a second or two, so tests that don't change much can
/// share one.
Ledger demoLedger([Demo? demo]) {
  final ledger = Ledger.inMemory();
  (demo ?? Demo()).fill(ledger);
  return ledger;
}

/// Seven years of the demo's person, and savings whose files only start in the middle of them. It
/// takes several seconds to make, so those who show it share it, and don't change or close it.
Ledger get longLedger => _longLedger ??= _makeLong();
Ledger? _longLedger;

Ledger _makeLong() {
  final ledger = demoLedger(Demo(months: 84));
  ledger.enter(
    'Added',
    Transaction(
      Head(Day(2026, 9, 1)),
      flag: '*',
      narration: 'What was there',
      postings: [
        Posting('Assets:Savings', number: Decimal.parse('60000'), currency: 'SGD'),
        Posting('Equity:Opening-Balances', number: Decimal.parse('-60000'), currency: 'SGD'),
      ],
    ),
  );
  return ledger;
}

/// Says whose the accounts of the demo are: those of three [people], but for the first two.
void shareAccounts(Ledger ledger, {List<String> people = const ['Adrian', 'Mei', 'Theo']}) {
  final [adrian, mei, theo] = people;
  final accounts = const AllOwnersQuery().answer(LedgerNow(ledger)).skip(2);
  for (final (i, account) in accounts.indexed) {
    SetOwners(account.account, switch (i % 5) {
      0 || 3 => [adrian],
      1 => [adrian, mei],
      2 => [mei],
      _ => [theo],
    }).make(LedgerNow(ledger), (_) {});
  }
}

/// The row of [section] in the sidebar, with what is behind it.
Finder sidebarRow(Section section) => find
    .ancestor(
      of: find.descendant(of: find.byType(Sidebar), matching: find.text(section.title)),
      matching: find.byType(DecoratedBox),
    )
    .first;

/// Shows the whole window around [ledger], or only [child] if that is given. The clock is the
/// demo's. The caller closes the ledger. [link] answers instead of the ledger if it is given.
/// Without a [web], nothing is fetched.
Future<App> pumpApp(
  WidgetTester tester,
  Ledger ledger, {
  Place place = const OverviewPlace(),
  Widget? child,
  LedgerLink? link,
  Sharing? sharing,
  PretendedAgents? agents,
  PhoneSync? sync,
  Web? web,
  LedgerSwitcher? switcher,
  PhoneLedgers? phones,
  WindowLayout? layout,
  Safety? safety,
  Future<TakenFiles> Function()? pickFiles,
  Size size = const Size(Sizes.windowWidth, Sizes.windowHeight),
  Brightness brightness = Brightness.light,
}) async {
  await setUpView(tester, size: size, brightness: brightness);
  addTearDown(() => Money.isHidden = false);

  final toasts = Toasts(), places = Places()..replace(place), search = FocusNode();
  final model = LedgerModel(link ?? LedgerDesk(ledger), toasts);
  final imports = sync == null
      ? Imports(model, places, toasts)
      : PhoneImports(
          model,
          places,
          toasts,
          sync: sync,
          phones: phones,
          pickFiles: pickFiles ?? () async => const TakenFiles([]),
        );
  final prices = PriceUpdates(
    model,
    toasts,
    today: () => Demo.defaultToday,
    keys: PassingSourceKeys(),
    web: web,
  );
  final asking = sync != null
      ? null
      : (agents ?? PretendedAgents()).start(model, toasts, places, safety ?? Safety.passing());
  addTearDown(() {
    unawaited(asking?.close());
    imports.dispose();
    prices.dispose();
    toasts.dispose();
    places.dispose();
    search.dispose();
  });
  final app = App(
    ledger: model,
    places: places,
    imports: imports,
    prices: prices,
    toasts: toasts,
    search: search,
    clock: () => Demo.defaultToday,
    sharing: sharing,
    agents: asking,
    sync: sync,
    switcher: switcher,
    phones: phones,
    layout: layout ?? WindowLayout(),
    child: child ?? const WindowFrame(),
  );
  await tester.pumpWidget(Pursefolk(key: UniqueKey(), home: app, safety: safety));
  await tester.pumpAndSettle();
  return app;
}

/// In place of what AI apps reach the app through. It is an `AgentHost` without a port, and the test asks.
class PretendedAgents implements AgentHost {
  PretendedAgents({DateTime Function()? now}) : now = now ?? (() => DateTime(2030, 12, 16, 12));

  /// The clock, which a test can set.
  DateTime Function() now;

  /// What the person says if the whole ledger is asked for, and for whom that was.
  bool mayExport = true;
  final exports = <String>[];

  /// Whether another program has the port.
  bool isTaken = false;
  bool isListening = false;
  late String? Function(String agentId) keyOf;
  late Future<AgentReply> Function(String, AgentTool, Map<String, Object?>) ask;

  @override
  int get port => 27400;

  @override
  Future<void> close() async => isListening = false;

  DesktopAgents start(LedgerModel ledger, Toasts toasts, Places places, Safety safety) {
    final agents = DesktopAgents(
      ledger,
      toasts,
      places,
      safety: safety,
      today: () => Demo.defaultToday,
      now: () => now(),
      port: port,
      mayExport: (name) async {
        exports.add(name);
        return mayExport;
      },
      start: ({required port, required keyOf, required answer}) async {
        if (isTaken) throw const SocketException('Address already in use');
        this.keyOf = keyOf;
        ask = answer;
        isListening = true;
        return this;
      },
    );
    unawaited(agents.start());
    return agents;
  }
}

/// The app's fonts, and how large and how bright the screen is.
Future<void> setUpView(
  WidgetTester tester, {
  required Size size,
  Brightness brightness = Brightness.light,
}) async {
  if (!_hasFonts) {
    await tester.runAsync(_loadFonts);
    _hasFonts = true;
  }
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// Holds each change back until [release].
class SlowLink implements LedgerLink {
  SlowLink(this._desk);
  final LedgerDesk _desk;
  final asked = <LedgerQuery<Object?>>[];
  final sent = <LedgerChange<Object?>>[], _waiting = <Completer<void>>[];

  @override
  Future<T> ask<T>(LedgerQuery<T> query) {
    asked.add(query);
    return _desk.ask(query);
  }

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object)? onTold,
    Cancellation? cancellation,
  }) async {
    sent.add(change);
    final gate = Completer<void>();
    _waiting.add(gate);
    await gate.future;
    return _desk.change(change, onTold: onTold, cancellation: cancellation);
  }

  bool isClosed = false;

  void release() => _waiting.removeAt(0).complete();

  /// Doesn't make the change that waits the longest.
  void refuse() => _waiting.removeAt(0).completeError(const LedgerTrouble('Nothing was saved.'));

  @override
  Stream<void> get changed => _desk.changed;
  @override
  Future<void> close() {
    isClosed = true;
    return _desk.close();
  }
}

/// The tooltips, menus and the like that show but belong to nothing in what VoiceOver gets.
Set<Object> strays(WidgetTester tester) {
  final shown = <Object>{}, owners = <Object>{};
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.traversalChildIdentifier case final its?) shown.add(its);
    if (data.traversalParentIdentifier case final its?) owners.add(its);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
  return shown.difference(owners);
}

/// The key that commands are pressed with.
LogicalKeyboardKey get commandKey => defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.meta
    : LogicalKeyboardKey.control;

/// Presses [key] with ⌘ held, or with Ctrl on Linux.
Future<void> pressCommand(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(commandKey);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(commandKey);
  await tester.pumpAndSettle();
}

/// Presses all of [keys] at once.
Future<void> pressKeys(WidgetTester tester, SingleActivator keys) async {
  final held = [
    if (keys.control) LogicalKeyboardKey.control,
    if (keys.meta) LogicalKeyboardKey.meta,
    if (keys.alt) LogicalKeyboardKey.alt,
    if (keys.shift) LogicalKeyboardKey.shift,
  ];
  for (final key in held) {
    await tester.sendKeyDownEvent(key);
  }
  await tester.sendKeyEvent(keys.trigger);
  for (final key in held.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pumpAndSettle();
}

/// Something a person entered by hand.
final lunch = Transaction(
  Head(Day(2030, 12, 1)),
  flag: '*',
  payee: 'Lunch',
  postings: [
    Posting('Expenses:Eating-Out', number: Decimal.parse('12.50'), currency: 'SGD'),
    Posting('Assets:Cash', number: Decimal.parse('-12.50'), currency: 'SGD'),
  ],
);

/// Cash in another currency.
final dollars = Transaction(
  Head(Day(2030, 12, 1)),
  flag: '*',
  payee: 'From the last trip',
  postings: [
    Posting('Assets:Cash', number: Decimal.parse('20'), currency: 'USD'),
    Posting('Income:Other-Income', number: Decimal.parse('-20'), currency: 'USD'),
  ],
);

bool _hasFonts = false;

/// Tests draw boxes instead of letters without this.
Future<void> _loadFonts() async {
  for (final (family, path) in [
    ('Figtree', 'fonts/Figtree.ttf'),
    ('Fraunces', 'fonts/Fraunces.ttf'),
    ('Menlo', '/System/Library/Fonts/Menlo.ttc'),
  ]) {
    final file = File(path);
    // Only a Mac has Menlo.
    if (!file.existsSync()) continue;
    final font = ByteData.sublistView(file.readAsBytesSync());
    await (FontLoader(family)..addFont(Future.value(font))).load();
  }
}
