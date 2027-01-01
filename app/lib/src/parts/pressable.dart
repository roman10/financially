import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';

import '../theme/tones.dart';
import 'key_sight.dart';

/// How something to press looks right now.
typedef PressState = ({bool isHovered, bool isFocused, bool isEnabled});

/// Everything that can be pressed is made of this: the pointer, the keyboard (space and return), the
/// ring around what has the focus, and what VoiceOver says.
class Pressable extends StatefulWidget {
  const Pressable({
    required this.onPressed,
    required this.builder,
    this.label,
    this.onHeld,
    this.action,
    this.isSelected,
    this.isLink = false,
    this.focusNode,
    this.autofocus = false,
    this.radius = 4,
    super.key,
  });

  /// Null if it can't be pressed now.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, PressState state) builder;

  /// What VoiceOver says instead of the text inside.
  final String? label;

  /// What holding it does, with its name. Somebody who uses a screen reader finds that among the
  /// actions, because holding is hard to do then. Null if it does nothing else.
  final (String name, VoidCallback)? onHeld;

  /// Something else to do with it, with its name, for VoiceOver. A part of [builder] does the same for
  /// the pointer, which VoiceOver can't find if there is a [label].
  final (String name, VoidCallback)? action;

  /// Null if it isn't something that is chosen or not.
  final bool? isSelected;

  /// Whether it leads somewhere, as VoiceOver and the pointer's hand say.
  final bool isLink;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Of the ring's corners.
  final double radius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _isHovered = false, _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final Pressable(:onPressed, :label, :onHeld, :action) = widget;
    final isEnabled = onPressed != null;
    return Semantics(
      container: true,
      button: !widget.isLink,
      link: widget.isLink,
      enabled: isEnabled,
      selected: widget.isSelected,
      // Here and not from the detector below, whose own would be left out with the rest inside.
      focusable: isEnabled,
      focused: _isFocused,
      label: label,
      excludeSemantics: label != null,
      onTap: onPressed,
      customSemanticsActions: onHeld == null && action == null
          ? null
          : {
              for (final (name, act) in [?onHeld, ?action]) CustomSemanticsAction(label: name): act,
            },
      child: FocusableActionDetector(
        enabled: isEnabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: widget.isLink ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowHoverHighlight: (isOn) => setState(() => _isHovered = isOn),
        includeFocusSemantics: false,
        onFocusChange: (isOn) => setState(() => _isFocused = isOn),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onPressed?.call()),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onPressed,
          onLongPress: onHeld?.$2,
          child: CustomPaint(
            foregroundPainter: _isFocused && KeySight.isOn(context)
                ? FocusRing(context.tones.lead, widget.radius)
                : null,
            child: widget.builder(context, (
              isHovered: _isHovered && isEnabled,
              isFocused: _isFocused,
              isEnabled: isEnabled,
            )),
          ),
        ),
      ),
    );
  }
}

/// Around what has the focus, a little outside it.
class FocusRing extends CustomPainter {
  const FocusRing(this.color, this.radius);
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius((Offset.zero & size).inflate(3), Radius.circular(radius + 3)),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );

  @override
  bool shouldRepaint(FocusRing old) => old.color != color || old.radius != radius;
}
