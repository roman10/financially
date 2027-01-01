import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// A page that grows out of what was pressed for it, and goes back into it.
class RevealRoute extends PageRoute<void> {
  RevealRoute({
    required Page<void> page,
    required this.childOf,
    required this.from,
    required this.transitionDuration,
  }) : super(settings: page);

  /// What the page shows now, because the page can become another one.
  final Widget Function(Page<void> page) childOf;

  /// Where it grows from. That is round.
  final Rect Function() from;

  @override
  final Duration transitionDuration;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;

  @override
  Widget buildPage(BuildContext context, Animation<double> _, Animation<double> _) =>
      childOf(settings as Page<void>);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> _,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final at = animation.value;
      final grown = (at < 1 ? Curves.easeInOutCubicEmphasized : Curves.linear).transform(at);
      return ClipPath(
        clipper: _Growing(from(), grown),
        clipBehavior: at < 1 ? Clip.antiAlias : Clip.none,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            child!,
            if (at < 1)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: context.tones.lead.withValues(
                      alpha: 1 - const Interval(0.1, 0.6).transform(at),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _Growing extends CustomClipper<Path> {
  const _Growing(this.from, this.grown);
  final Rect from;
  final double grown;

  @override
  Path getClip(Size size) => Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.lerp(from, Offset.zero & size, grown)!,
        Radius.circular(lerpDouble(from.shortestSide / 2, 0, grown)!),
      ),
    );

  @override
  bool shouldReclip(_Growing old) => old.from != from || old.grown != grown;
}
