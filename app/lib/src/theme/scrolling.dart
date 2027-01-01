import 'package:material_ui/material_ui.dart';

/// How everything in the app scrolls. A phone keeps Flutter's own way.
class Scrolling extends MaterialScrollBehavior {
  const Scrolling();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => switch (getPlatform(context)) {
    TargetPlatform.macOS => const MacScrollPhysics(parent: RangeMaintainingScrollPhysics()),
    _ => super.getScrollPhysics(context),
  };
}

/// Lighter than Flutter's own for the Mac, which stops soon after the fingers leave the trackpad,
/// and hardly gives way at the end of a page. Many pages are only a little longer than the window.
class MacScrollPhysics extends BouncingScrollPhysics {
  const MacScrollPhysics({super.parent}) : super(decelerationRate: ScrollDecelerationRate.fast);

  /// In pixels per second, each second, on top of the friction. Flutter has 1400.
  static const _braking = 400.0;

  @override
  MacScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      MacScrollPhysics(parent: buildParent(ancestor));

  /// Twice Flutter's for the Mac, which is as much as on an iPhone.
  @override
  double frictionFactor(double overscrollFraction) => 2 * super.frictionFactor(overscrollFraction);

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final tolerance = toleranceFor(position);
    if (velocity.abs() < tolerance.velocity && !position.outOfRange) return null;
    return BouncingScrollSimulation(
      spring: spring,
      position: position.pixels,
      velocity: velocity,
      leadingExtent: position.minScrollExtent,
      trailingExtent: position.maxScrollExtent,
      tolerance: tolerance,
      constantDeceleration: _braking,
    );
  }
}

/// A page that scrolls as a whole. A [SingleChildScrollView] would jump back from beyond its end at
/// each layout, and the rows under the pointer cause one after another while the page moves.
class PageScroll extends StatelessWidget {
  const PageScroll({required this.padding, required this.child, super.key});
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    // So that a page that fits in the window stays where it is.
    primary: false,
    // So that VoiceOver finds all of the page, and not only what is near the window.
    scrollCacheExtent: const ScrollCacheExtent.viewport(100),
    slivers: [
      SliverPadding(
        padding: padding,
        sliver: SliverToBoxAdapter(child: child),
      ),
    ],
  );
}
