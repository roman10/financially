import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'phone_dock.dart';
import 'phone_scale.dart';

/// What the person typed lately. Choosing one only gives its line, and adds nothing.
class RecentList extends StatelessWidget {
  const RecentList(this.recent, {required this.onChosen, super.key});
  final List<Recent> recent;
  final ValueChanged<Recent> onChosen;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const GroupLabel('Add again'),
      for (final one in recent) _Row(one, onPressed: () => onChosen(one)),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row(this.recent, {required this.onPressed});
  final Recent recent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final Recent(:title, :about, :amount, :cameIn) = recent;
    final tones = context.tones, hasLargeText = MediaQuery.textScalerOf(context).scale(10) > 16;
    Text line(String text, TextStyle style) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final size = Text(amount, style: Type.name.copyWith(color: cameIn ? tones.cameIn : null));
    return ListRow(
      onPressed: onPressed,
      label: [title, about, amount].join(', '),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(title, Type.name),
                if (hasLargeText) size,
                line(about, Type.small.copyWith(color: tones.ink3)),
              ],
            ),
          ),
          if (!hasLargeText) size,
        ],
      ),
    );
  }
}

/// Asks which of [recent] to add again, on a card that grows out of the dock's button for a new entry.
/// Null if the person changed their mind. [folded] is how the dock is, as in [DockShape].
Future<Recent?> chooseRecent(BuildContext context, List<Recent> recent, {required double folded}) =>
    Navigator.of(context, rootNavigator: true).push(
      _RecentRoute(
        recent,
        folded: folded,
        transitionDuration: motion(context, 260),
        reverseTransitionDuration: motion(context, 160),
      ),
    );

class _RecentRoute extends PopupRoute<Recent> {
  _RecentRoute(
    this.recent, {
    required this.folded,
    required this.transitionDuration,
    required this.reverseTransitionDuration,
  });
  final List<Recent> recent;
  final double folded;

  @override
  final Duration transitionDuration, reverseTransitionDuration;
  @override
  Color get barrierColor => const Color(0x33211B1E);
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => 'Close';

  /// Between the button and the card.
  static const _gap = 10.0;

  @override
  Widget buildPage(BuildContext context, Animation<double> _, Animation<double> _) =>
      // It is above the frame, so it needs the size of the phone's text itself.
      PhoneScale(child: Builder(builder: _card));

  Widget _card(BuildContext context) {
    final size = MediaQuery.sizeOf(context), shape = DockShape.of(context);
    final plus = shape.plus(folded), most = plus.right - shape.pill(folded).left;
    return Stack(
      children: [
        Positioned(
          right: size.width - plus.right,
          bottom: size.height - plus.top + _gap,
          width: min(most, MediaQuery.textScalerOf(context).scale(285)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: plus.top - _gap - MediaQuery.viewPaddingOf(context).top - 12,
            ),
            child: _Grown(
              animation!,
              from: Offset(-plus.width / 2, _gap + plus.height / 2),
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: 'Add again',
                child: DecoratedBox(
                  decoration: dockSurface(context, radius: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(7),
                      child: RecentList(recent, onChosen: (one) => Navigator.of(context).pop(one)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Grows out of a point that is [from] its bottom right corner, and goes back into it.
class _Grown extends StatelessWidget {
  const _Grown(this.animation, {required this.from, required this.child});
  final Animation<double> animation;
  final Offset from;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final at = animation.value, grown = Curves.easeOutCubic.transform(at);
      return Opacity(
        opacity: const Interval(0, 0.5).transform(at),
        child: Transform.scale(
          scale: 0.3 + 0.7 * grown,
          alignment: Alignment.bottomRight,
          origin: from,
          child: child,
        ),
      );
    },
  );
}
