import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tones.dart';
import 'key_sight.dart';

/// What takes hold of the line beside a panel, to make that wider or narrower. It draws nothing until
/// the pointer or the keyboard is there. Whoever shows it lays out the panel, and keeps its width.
class PanelDivider extends StatefulWidget {
  const PanelDivider({
    required this.panel,
    required this.isAtRight,
    required this.panelWidth,
    required this.least,
    required this.most,
    required this.onDragged,
    required this.onDropped,
    required this.onMoved,
    required this.onReset,
    super.key,
  });

  /// What VoiceOver calls it, such as “right panel”.
  final String panel;

  /// Whether the panel is at the right of the line, and not at its left.
  final bool isAtRight;

  /// How wide it is now, and can be in this window.
  final double panelWidth, least, most;

  /// How wide the pointer wants it while it drags the line, and when it lets go. That can be more or
  /// less than it can be.
  final ValueChanged<double> onDragged, onDropped;

  /// How wide the keys or VoiceOver want it, which it can be.
  final ValueChanged<double> onMoved;
  final VoidCallback onReset;

  /// Where the pointer can take the line, which is one wide. Little of that is before the line, because
  /// a list has its scrollbar there.
  static const width = 8.0, beforeLine = 2.0, afterLine = width - beforeLine;

  @override
  State<PanelDivider> createState() => _PanelDividerState();
}

class _PanelDividerState extends State<PanelDivider> {
  final _cursor = OverlayPortalController();
  late final _focus = _TabOnlyFocusNode(debugLabel: 'Divider of the ${widget.panel}');
  bool _isHovered = false, _isFocused = false;

  /// Where the pointer was pressed, and how wide the panel was then.
  double _pressedAt = 0, _before = 0;

  /// What the pointer asks for. Null if it doesn't drag the line.
  double? _dragged;

  /// How far the line goes with an arrow key, or with one press of VoiceOver.
  static const _step = 16.0;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _onStart(DragStartDetails details) {
    _cursor.show();
    _pressedAt = details.globalPosition.dx;
    setState(() => _dragged = _before = widget.panelWidth);
    widget.onDragged(_before);
  }

  void _onMove(DragUpdateDetails details) {
    final moved = details.globalPosition.dx - _pressedAt;
    // Whole pixels keep the text sharp.
    final width = (_before + (widget.isAtRight ? -moved : moved)).roundToDouble();
    if (width == _dragged) return;
    _dragged = width;
    widget.onDragged(width);
  }

  void _onEnd(DragEndDetails details) {
    final width = _dragged!;
    _cursor.hide();
    setState(() => _dragged = null);
    widget.onDropped(width);
  }

  void _moveTo(double width) {
    if (_dragged == null) widget.onMoved(width.clamp(widget.least, widget.most));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    // Otherwise VoiceOver couldn't tell what the cursor belongs to, and the Mac app could crash, as with
    // a tooltip.
    container: true,
    child: OverlayPortal(
      controller: _cursor,
      // The pointer leaves the line when it goes past an end, and its cursor stays.
      overlayChildBuilder: (_) => const MouseRegion(cursor: SystemMouseCursors.resizeLeftRight),
      child: _build(context),
    ),
  );

  Widget _build(BuildContext context) {
    final PanelDivider(:panel, :isAtRight, :panelWidth, :least, :most) = widget;
    final tones = context.tones;
    // Like the ring around other things if the keyboard is on it, and quieter for the pointer.
    final color = _isFocused && KeySight.isOn(context)
        ? tones.lead
        : _dragged != null
        ? tones.ink3
        : _isHovered
        ? tones.line2
        : null;
    void widen() => _moveTo(panelWidth + _step);
    void narrow() => _moveTo(panelWidth - _step);
    void widest() => _moveTo(most);
    void narrowest() => _moveTo(least);
    final control = CallbackShortcuts(
      // The keys move the line their own way.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): isAtRight ? widen : narrow,
        const SingleActivator(LogicalKeyboardKey.arrowRight): isAtRight ? narrow : widen,
        const SingleActivator(LogicalKeyboardKey.home): isAtRight ? widest : narrowest,
        const SingleActivator(LogicalKeyboardKey.end): isAtRight ? narrowest : widest,
      },
      child: FocusableActionDetector(
        focusNode: _focus,
        mouseCursor: SystemMouseCursors.resizeLeftRight,
        includeFocusSemantics: false,
        onShowHoverHighlight: (isOn) => setState(() => _isHovered = isOn),
        onFocusChange: (isOn) => setState(() => _isFocused = isOn),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          // From where it was pressed, so that the line stays under the pointer.
          dragStartBehavior: DragStartBehavior.down,
          // Two fingers on a trackpad scroll, and don't take hold of anything.
          supportedDevices: {...PointerDeviceKind.values}..remove(PointerDeviceKind.trackpad),
          onDoubleTap: widget.onReset,
          onHorizontalDragStart: _onStart,
          onHorizontalDragUpdate: _onMove,
          onHorizontalDragEnd: _onEnd,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              // Over the line, with one pixel at each side of it.
              padding: const EdgeInsets.only(left: PanelDivider.beforeLine - 1),
              child: AnimatedContainer(
                duration: motion(context, 120),
                width: 3,
                height: double.infinity,
                color: color ?? tones.line2.withValues(alpha: 0),
              ),
            ),
          ),
        ),
      ),
    );
    // Flutter doesn't pass on that VoiceOver wants more or less of something on a Mac, but it does pass
    // on a press. So there is a button for each, one above the other.
    Widget button(String label, VoidCallback? onPressed, {bool? isFocused}) => Expanded(
      child: Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        focusable: isFocused == null ? null : true,
        focused: isFocused,
        label: label,
        value: '${panelWidth.round()} points wide',
        onTap: onPressed,
        child: const SizedBox.expand(),
      ),
    );
    // A press on it isn't one beside the field where somebody types, which would end the typing.
    return TextFieldTapRegion(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(child: control),
          Column(
            children: [
              // VoiceOver goes to this one with the keyboard.
              button('Widen the $panel', panelWidth < most ? widen : null, isFocused: _isFocused),
              button('Narrow the $panel', panelWidth > least ? narrow : null),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where Tab comes to [child] among the others in a group with an [OrderedTraversalPolicy].
class InTabOrder extends StatelessWidget {
  const InTabOrder(this.order, {required this.child, super.key});
  final double order;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalOrder(
    order: NumericFocusOrder(order),
    child: FocusTraversalGroup(child: child),
  );
}

/// Is passed over by the arrow keys, which would otherwise find it between any two things beside each
/// other. Tab leads to it.
class _TabOnlyFocusNode extends FocusNode {
  _TabOnlyFocusNode({super.debugLabel});

  static const _arrows = [
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  ];

  @override
  bool get skipTraversal =>
      super.skipTraversal || _arrows.any(HardwareKeyboard.instance.isLogicalKeyPressed);
}
