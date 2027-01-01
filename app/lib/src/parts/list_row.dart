import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/tones.dart';
import 'pressable.dart';

/// One of the things in a list. What is in it is up to the screen.
class ListRow extends StatelessWidget {
  const ListRow({
    required this.onPressed,
    required this.child,
    this.isSelected = false,
    this.label,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : builder = null,
       action = null;

  /// The same if what is in it looks different under the pointer or with the keyboard.
  const ListRow.built({
    required this.onPressed,
    required Widget Function(PressState state) this.builder,
    this.isSelected = false,
    this.label,
    this.action,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : child = null;
  final VoidCallback? onPressed;

  /// One of these is null.
  final Widget? child;
  final Widget Function(PressState state)? builder;
  final bool isSelected;

  /// What VoiceOver says, if the texts in it aren't enough by themselves.
  final String? label;

  /// As in a [Pressable].
  final (String name, VoidCallback)? action;
  final EdgeInsets padding;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    isSelected: isSelected,
    label: label,
    action: action,
    focusNode: focusNode,
    autofocus: autofocus,
    radius: Sizes.rowRadius,
    builder: (context, state) => DecoratedBox(
      decoration: BoxDecoration(
        color: isSelected
            ? context.tones.chosen
            : state.isHovered
            ? context.tones.sunk
            : null,
        borderRadius: BorderRadius.circular(Sizes.rowRadius),
      ),
      child: Padding(padding: padding, child: child ?? builder!(state)),
    ),
  );
}
