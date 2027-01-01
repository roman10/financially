import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'glyph.dart';
import 'pressable.dart';

/// How every menu looks.
MenuStyle menuStyle(Tones tones, {AlignmentGeometry? alignment, double height = 440}) => MenuStyle(
  alignment: alignment,
  backgroundColor: WidgetStatePropertyAll(tones.paper),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(8),
  padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
  maximumSize: WidgetStatePropertyAll(Size(300, height)),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(
      side: BorderSide(color: tones.line),
      borderRadius: BorderRadius.circular(Sizes.buttonRadius),
    ),
  ),
);

/// How everything in a menu looks that can be chosen.
ButtonStyle menuItemStyle(
  Tones tones, {
  required double width,
  double height = 29,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 8),
}) => ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(width, height)),
  padding: WidgetStatePropertyAll(padding),
  textStyle: WidgetStatePropertyAll(Type.base.merge(type(13))),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled) ? tones.ink3 : tones.ink,
  ),
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.focused) || states.contains(WidgetState.hovered)
        ? tones.chosen
        : Colors.transparent,
  ),
  overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  shape: const WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5))),
  ),
);

/// One thing to choose, with all there is to choose from, as a menu that opens under it.
class ChoiceMenu<T extends Object> extends StatefulWidget {
  const ChoiceMenu({
    required this.label,
    required this.all,
    this.closed,
    required this.chosen,
    required this.choices,
    required this.onChosen,
    super.key,
  });

  /// “Account”, for VoiceOver.
  final String label;

  /// The word for null, such as “All accounts”.
  final String all;

  /// What it says while nothing is chosen and the menu is closed, where [all] would be too long. Then
  /// what is chosen has a cross beside it too, because [all] can be far up in a menu on a phone.
  final String? closed;
  final T? chosen;
  final List<(T value, String name)> choices;

  /// Null is [all].
  final ValueChanged<T?> onChosen;

  @override
  State<ChoiceMenu<T>> createState() => _ChoiceMenuState<T>();
}

class _ChoiceMenuState<T extends Object> extends State<ChoiceMenu<T>> {
  final _menu = MenuController(), _button = FocusNode();

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final ChoiceMenu(:label, :all, :chosen, :choices) = widget;
    final name = choices.where((choice) => choice.$1 == chosen).firstOrNull?.$2;
    final style = type(13, weight: chosen == null ? 400 : 600);
    // Without a node of its own, VoiceOver couldn't tell which of several menus beside each other is open,
    // and the Mac app could crash, as with a tooltip.
    return Semantics(
      container: true,
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _button,
        alignmentOffset: const Offset(0, 4),
        style: menuStyle(tones),
        menuChildren: [
          for (final (value, name) in [(null, all), ...choices])
            _Item(name, isChosen: value == chosen, onPressed: () => widget.onChosen(value)),
        ],
        builder: (context, menu, _) {
          final hasCross = widget.closed != null && chosen != null;
          final button = Pressable(
            focusNode: _button,
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            label: '$label: ${chosen == null ? all : name ?? ''}',
            radius: Sizes.rowRadius,
            builder: (context, state) => DecoratedBox(
              decoration: BoxDecoration(
                color: hasCross
                    ? null
                    : chosen != null
                    ? tones.chosen
                    : state.isHovered || menu.isOpen
                    ? tones.sunk
                    : null,
                borderRadius: BorderRadius.circular(Sizes.rowRadius),
              ),
              child: Padding(
                padding: isPhone(context)
                    ? EdgeInsets.fromLTRB(12, 10, hasCross ? 2 : 8, 10)
                    : const EdgeInsets.fromLTRB(10, 5, 6, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    Flexible(
                      child: Text(
                        chosen == null ? widget.closed ?? all : name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(color: chosen == null ? tones.ink2 : tones.ink),
                      ),
                    ),
                    if (!hasCross) GlyphIcon(Glyph.down, size: 14, color: tones.ink3),
                  ],
                ),
              ),
            ),
          );
          if (!hasCross) return button;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: tones.chosen,
              borderRadius: BorderRadius.circular(Sizes.rowRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: button),
                Pressable(
                  onPressed: () => widget.onChosen(null),
                  label: all,
                  radius: Sizes.rowRadius,
                  builder: (context, _) => Padding(
                    padding: isPhone(context)
                        ? const EdgeInsets.fromLTRB(12, 13, 14, 13)
                        : const EdgeInsets.fromLTRB(4, 7, 8, 7),
                    child: GlyphIcon(Glyph.cross, size: 14, color: tones.ink2),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.name, {required this.isChosen, required this.onPressed});
  final String name;
  final bool isChosen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Semantics(
      selected: isChosen,
      child: MenuItemButton(
        autofocus: isChosen,
        onPressed: onPressed,
        style: menuItemStyle(
          tones,
          width: 190,
          height: isPhone(context) ? 44 : 29,
          padding: const EdgeInsets.fromLTRB(7, 0, 12, 0),
        ),
        leadingIcon: SizedBox.square(
          dimension: 16,
          child: isChosen ? GlyphIcon(Glyph.tick, size: 14, color: tones.ink) : null,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 230),
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
