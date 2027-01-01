import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:views/views.dart';

import '../about/about_sheets.dart';
import '../app.dart';
import '../files/take_files.dart';
import '../ledger/ledger_switcher.dart';
import '../parts/command_key.dart';
import '../pursefolk.dart' show appName;
import '../reports/company_settings.dart';
import '../safety/allow.dart';
import '../safety/hidden_amounts.dart';
import '../safety/safety.dart';
import 'ledger_sheets.dart';
import 'mac_menu_bar.dart';
import 'places.dart';
import 'sections.dart';
import 'window.dart';
import 'window_layout.dart';
import 'window_menu.dart';

/// Something in the menus. Without [act] it can't be chosen now.
typedef Command = ({String label, SingleActivator? keys, VoidCallback? act});

/// All that the menus offer now, whatever they look like on this system.
class Commands {
  const Commands({
    required this.recoveryKey,
    required this.lock,
    required this.file,
    required this.manageLedgers,
    required this.closeWindow,
    required this.undo,
    required this.editing,
    required this.find,
    required this.sections,
    required this.ledgers,
    required this.back,
    required this.sidebar,
    required this.amounts,
    required this.panelWidths,
    required this.about,
  });
  final Command recoveryKey, closeWindow, amounts, panelWidths;

  /// Empty if there is nothing to offer, as [ledgers] is while there is only one.
  final List<Command> lock, file, manageLedgers, undo, find, sections, ledgers, back, sidebar;

  /// What is about the app itself.
  final List<Command> about;

  /// A text field takes these keys by itself. This is for choosing them with the pointer.
  final List<Command> editing;

  /// All that this system's menus get from here.
  Iterable<Command> get all => [
    ...file,
    ...manageLedgers,
    recoveryKey,
    ...lock,
    closeWindow,
    ...undo,
    ...editing,
    ...find,
    ...sections,
    ...ledgers,
    ...back,
    ...sidebar,
    amounts,
    panelWidths,
    ...about,
  ];

  /// Those whose keys count in the whole window.
  Iterable<Command> get withKeys => [
    ...file,
    ...undo,
    ...find,
    ...sections,
    ...ledgers,
    ...back,
    ...sidebar,
    amounts,
  ].where((command) => command.keys != null);
}

/// The menus and their keys, around the whole window.
///
/// A key goes to what has the keyboard first, and to the menu only if nothing there wanted it. So a text
/// field gets ⌘Z and ⌘C before the menu does, and nothing happens twice.
class Menus extends StatelessWidget {
  const Menus({
    required this.child,
    this.app,
    this.shell,
    this.screens = const Sections.household(),
    this.switcher,
    this.layout,
    this.safety,
    this.isLocked = false,
    super.key,
  });

  /// Null until the ledger is open.
  final App? app;
  final Shell? shell;

  /// Those of the ledger in [shell].
  final Sections screens;

  /// Null if there can only be one ledger.
  final LedgerSwitcher? switcher;

  /// How the person arranged the window, which they can change here.
  final WindowLayout? layout;

  /// Whether the whole app is locked, which the person can change here too.
  final Safety? safety;

