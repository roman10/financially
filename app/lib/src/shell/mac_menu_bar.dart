import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../pursefolk.dart';
import 'commands.dart';

/// The [Commands] in the Mac's own menu bar, with what the Mac itself brings.
///
/// The Mac says which item was chosen by a number that it got with the menus, and Flutter ignores one
/// from before the last time it sent them. So they are only sent when they look different: otherwise
/// whatever changes the window while a menu is open would take the click away.
class MacMenuBar extends StatefulWidget {
  const MacMenuBar(this.commands, {required this.child, super.key});
  final Commands commands;
  final Widget child;

  @override
  State<MacMenuBar> createState() => _MacMenuBarState();
}

/// All that can be seen of a command in a menu.
typedef _Look = (String label, int? key, bool, bool, bool, bool, bool canChoose);

class _MacMenuBarState extends State<MacMenuBar> {
  /// What each item does now, in the order of the menus.
  var _acts = <VoidCallback?>[];
  var _looks = <_Look?>[];
  late List<PlatformMenuItem> _menus;

  @override
  void initState() {
    super.initState();
    _menus = _made();
  }

  @override
  void didUpdateWidget(MacMenuBar old) {
    super.didUpdateWidget(old);
    final before = _looks, menus = _made();
    if (!listEquals(before, _looks)) _menus = menus;
  }

  @override
  Widget build(BuildContext context) =>
      PlatformMenuBar(key: _bar, menus: _menus, child: widget.child);

  List<PlatformMenuItem> _made() {
    _acts = [];
    _looks = [];
    final commands = widget.commands;
    return [
      PlatformMenu(
        label: appName,
        menus: [
          _provided([PlatformProvidedMenuItemType.about]),
          _group(commands.about),
          _group([commands.recoveryKey, ...commands.lock]),
          _provided([PlatformProvidedMenuItemType.servicesSubmenu]),
          _provided([
            PlatformProvidedMenuItemType.hide,
            PlatformProvidedMenuItemType.hideOtherApplications,
            PlatformProvidedMenuItemType.showAllApplications,
          ]),
          _provided([PlatformProvidedMenuItemType.quit]),
        ],
      ),
      PlatformMenu(
        label: 'File',
        menus: [
          _group(commands.file),
          if (commands.manageLedgers.isNotEmpty) _group(commands.manageLedgers),
          _group([commands.closeWindow]),
        ],
      ),
      PlatformMenu(
        label: 'Edit',
        menus: [_group(commands.undo), _group(commands.editing), _group(commands.find)],
      ),
      PlatformMenu(
        label: 'View',
        menus: [
          _group(commands.sections),
          if (commands.ledgers.isNotEmpty) _group(commands.ledgers),
          _group(commands.back),
          _group([commands.amounts, ...commands.sidebar, commands.panelWidths]),
          _provided([PlatformProvidedMenuItemType.toggleFullScreen]),
        ],
      ),
      PlatformMenu(
        label: 'Window',
        menus: [
          _provided([
            PlatformProvidedMenuItemType.minimizeWindow,
            PlatformProvidedMenuItemType.zoomWindow,
          ]),
          _provided([PlatformProvidedMenuItemType.arrangeWindowsInFront]),
        ],
      ),
    ];
  }

  /// The Mac has one menu bar, so it goes along when the window shows something else.
  static final _bar = GlobalKey(debugLabel: 'Menu bar');

  PlatformMenuItemGroup _group(List<Command> commands) {
    // Where a group ends can be seen too.
    _looks.add(null);
    return PlatformMenuItemGroup(members: [for (final command in commands) _item(command)]);
  }

  PlatformMenuItem _item(Command command) {
    final (:label, :keys, :act) = command;
    final index = _acts.length;
    _acts.add(act);
    _looks.add((
      label,
      keys?.trigger.keyId,
      keys?.meta ?? false,
      keys?.control ?? false,
      keys?.alt ?? false,
      keys?.shift ?? false,
      act != null,
    ));
    return PlatformMenuItem(
      label: label,
      shortcut: keys,
      onSelected: act == null ? null : () => _acts[index]?.call(),
    );
  }

  static PlatformMenuItemGroup _provided(List<PlatformProvidedMenuItemType> types) =>
      PlatformMenuItemGroup(
        members: [for (final type in types) PlatformProvidedMenuItem(type: type)],
      );
}
