import 'package:material_ui/material_ui.dart';

import '../ledger/ledger_mark.dart';
import '../ledger/ledger_switcher.dart';
import '../parts/command_key.dart';
import '../parts/glyph.dart';
import '../parts/menu.dart';
import '../parts/pressable.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'ledger_sheets.dart';

/// Which ledger this is, at the top of the sidebar, with the others under it.
class LedgerMenu extends StatefulWidget {
  const LedgerMenu(this.switcher, {this.onSettings, super.key});
  final LedgerSwitcher switcher;

  /// Opens what can be set for the ledger that is open. Null if there is nothing.
  final VoidCallback? onSettings;

  @override
  State<LedgerMenu> createState() => _LedgerMenuState();
}

class _LedgerMenuState extends State<LedgerMenu> {
  final _menu = MenuController(), _button = FocusNode(debugLabel: 'Ledger');

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, switcher = widget.switcher, current = switcher.current;
    // The menu is gone by the time that one of its items does something.
    final navigator = Navigator.of(context);
    return MenuAnchor(
      controller: _menu,
      childFocusNode: _button,
      alignmentOffset: const Offset(0, 4),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(tones.paper),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        maximumSize: const WidgetStatePropertyAll(Size(320, 480)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            side: BorderSide(color: tones.line),
            borderRadius: BorderRadius.circular(Sizes.buttonRadius),
          ),
        ),
      ),
      menuChildren: [
        for (final (i, ledger) in switcher.ledgers.indexed)
          _Item(
            ledger.title,
            leading: LedgerMark(ledger),
            isChosen: ledger.id == current.id,
            keys: i < 9 ? CommandKey.write('${i + 1}', alt: true) : null,
            onPressed: () => goToLedger(navigator.context, switcher, ledger),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: ColoredBox(color: tones.line, child: const SizedBox(height: 1, width: 230)),
        ),
        if (widget.onSettings case final onSettings?)
          _Item('Company settings…', onPressed: onSettings),
        _Item('New ledger…', onPressed: () => showNewLedger(navigator.context, switcher)),
        _Item('Manage ledgers…', onPressed: () => showLedgers(navigator.context, switcher)),
      ],
      builder: (context, menu, _) => Pressable(
        focusNode: _button,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        label: 'Ledger: ${current.title}. Switch ledger',
        radius: Sizes.rowRadius,
        builder: (context, state) => Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          decoration: BoxDecoration(
            color: menu.isOpen || state.isHovered ? tones.band : tones.paper,
            borderRadius: BorderRadius.circular(Sizes.rowRadius),
          ),
          child: Row(
            spacing: 9,
            children: [
              LedgerMark(current, size: 22),
              Expanded(
                child: Text(
                  current.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.heading,
                ),
              ),
              GlyphIcon(Glyph.down, size: 14, color: tones.ink2),
            ],
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.name, {required this.onPressed, this.leading, this.isChosen = false, this.keys});
  final String name;
  final VoidCallback onPressed;
  final Widget? leading;
  final bool isChosen;
  final String? keys;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Semantics(
      selected: leading == null ? null : isChosen,
      child: MenuItemButton(
        autofocus: isChosen,
        onPressed: onPressed,
        style: menuItemStyle(tones, width: 230, height: 34),
        leadingIcon: SizedBox.square(
          dimension: 14,
          child: isChosen ? GlyphIcon(Glyph.tick, size: 14, color: tones.ink) : null,
        ),
        trailingIcon: keys == null
            ? null
            : ExcludeSemantics(
                child: Text(keys!, style: type(12, color: tones.ink3)),
              ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 9,
          children: [
            ?leading,
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