  /// Whether nothing can be put into the ledger now.
  final bool isLocked;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([switcher, layout, safety]),
    builder: (context, _) {
      final commands = _commands(context);
      final keys = CallbackShortcuts(
        bindings: {for (final (label: _, :keys, :act) in commands.withKeys) keys!: ?act},
        child: child,
      );
      // Flutter's menu bar throws where the system has none.
      return defaultTargetPlatform == TargetPlatform.macOS
          ? MacMenuBar(commands, child: keys)
          : WindowMenu(commands, switcher: switcher, child: keys);
    },
  );

  Commands _commands(BuildContext context) {
    final Menus(:app, :switcher, :layout, :safety) = this;
    // The menus of a Mac are outside of the window, so what covers that doesn't cover them.
    final isShut = safety?.isLocked ?? false, shell = isShut ? null : this.shell;
    final hasEntries = app != null && shell != null && !shell.isEmpty;
    // What is behind a sheet waits until that is closed.
    final isFree = !isShut && !(switcher?.isSheetOpen ?? false);
    VoidCallback? when(bool can, VoidCallback act) => can && isFree ? act : null;

    final recoveryKey = (
      label: 'Save Recovery Key…',
      keys: null,
      act: when(app?.saveKey != null, () => unawaited(app!.saveKey!())),
    );
    final lock = <Command>[
      if (safety != null && safety.locks) ...[
        (label: 'Lock Now', keys: null, act: when(true, safety.lock)),
        (
          label: 'Stop Locking $appName…',
          keys: null,
          act: when(app != null, () => _changeLock(app!, safety, isOn: false)),
        ),
      ] else if (safety != null && safety.canLock)
        (
          label: 'Lock When You’re Away…',
          keys: null,
          act: when(app != null, () => _changeLock(app!, safety, isOn: true)),
        ),
    ];
    final file = <Command>[
      (
        label: 'New Entry',
        keys: CommandKey.and(LogicalKeyboardKey.keyN),
        act: when(app != null && !isLocked, () => _newEntry(app!)),
      ),
      (
        label: 'Import…',
        keys: CommandKey.and(LogicalKeyboardKey.keyO),
        act: when(app != null && !isLocked, () => unawaited(chooseFiles(app!))),
      ),
      if (!DesktopWindow.choosesBoth)
        (
          label: 'Import Folders…',
          keys: null,
          act: when(app != null && !isLocked, () => unawaited(chooseFolders(app!))),
        ),
    ];
    final undo = <Command>[
      (
        label: shell?.lastChange == null
            ? 'Undo'
            : 'Undo “${hideAmountsIn(shell!.lastChange!.label)}”',
        keys: CommandKey.and(LogicalKeyboardKey.keyZ),
        act: when(shell?.lastChange != null, () => _undo(app!, shell!.lastChange!)),
      ),
    ];
    final find = <Command>[
      (
        label: 'Find',
        keys: CommandKey.and(LogicalKeyboardKey.keyF),
        act: when(hasEntries, () => _find(app!)),
      ),
    ];
    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    final sections = <Command>[
      for (final (i, section) in [
        for (final (i, section) in screens.all.indexed)
          if (section != Section.devices || app?.sharing != null)
            if (section != Section.agents || app?.agents != null) (i, section),
      ])
        (
          label: screens.titleOf(section),
          keys: i < digits.length ? CommandKey.and(digits[i]) : null,
          act: when(hasEntries, () => app!.places.show(section)),
        ),
    ];
    final ledgers = <Command>[
      if (switcher case LedgerSwitcher(isMany: true, :final ledgers) when !isShut)
        for (final (i, ledger) in ledgers.take(digits.length).indexed)
          (
            label: ledger.title,
            keys: CommandKey.and(digits[i], alt: true),
            act: when(true, () => goToLedger(context, switcher, ledger)),
          ),
    ];
    final back = <Command>[
      (label: 'Back', keys: CommandKey.back, act: when(hasEntries, () => app!.places.back())),
    ];

    final sidebar = <Command>[
      if (layout != null)
        (
          label: layout.isSidebarHidden ? 'Show Sidebar' : 'Hide Sidebar',
          keys: CommandKey.sidebar,
          act: when(true, () => layout.isSidebarHidden = !layout.isSidebarHidden),
        ),
    ];

    final hiding = Safety.watch(context);
    // Somebody can come by at any time, so it waits for nothing but the lock.
    final amounts = (
      label: AmountsEye.labelOf(hiding),
      keys: CommandKey.amounts,
      act: when(!isShut, () => hiding.hidesAmounts = !hiding.hidesAmounts),
    );

    return Commands(
      recoveryKey: recoveryKey,
      lock: lock,
      file: file,
      manageLedgers: [
        if (screens.isCompany)
          (
            label: 'Company Settings…',
            keys: null,
            act: when(hasEntries, () => unawaited(showCompanySettings(context, app!))),
          ),
        if (switcher != null) ...[
          (
            label: 'New Ledger…',
            keys: null,
            act: when(true, () => showNewLedger(context, switcher)),
          ),
          (
            label: 'Manage Ledgers…',
            keys: null,
            act: when(true, () => showLedgers(context, switcher)),
          ),
        ],
      ],
      closeWindow: (
        label: 'Close Window',
        keys: CommandKey.and(LogicalKeyboardKey.keyW),
        act: DesktopWindow.close,
      ),
      undo: undo,
      editing: [
        _editing('Cut', LogicalKeyboardKey.keyX, const CopySelectionTextIntent.cut(_cause)),
        _editing('Copy', LogicalKeyboardKey.keyC, CopySelectionTextIntent.copy),
        _editing('Paste', LogicalKeyboardKey.keyV, const PasteTextIntent(_cause)),
        _editing('Select All', LogicalKeyboardKey.keyA, const SelectAllTextIntent(_cause)),
      ],
      find: find,
      sections: sections,
      ledgers: ledgers,
      back: back,
      sidebar: sidebar,
      amounts: amounts,
      panelWidths: (
        label: 'Reset Panel Widths',
        keys: null,
        act: when(layout?.hasWidths ?? false, () => layout!.resetWidths()),
      ),
      about: [
        for (final (label, show) in const [
          ('Help', showHelp),
          ('Privacy', showPrivacy),
          ('Licences', showLicences),
        ])
          (
            label: label,
            keys: null,
            act: when(true, () {
              final sheet = show(Navigator.of(context));
              unawaited(switcher?.whileSheet(sheet) ?? sheet);
            }),
          ),
      ],
    );
  }

  static const _cause = SelectionChangedCause.toolbar;

  static Command _editing(String label, LogicalKeyboardKey key, Intent intent) =>
      (label: label, keys: CommandKey.and(key), act: () => _tellFocus(intent));

  /// Whether something there wanted it.
  static bool _tellFocus(Intent intent) {
    final focused = primaryFocus?.context;
    if (focused == null || Actions.maybeFind<Intent>(focused, intent: intent) == null) return false;
    Actions.invoke(focused, intent);
    return true;
  }

  static void _changeLock(App app, Safety safety, {required bool isOn}) =>
      unawaited(changeLock(safety, app.toasts, isOn: isOn));

  static void _undo(App app, Past last) {
    final isTyping = primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (isTyping && _tellFocus(const UndoTextIntent(_cause))) return;
    unawaited(app.ledger.change(TakeBack(last.batchId)));
  }

  static void _newEntry(App app) {
    final filter = switch (app.places.current) {
      TransactionsPlace(:final filter) => filter,
      _ => const TransactionFilter(),
    };
    app.places.open(TransactionsPlace(filter: filter, isAdding: true));
  }

  static void _find(App app) {
    if (app.search.context != null) return app.search.requestFocus();
    app.places.show(Section.transactions);
    // The screen has to be there first.
    WidgetsBinding.instance.addPostFrameCallback((_) => app.search.requestFocus());
  }
}
