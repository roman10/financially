import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../parts/key_sight.dart';
import '../screen.dart';

/// Something in a [KeyList]. It has a [height] that is known before it's built, so that any row can
/// be scrolled to.
sealed class KeyItem {
  const KeyItem(this.height);
  final double height;
}

/// The name of a group.
final class KeyHeading extends KeyItem {
  const KeyHeading(super.height, this.child);
  final Widget child;
}

/// Something that can be chosen.
final class KeyRow extends KeyItem {
  const KeyRow(super.height, {required this.id, required this.label, required this.builder});
  final String id;

  /// What VoiceOver says.
  final String label;
  final Widget Function(BuildContext context, bool isChosen) builder;
}

/// A long list that is one stop for the keyboard. The arrow keys choose in it at once, as in the
/// Finder, and what is chosen is always in sight.
class KeyList extends StatefulWidget {
  const KeyList({
    required this.label,
    required this.items,
    required this.chosen,
    required this.onChoose,
    this.onOpen,
    this.autofocus = false,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// What the list is, for VoiceOver.
  final String label;
  final List<KeyItem> items;

  /// The id of a [KeyRow].
  final String? chosen;
  final void Function(String id) onChoose;

  /// What return does with the chosen one, and a double click with any.
  final void Function(String id)? onOpen;
  final bool autofocus;
  final EdgeInsets padding;

  @override
  State<KeyList> createState() => _KeyListState();
}

class _KeyListState extends State<KeyList> {
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _isFocused = false;

  /// Where each item starts, and then where the last one ends.
  late List<double> _tops = _measure();

  List<double> _measure() {
    var top = widget.padding.top;
    return [top, for (final item in widget.items) top += item.height];
  }

  int get _at => widget.items.indexWhere((item) => item is KeyRow && item.id == widget.chosen);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(isFirst: true));
  }

  @override
  void didUpdateWidget(KeyList old) {
    super.didUpdateWidget(old);
    if (!identical(old.items, widget.items)) _tops = _measure();
    if (old.chosen != widget.chosen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls to what is chosen, if it isn't in sight.
  void _show({bool isFirst = false}) {
    final at = _at;
    if (!mounted || at < 0 || !_scroll.hasClients) return;
    final position = _scroll.position, view = position.viewportDimension;
    // The name of its group comes along.
    final from = at > 0 && widget.items[at - 1] is KeyHeading ? at - 1 : at;
    final top = _tops[from] - widget.padding.top, bottom = _tops[at + 1] + widget.padding.bottom;
    final double to;
    if (top >= position.pixels && bottom <= position.pixels + view) return;
    if (isFirst) {
      to = (top + bottom - view) / 2;
    } else {
      to = top < position.pixels ? top : bottom - view;
    }
    _scroll.jumpTo(to.clamp(0.0, position.maxScrollExtent));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || CommandKey.isPressed) {
      return KeyEventResult.ignored;
    }
    final KeyList(:items, :chosen, :onOpen) = widget;
    final rows = [
      for (final (i, item) in items.indexed)
        if (item is KeyRow) i,
    ];
    if (rows.isEmpty) return KeyEventResult.ignored;
    final now = rows.indexOf(_at), last = rows.length - 1;
    final page = _scroll.position.viewportDimension ~/ items[rows.first].height - 1;
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => now + 1,
      LogicalKeyboardKey.arrowUp => now < 0 ? last : now - 1,
      LogicalKeyboardKey.pageDown => now + page,
      LogicalKeyboardKey.pageUp => now - page,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      _ => null,
    };
    if (next != null) {
      widget.onChoose((items[rows[next.clamp(0, last)]] as KeyRow).id);
      return KeyEventResult.handled;
    }
    final isReturn =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isReturn || now < 0 || onOpen == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) onOpen(chosen!);
    return KeyEventResult.handled;
  }

  void _choose(String id) {
    _focus.requestFocus();
    widget.onChoose(id);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: widget.label,
    child: Focus(
      focusNode: _focus,
      autofocus: widget.autofocus,
      includeSemantics: false,
      onKeyEvent: _onKey,
      onFocusChange: (isOn) => setState(() => _isFocused = isOn),
      child: Scrollbar(
        controller: _scroll,
        child: ListView.custom(
          controller: _scroll,
          padding: widget.padding,
          itemExtentBuilder: (i, _) => i < widget.items.length ? widget.items[i].height : null,
          childrenDelegate: _Items(
            (context, i) => switch (widget.items[i]) {
              KeyHeading(:final child) => child,
              final KeyRow row => _Row(
                row,
                isChosen: row.id == widget.chosen,
                isFocused: _isFocused && row.id == widget.chosen,
                onChoose: () => _choose(row.id),
                onOpen: widget.onOpen == null ? null : () => widget.onOpen!(row.id),
              ),
            },
            childCount: widget.items.length,
            height: _tops.last - _tops.first,
          ),
        ),
      ),
    ),
  );
}

/// Knows how high all items are together. The list would guess it from those on screen, and then not
/// scroll far enough.
class _Items extends SliverChildBuilderDelegate {
  const _Items(super.builder, {required super.childCount, required this.height});
  final double height;

  @override
  double estimateMaxScrollOffset(int first, int last, double leading, double trailing) => height;
}

class _Row extends StatefulWidget {
  const _Row(
    this.row, {
    required this.isChosen,
    required this.isFocused,
    required this.onChoose,
    required this.onOpen,
  });
  final KeyRow row;
  final bool isChosen, isFocused;
  final VoidCallback onChoose;
  final VoidCallback? onOpen;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _isHovered = false;
  Duration _pressed = Duration.zero;

  /// Waiting to see whether a second click comes would hold up the first.
  void _onDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    final isSecond = event.timeStamp - _pressed < kDoubleTapTimeout;
    _pressed = event.timeStamp;
    isSecond && widget.onOpen != null ? widget.onOpen!() : widget.onChoose();
  }

  @override
  Widget build(BuildContext context) {
    final _Row(:row, :isChosen, :isFocused) = widget;
    final tones = context.tones;
    return Semantics(
      container: true,
      button: true,
      selected: isChosen,
      focusable: true,
      focused: isFocused,
      label: row.label,
      excludeSemantics: true,
      onTap: widget.onChoose,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          child: CustomPaint(
            foregroundPainter: isFocused && KeySight.isOn(context)
                ? FocusRing(tones.lead, Sizes.rowRadius)
                : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isChosen
                    ? tones.chosen
                    : _isHovered
                    ? tones.sunk
                    : null,
                borderRadius: BorderRadius.circular(Sizes.rowRadius),
              ),
              child: row.builder(context, isChosen),
            ),
          ),
        ),
      ),
    );
  }
}
