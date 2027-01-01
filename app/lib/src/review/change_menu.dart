import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'asked_all_view.dart';
import 'review_flow.dart';

/// What the field for an answer in one's own words says while it is empty.
const typeHint = 'Type what it was for';

/// What asks for an account of the person's own that isn't here, at a bank that they type.
const otherBankName = 'Another bank…';

/// What asks about one of many by itself.
const askApartName = 'Ask about it by itself';

/// A row of many that are asked together, with a menu under it that says what else it was for. It has
/// a field to type in, and all the keys go there: the arrows move, Return takes what is marked, and
/// Escape closes it.
class ChangeMenu extends StatefulWidget {
  const ChangeMenu(
    this.part, {
    required this.groupsFor,
    required this.onChanged,
    required this.onApart,
    required this.builder,
    super.key,
  });
  final AskedFor part;

  /// What there is for what is typed.
  final List<PurposeGroup> Function(String typed) groupsFor;
  final ValueChanged<Purpose> onChanged;
  final VoidCallback onApart;
  final PartRow builder;

  /// Whether the keys are for an open menu, and not for the screen it is on.
  static bool get hasFocus =>
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<_PanelState>() != null;

  @override
  State<ChangeMenu> createState() => _ChangeMenuState();
}

class _ChangeMenuState extends State<ChangeMenu> {
  final _menu = MenuController();

  /// What had the focus before the menu, and gets it back.
  FocusNode? _before;

  static const _width = 280.0, _padding = 5.0;

  void _open() {
    if (_menu.isOpen) return _menu.close();
    _before = FocusManager.instance.primaryFocus;
    _menu.open();
  }

  /// Before what was chosen leads elsewhere, which can take the focus along.
  void _close() {
    _menu.close();
    _onClosed();
  }

  void _onClosed() {
    final before = _before;
    _before = null;
    if (before?.context != null) before!.requestFocus();
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _menu,
    style: menuStyle(context.tones, alignment: Alignment.bottomRight),
    // Its right edge is where the texts of the row end.
    alignmentOffset: const Offset(-_width - 2 * _padding - 10, 0),
    // Another click closes it, and does nothing else. It could be on what files everything.
    consumeOutsideTap: true,
    onClose: _onClosed,
    menuChildren: [
      SizedBox(
        width: _width,
        child: _Panel(
          widget.part,
          groupsFor: widget.groupsFor,
          onClose: _menu.close,
          onChanged: (purpose) {
            _close();
            widget.onChanged(purpose);
          },
          onApart: () {
            _close();
            widget.onApart();
          },
        ),
      ),
    ],
    builder: (context, _, _) => widget.builder(context, _open),
  );
}

class _Panel extends StatefulWidget {
  const _Panel(
    this.part, {
    required this.groupsFor,
    required this.onChanged,
    required this.onApart,
    required this.onClose,
  });
  final AskedFor part;
  final List<PurposeGroup> Function(String typed) groupsFor;
  final ValueChanged<Purpose> onChanged;
  final VoidCallback onApart, onClose;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  final _typed = TextEditingController(), _field = FocusNode(debugLabel: 'Change');

  /// Around what is marked, so that it can be brought into sight.
  final _markedKey = GlobalKey();

  /// What Return takes, counted through all groups, with what asks by itself as the last. Null is what
  /// the row is for now, or the first that was found.
  int? _marked;

  @override
  void initState() {
    super.initState();
    _field.requestFocus();
    _showMarked();
  }

  @override
  void dispose() {
    _field.dispose();
    _typed.dispose();
    super.dispose();
  }

  List<Purpose> _all(List<PurposeGroup> groups) => [
    for (final (_, purposes) in groups) ...purposes,
  ];

  /// Null if nothing was found. Asking by itself has to be chosen.
  int? _markedIn(List<Purpose> all) {
    if (_marked case final marked?) return marked.clamp(0, all.length);
    if (all.isEmpty) return null;
    if (_typed.text.trim().isNotEmpty) return 0;
    final now = all.indexOf(widget.part.purpose!);
    return now < 0 ? null : now;
  }

  void _take(List<Purpose> all, int i) =>
      i < all.length ? widget.onChanged(all[i]) : widget.onApart();

  void _move(int by) {
    final all = _all(widget.groupsFor(_typed.text)), now = _markedIn(all);
    final next = now == null ? (by > 0 ? 0 : all.length) : (now + by).clamp(0, all.length);
    setState(() => _marked = next);
    _showMarked();
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        next < all.length ? _nameOf(all[next]) : askApartName,
        TextDirection.ltr,
      ),
    );
  }

  void _showMarked() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final marked = _markedKey.currentContext;
    if (marked == null) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(marked, alignmentPolicy: policy));
    }
  });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // While an input method puts a word together, the keys are its own.
    final TextEditingValue(:composing) = _typed.value;
    if (event is KeyUpEvent || (composing.isValid && !composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    final isShifted = HardwareKeyboard.instance.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.tab:
        _move(isShifted ? -1 : 1);
      // Held down since the row opened this, it takes nothing.
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        final all = _all(widget.groupsFor(_typed.text));
        if (event is KeyDownEvent) {
          if (_markedIn(all) case final marked?) _take(all, marked);
        }
      case LogicalKeyboardKey.escape:
        if (event is KeyDownEvent) widget.onClose();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static String _nameOf(Purpose purpose) => purpose.choice;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final groups = widget.groupsFor(_typed.text), all = _all(groups), marked = _markedIn(all);
    Widget item(int i, String name, {bool isNow = false}) => _Item(
      name,
      key: i == marked ? _markedKey : null,
      isMarked: i == marked,
      isNow: isNow,
      onPointed: () {
        if (i != marked) setState(() => _marked = i);
      },
      onPressed: () => _take(all, i),
    );
    var i = 0;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _onKey,
      // A click on what is around the field doesn't take the focus from it.
      child: TextFieldTapRegion(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(1, 1, 1, 6),
              child: Input(
                label: 'Find or make a category',
                hint: typeHint,
                controller: _typed,
                focusNode: _field,
                onChanged: (_) {
                  setState(() => _marked = null);
                  _showMarked();
                },
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 270),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (name, purposes) in groups) ...[
                      if (name != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(9, 9, 9, 3),
                          child: Text(name, style: Type.small.copyWith(color: tones.ink3)),
                        ),
                      for (final purpose in purposes)
                        item(i++, _nameOf(purpose), isNow: purpose == widget.part.purpose),
                    ],
                  ],
                ),
              ),
            ),
            const Padding(padding: EdgeInsets.symmetric(vertical: 5), child: Rule()),
            item(all.length, askApartName),
          ],
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(
    this.name, {
    required this.isMarked,
    required this.isNow,
    required this.onPointed,
    required this.onPressed,
    super.key,
  });
  final String name;

  /// Whether Return takes it, and whether the row is for this already.
  final bool isMarked, isNow;
  final VoidCallback onPointed, onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return MouseRegion(
      // Not when it comes under the pointer because the list moves.
      onHover: (event) {
        if (event.delta != Offset.zero) onPointed();
      },
      child: ExcludeFocus(
        child: Pressable(
          onPressed: onPressed,
          isSelected: isNow,
          label: name,
          builder: (context, _) => DecoratedBox(
            decoration: BoxDecoration(
              color: isMarked ? tones.chosen : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 5, 8, 5),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: Text(name, style: type(13))),
                  if (isNow) GlyphIcon(Glyph.tick, size: 14, color: tones.ink2),
                  if (isMarked) const KeyHint('return'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
