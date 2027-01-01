import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Hides every amount in the app while [Safety.hidesAmounts], and shows them again. There is one, around
/// the whole app, because [Money] is asked for the same everywhere.
class HidesAmounts extends StatefulWidget {
  const HidesAmounts(this.safety, {required this.child, super.key});
  final Safety safety;
  final Widget child;

  @override
  State<HidesAmounts> createState() => _HidesAmountsState();
}

class _HidesAmountsState extends State<HidesAmounts> {
  @override
  void initState() {
    super.initState();
    // Before anything is asked.
    Money.isHidden = widget.safety.hidesAmounts;
    widget.safety.addListener(_onChange);
  }

  @override
  void didUpdateWidget(HidesAmounts old) {
    super.didUpdateWidget(old);
    if (old.safety == widget.safety) return;
    old.safety.removeListener(_onChange);
    widget.safety.addListener(_onChange);
    _onChange();
  }

  @override
  void dispose() {
    widget.safety.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (Money.isHidden == widget.safety.hidesAmounts) return;
    Money.isHidden = widget.safety.hidesAmounts;
    // Nothing can be told to build again while something is being built.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => _writeAgain())
        ..scheduleFrame();
    } else {
      _writeAgain();
    }
  }

  void _writeAgain() {
    if (mounted) context.visitChildElements(_writeAgainIn);
  }

  /// Any widget can write amounts, also those over the window. They keep what they know, so that nothing
  /// is scrolled or typed anew.
  static void _writeAgainIn(Element element) {
    if (element.widget case App(:final ledger)) ledger.askAgain();
    element
      ..markNeedsBuild()
      ..visitChildren(_writeAgainIn);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Hides all amounts with one press, and shows them with another.
class AmountsEye extends StatelessWidget {
  const AmountsEye({super.key});

  /// How wide and high it is on a computer, and on a phone.
  static const size = 30.0, phoneSize = 44.0;

  /// What the menu calls it too.
  static String labelOf(Safety safety) => safety.hidesAmounts ? 'Show Amounts' : 'Hide Amounts';

  @override
  Widget build(BuildContext context) {
    final safety = Safety.watch(context), hides = safety.hidesAmounts;
    final label = hides ? 'Show amounts' : 'Hide amounts', tones = context.tones;
    final onPhone = isPhone(context), agents = App.of(context).agents;
    if (agents == null) return _build(label, safety, tones, onPhone: onPhone);
    return ListenableBuilder(
      listenable: agents,
      builder: (context, _) => _build(
        label,
        safety,
        tones,
        onPhone: onPhone,
        // Or the person would think that the dots are for everybody.
        also: agents.isConnected ? 'This is only for your screen. AI apps still get them.' : null,
      ),
    );
  }

  Widget _build(String label, Safety safety, Tones tones, {required bool onPhone, String? also}) {
    final hides = safety.hidesAmounts;
    return Tooltip(
      message: [label, ?also].join('\n'),
      excludeFromSemantics: true,
      child: Pressable(
        onPressed: () => safety.hidesAmounts = !hides,
        label: [label, ?also].join('. '),
        radius: Sizes.rowRadius,
        builder: (context, state) => SizedBox.square(
          dimension: onPhone ? phoneSize : size,
          child: Center(
            child: GlyphIcon(
              hides ? Glyph.eyeShut : Glyph.eye,
              size: onPhone ? 20 : 17,
              color: state.isHovered ? tones.ink : tones.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

/// In place of a text that has amounts all over.
const hiddenText = 'Hidden while amounts are.';

/// Lets a person see the amounts in one part of the app while all others stay hidden, because nobody can
/// answer a question about an amount without it. An [AmountsLink] in it does that.
///
/// They hide again when it goes away, so give it a key that is another one for each question.
class AmountsHere extends StatefulWidget {
  const AmountsHere({required this.what, required this.builder, super.key});

  /// What they are shown in, such as “question”.
  final String what;
  final WidgetBuilder builder;

  /// Whether amounts can be read at [context] though they are hidden everywhere else.
  static bool areShown(BuildContext context) => _ShownHere.maybeOf(context)?.isShown ?? false;

  /// Does [write] with every digit if [areShown]. Only for what it writes at once: a function that is
  /// called later, such as a builder, needs the texts from here or has to do the same.
  static T write<T>(BuildContext context, T Function() write) =>
      areShown(context) ? Money.exactly(write) : write();

  @override
  State<AmountsHere> createState() => _AmountsHereState();
}

class _AmountsHereState extends State<AmountsHere> {
  bool _isShown = false;

  @override
  Widget build(BuildContext context) {
    // The next time that they are hidden, these are too.
    if (!Safety.watch(context).hidesAmounts) _isShown = false;
    return _ShownHere(
      isShown: _isShown,
      what: widget.what,
      onChanged: (isShown) => setState(() => _isShown = isShown),
      child: Builder(builder: widget.builder),
    );
  }
}

class _ShownHere extends InheritedWidget {
  const _ShownHere({
    required this.isShown,
    required this.what,
    required this.onChanged,
    required super.child,
  });
  final bool isShown;
  final String what;
  final ValueChanged<bool> onChanged;

  static _ShownHere? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShownHere>();

  @override
  bool updateShouldNotify(_ShownHere old) => old.isShown != isShown || old.what != what;
}

/// Says that amounts are hidden, and shows those of the [AmountsHere] around it. Nothing while no amount
/// is hidden.
class AmountsLink extends StatelessWidget {
  const AmountsLink({this.padding = EdgeInsets.zero, super.key});

  /// Around it if it is there.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final here = _ShownHere.maybeOf(context);
    if (here == null || !Safety.watch(context).hidesAmounts) return const SizedBox.shrink();
    final _ShownHere(:isShown, :what, :onChanged) = here;
    return Padding(
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          GlyphIcon(isShown ? Glyph.eye : Glyph.eyeShut, size: 15, color: context.tones.ink2),
          Flexible(
            child: TextLink(
              isShown ? 'Hide them' : 'Show them here',
              said: isShown ? 'Shown only in this $what.' : 'Amounts are hidden.',
              isAlone: true,
              onPressed: () => onChanged(!isShown),
            ),
          ),
        ],
      ),
    );
  }
}

/// Covers a bank's file while amounts are hidden, because they can be anywhere in it. Whoever wants to see
/// it can, without showing the others. In an [AmountsHere] it is shown together with the amounts there.
class CoveredFile extends StatefulWidget {
  const CoveredFile({required this.child, super.key});
  final Widget child;

  @override
  State<CoveredFile> createState() => _CoveredFileState();
}

class _CoveredFileState extends State<CoveredFile> {
  bool _isShown = false;

  @override
  Widget build(BuildContext context) {
    if (!Safety.watch(context).hidesAmounts) {
      // The next time that they are hidden, this is too.
      _isShown = false;
      return widget.child;
    }
    final here = _ShownHere.maybeOf(context);
    if (here?.isShown ?? _isShown) return widget.child;
    return EmptyState(
      title: 'Amounts are hidden',
      text: 'This file has them as your bank wrote them.',
      action: Button(
        'Show this file',
        onPressed: () => here == null ? setState(() => _isShown = true) : here.onChanged(true),
      ),
    );
  }
}
