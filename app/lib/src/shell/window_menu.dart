import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ledger/ledger_switcher.dart';
import '../parts/command_key.dart';
import '../parts/glyph.dart';
import '../parts/menu.dart';
import '../parts/pressable.dart';
import '../pursefolk.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'about.dart';
import 'commands.dart';
import 'window.dart';

/// The [Commands] behind a button at the top left of the window, where the system has no menu bar. The
/// button stays there without the sidebar too: `WindowButtons` keeps its room free.
class WindowMenu extends StatefulWidget {
  const WindowMenu(this.commands, {required this.child, this.switcher, super.key});
  final Commands commands;
  final LedgerSwitcher? switcher;
  final Widget child;

  @override
  State<WindowMenu> createState() => _WindowMenuState();
}

class _WindowMenuState extends State<WindowMenu> {
  final _menu = MenuController();
  final _button = FocusNode(debugLabel: 'Menu'), _first = FocusNode(debugLabel: 'First menu');

  /// What had the keyboard before the menu, for which Copy is and which gets the keyboard back.
  FocusNode? _before;

  /// The text field that is, and what was chosen in it.
  (TextEditingController, TextEditingValue)? _field;

  static const _open = SingleActivator(LogicalKeyboardKey.f10);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addLateKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_onKey);
    _button.dispose();
    _first.dispose();
    super.dispose();
  }

  Command get _quit => (
    label: 'Quit',
    keys: CommandKey.and(LogicalKeyboardKey.keyQ, includeRepeats: false),
    act: DesktopWindow.close,
  );

  /// These work whatever has the keyboard, also over a sheet and before a ledger is open.
  KeyEventResult _onKey(KeyEvent event) {
    for (final (label: _, :keys, :act) in [widget.commands.closeWindow, _quit]) {
      if (keys!.accepts(event, HardwareKeyboard.instance)) {
        act!();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _toggle() {
    if (_menu.isOpen) return _menu.close();
    _before = primaryFocus;
    final field = _before?.context?.findAncestorWidgetOfExactType<EditableText>()?.controller;
    _field = field == null ? null : (field, field.value);
    _menu.open();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _menu.isOpen) _first.requestFocus();
    });
  }

  void _onClose() {
    final before = _before, field = _field;
    _before = _field = null;
    // Something else that was clicked has it already.
    final isInMenu =
        _button.hasFocus ||
        primaryFocus?.context?.findAncestorWidgetOfExactType<MenuAnchor>() != null;
    if (!isInMenu || !(before?.context?.mounted ?? false)) return;
    before!.requestFocus();
    if (field case (final controller, final value)) {
      // A field chooses all of its text when it gets the keyboard, and Paste would replace that.
      FocusManager.instance.applyFocusChangesIfNeeded();
      if (controller.text == value.text) controller.selection = value.selection;
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {_open: _toggle},
    child: Stack(
      children: [
        Positioned.fill(key: const ValueKey('window'), child: widget.child),
        Positioned(left: 12, top: (Sizes.topBar - _size) / 2, child: _build(context)),
      ],
    ),
  );

  static const _size = 30.0;

  Widget _build(BuildContext context) {
    final tones = context.tones, commands = widget.commands;
    return MenuAnchor(
      controller: _menu,
      childFocusNode: _button,
      onClose: _onClose,
      alignmentOffset: const Offset(0, 4),
      style: menuStyle(tones),
      menuChildren: [
        _submenu(context, 'File', focusNode: _first, [
          commands.file,
          commands.manageLedgers,
          [commands.recoveryKey, ...commands.lock],
          [commands.closeWindow],
        ]),
        _submenu(context, 'Edit', [commands.undo, commands.editing, commands.find]),
        _submenu(context, 'View', [
          commands.sections,
          commands.ledgers,
          commands.back,
          [commands.amounts, ...commands.sidebar, commands.panelWidths],
        ]),
        _line(tones),
        for (final command in commands.about) _item(context, command),
        _item(context, (label: 'About $appName', keys: null, act: () => _about(context))),
        _item(context, _quit),
      ],
      // A click beside a text field takes the keyboard from it, and then Copy would have nothing to copy.
      builder: (context, menu, _) => TextFieldTapRegion(
        child: Pressable(
          focusNode: _button,
          onPressed: _toggle,
          label: 'Menu',
          radius: Sizes.rowRadius,
          builder: (context, state) => Container(
            width: _size,
            height: _size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: menu.isOpen || state.isHovered ? tones.band : null,
              borderRadius: BorderRadius.circular(Sizes.rowRadius),
            ),
            child: GlyphIcon(Glyph.menu, color: tones.ink2),
          ),
        ),
      ),
    );
  }

  void _about(BuildContext context) {
    final sheet = showAbout(Navigator.of(context));
    unawaited(widget.switcher?.whileSheet(sheet) ?? sheet);
  }

  Widget _submenu(
    BuildContext context,
    String label,
    List<List<Command>> groups, {
    FocusNode? focusNode,
  }) => SubmenuButton(
    focusNode: focusNode,
    style: menuItemStyle(context.tones, width: 190),
    menuStyle: menuStyle(context.tones, height: 620),
    submenuIcon: WidgetStatePropertyAll(
      GlyphIcon(Glyph.forward, size: 14, color: context.tones.ink3),
    ),
    menuChildren: [
      for (final (i, group) in groups.where((group) => group.isNotEmpty).indexed) ...[
        if (i > 0) _line(context.tones),
        for (final command in group) _item(context, command),
      ],
    ],
    child: Text(label),
  );

  Widget _item(BuildContext context, Command command) {
    final (:label, :keys, :act) = command;
    final tones = context.tones;
    return MenuItemButton(
      onPressed: act,
      style: menuItemStyle(tones, width: 190),
      trailingIcon: keys == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 24),
              child: ExcludeSemantics(
                child: Text(_write(keys), style: type(12, color: tones.ink3)),
              ),
            ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  static Widget _line(Tones tones) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: ColoredBox(color: tones.line, child: const SizedBox(height: 1, width: 190)),
  );

  static String _write(SingleActivator keys) => [
    if (keys.control) 'Ctrl',
    if (keys.alt) 'Alt',
    if (keys.shift) 'Shift',
    if (keys.trigger == LogicalKeyboardKey.arrowLeft) 'Left' else keys.trigger.keyLabel,
  ].join('+');
}
