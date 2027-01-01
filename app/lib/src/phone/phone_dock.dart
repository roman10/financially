import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'phone_tab.dart';

/// Where the dock is on a phone of some size. In each method, `folded` goes from 0, with every tab, to
/// 1, with only the chosen one.
@immutable
class DockShape {
  const DockShape._(this._left, this._width, this._bottom);

  factory DockShape.of(BuildContext context) {
    final size = MediaQuery.sizeOf(context), safe = MediaQuery.viewPaddingOf(context).bottom;
    final width = min(size.width - 2 * (size.width < 360 ? 12 : 16), 440.0);
    // Beside the line at the bottom of an iPhone there is room. Android can have buttons there.
    final isApple = Theme.of(context).platform == TargetPlatform.iOS;
    final up = isApple ? max(safe - 14, 12.0) : safe + 12;
    return DockShape._((size.width - width) / 2, width, size.height - up);
  }

  final double _left, _width, _bottom;

  static const _open = 62.0, _folded = 50.0, gap = 8.0;

  static double _heightAt(double folded) => lerpDouble(_open, _folded, folded)!;

  /// Of what is left free at the bottom of a page, so that its end can be seen above the dock.
  double roomIn(Size size) => size.height - _bottom + _open;

  Rect pill(double folded) {
    final height = _heightAt(folded);
    return Rect.fromLTWH(
      _left,
      _bottom - height,
      lerpDouble(_width - _open - gap, height, folded)!,
      height,
    );
  }

  Rect plus(double folded) {
    final height = _heightAt(folded);
    return Rect.fromLTWH(_left + _width - height, _bottom - height, height, height);
  }

  /// Around a bar of a page as large as [size]: above the dock, and between its two parts once it is
  /// folded.
  EdgeInsets aroundBar(double folded, Size size) {
    final right = size.width - _left - _width, up = size.height - _bottom;
    return EdgeInsets.lerp(
      EdgeInsets.only(left: _left, right: right, bottom: up + _open + gap),
      EdgeInsets.only(left: _left + _folded + gap, right: right + _folded + gap, bottom: up),
      folded,
    )!;
  }

  @override
  bool operator ==(Object other) =>
      other is DockShape &&
      other._left == _left &&
      other._width == _width &&
      other._bottom == _bottom;
  @override
  int get hashCode => Object.hash(_left, _width, _bottom);
}

/// Lets a page keep something of its own beside the dock.
class DockScope extends InheritedWidget {
  const DockScope({required this.folded, required this.unfold, required super.child, super.key});

  /// From 0, with every tab, to 1.
  final Animation<double> folded;
  final VoidCallback unfold;

  static DockScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockScope>()!;

  @override
  bool updateShouldNotify(DockScope old) => old.folded != folded;
}

/// What the dock is made of, and what belongs to it: a sheet a little above the page.
BoxDecoration dockSurface(BuildContext context, {double radius = 31}) {
  final tones = context.tones, isDark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: isDark ? tones.sunk : tones.paper,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: tones.line),
    boxShadow: [
      BoxShadow(
        color: isDark ? const Color(0x66000000) : const Color(0x1F211B1E),
        blurRadius: 22,
        offset: const Offset(0, 7),
      ),
    ],
  );
}

/// Lets what scrolls by fade out behind the dock, so that no number is cut in two. It goes over the
/// whole page, and there is nothing of it on a page without the dock.
class DockFade extends StatelessWidget {
  const DockFade({this.bar = 0, super.key});

  /// How high a bar of the page is that is above the dock until that is folded.
  final double bar;

  @override
  Widget build(BuildContext context) {
    final room = DockShape.of(context).roomIn(MediaQuery.sizeOf(context));
    if (MediaQuery.paddingOf(context).bottom != room) return const SizedBox.shrink();
    final folded = DockScope.of(context).folded, paper = context.tones.paper;
    final fade = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [paper.withValues(alpha: 0), paper.withValues(alpha: 0.88), paper],
          stops: const [0, 0.55, 1],
        ),
      ),
    );
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: folded,
        child: fade,
        builder: (context, fade) => Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: double.infinity,
            height: room + 10 + lerpDouble(bar, -12, folded.value)!,
            child: fade,
          ),
        ),
      ),
    );
  }
}

/// The way to the main pages, over the bottom of the one on screen, and to a new entry beside it.
class PhoneDock extends StatelessWidget {
  const PhoneDock({
    required this.tab,
    required this.folded,
    required this.shown,
    required this.isShown,
    required this.onTab,
    required this.onAdd,
    required this.onAddAgain,
    required this.onUnfold,
    super.key,
  });
  final PhoneTab tab;

  /// See [DockShape].
  final Animation<double> folded;

  /// From 0, when it is away, to 1.
  final Animation<double> shown;

  /// Whether it is there to be pressed, or will be soon.
  final bool isShown;
  final ValueChanged<PhoneTab> onTab;
  final VoidCallback onAdd, onUnfold;

  /// When the button for a new entry is held.
  final VoidCallback onAddAgain;

  @override
  Widget build(BuildContext context) {
    final shape = DockShape.of(context);
    return IgnorePointer(
      ignoring: !isShown,
      child: ExcludeSemantics(
        excluding: !isShown,
        child: ExcludeFocus(
          excluding: !isShown,
          child: FadeTransition(
            opacity: shown,
            child: AnimatedBuilder(
              animation: Listenable.merge([folded, shown]),
              builder: (context, _) {
                final fold = folded.value, down = Offset(0, 20 * (1 - shown.value));
                return Stack(
                  children: [
                    Positioned.fromRect(
                      rect: shape.pill(fold).shift(down),
                      child: _Tabs(
                        tab,
                        fold: fold,
                        openWidth: shape.pill(0).width,
                        onTab: onTab,
                        onUnfold: onUnfold,
                      ),
                    ),
                    Positioned.fromRect(
                      rect: shape.plus(fold).shift(down),
                      child: _Plus(onAdd, onHeld: onAddAgain),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Plus extends StatelessWidget {
  const _Plus(this.onPressed, {required this.onHeld});
  final VoidCallback onPressed, onHeld;

  @override
  Widget build(BuildContext context) => _Squeezed(
    child: Pressable(
      onPressed: onPressed,
      onHeld: ('Add again', onHeld),
      label: 'Add an entry',
      radius: 31,
      builder: (context, _) => DecoratedBox(
        decoration: dockSurface(context)
            .copyWith(color: context.tones.lead, border: const Border()),
        child: Center(
          child: GlyphIcon(Glyph.plus, size: 24, stroke: 1.8, color: context.tones.onLead),
        ),
      ),
    ),
  );
}

class _Tabs extends StatefulWidget {
  const _Tabs(
    this.tab, {
    required this.fold,
    required this.openWidth,
    required this.onTab,
    required this.onUnfold,
  });
  final PhoneTab tab;
  final double fold, openWidth;
  final ValueChanged<PhoneTab> onTab;
  final VoidCallback onUnfold;

  @override
  State<_Tabs> createState() => _TabsState();
}

/// From where to where something is, from the left.
typedef _Span = ({double left, double right});

class _TabsState extends State<_Tabs> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, value: 1);

  /// The tab before this one, and where the marker was when it began to move.
  late PhoneTab _last = widget.tab;
  _Span? _from;

  static const _edge = 5.0, _leastSide = 4.0;

  // The front of the marker goes first and its back follows, so that it stretches on the way.
  static const _front = Interval(0, 0.68, curve: Curves.easeOutCubic);
  static const _back = Interval(0.1, 1, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_Tabs old) {
    super.didUpdateWidget(old);
    if (old.tab == widget.tab) return;
    _from = _markerTo(_layOut().spans[old.tab.index]);
    _last = old.tab;
    _move
      ..duration = motion(context, 420)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  /// Where the marker is now, on its way to [to].
  _Span _markerTo(_Span to) {
    final from = _from ?? to, v = _move.value;
    final isRight = to.left > from.left;
    return (
      left: lerpDouble(from.left, to.left, (isRight ? _back : _front).transform(v))!,
      right: lerpDouble(from.right, to.right, (isRight ? _front : _back).transform(v))!,
    );
  }

  /// Each tab is as wide as its word needs, and what is left is shared. All words have one size, which
  /// is smaller on the narrowest phones.
  ({List<_Span> spans, double size}) _layOut() {
    // The dock can't grow, and its pictures say it too.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final wanted = scaler.scale(10), room = widget.openWidth - 2 * _edge;
    final widths = [for (final tab in PhoneTab.values) _widthOf(tab.title, wanted)];
    final all = widths.fold(0.0, (a, b) => a + b), count = widths.length;
    final fit = min(1.0, (room - 2 * _leastSide * count) / all);
    final side = (room - all * fit) / (2 * count);
    var left = _edge;
    return (
      size: wanted * fit,
      spans: [for (final width in widths) (left: left, right: left += width * fit + 2 * side)],
    );
  }

  static TextStyle _style(double size) => type(size, weight: 590, height: 1.3);

  double _widthOf(String text, double size) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(_style(size))),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final (:spans, :size) = _layOut();
    return DecoratedBox(
      decoration: dockSurface(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(31),
        child: LayoutBuilder(
          builder: (context, box) => AnimatedBuilder(
            animation: _move,
            builder: (context, _) {
              final fold = widget.fold;
              final whole = (left: _edge, right: box.maxWidth - _edge);
              _Span folded(_Span span) => (
                left: lerpDouble(span.left, whole.left, fold)!,
                right: lerpDouble(span.right, whole.right, fold)!,
              );
              final marker = folded(_markerTo(spans[widget.tab.index]));
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: marker.left,
                    width: max(marker.right - marker.left, 0),
                    top: _edge,
                    bottom: _edge,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.tones.lead.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                  ),
                  for (final tab in PhoneTab.values)
                    if (tab == widget.tab || fold < 0.5)
                      _placed(
                        tab,
                        tab == widget.tab ? folded(spans[tab.index]) : spans[tab.index],
                        size,
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _placed(PhoneTab tab, _Span span, double size) {
    final isChosen = tab == widget.tab, fold = widget.fold, isFolded = isChosen && fold > 0.5;
    final chosen = isChosen
        ? _move.value
        : tab == _last
        ? 1 - _move.value
        : 0.0;
    return Positioned(
      // So that a finger on it stays on the same one.
      key: ValueKey(tab),
      left: span.left,
      width: max(span.right - span.left, 0),
      top: 0,
      bottom: 0,
      child: Opacity(
        opacity: isChosen ? 1 : (1 - 2 * fold).clamp(0, 1),
        child: _Squeezed(
          child: Pressable(
            onPressed: isFolded ? widget.onUnfold : () => widget.onTab(tab),
            isSelected: isChosen,
            label: isFolded ? '${tab.title}. Show the other pages' : tab.title,
            radius: 26,
            builder: (context, _) =>
                _Tab(tab, chosen: chosen, isComing: isChosen, fold: fold, style: _style(size)),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab(
    this.tab, {
    required this.chosen,
    required this.isComing,
    required this.fold,
    required this.style,
  });
  final PhoneTab tab;

  /// From 0 to 1.
  final double chosen;

  /// Whether [chosen] goes up. Its picture is drawn anew then, and otherwise only fades.
  final bool isComing;
  final double fold;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, soon = Curves.easeOut.transform(chosen);
    return OverflowBox(
      maxWidth: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            children: [
              GlyphIcon(tab.glyph, size: 22, color: tones.ink2.withValues(alpha: 1 - soon)),
              if (chosen > 0)
                GlyphIcon(
                  tab.glyph,
                  size: 22,
                  stroke: 1.9,
                  color: tones.lead.withValues(alpha: isComing ? 1 : soon),
                  drawn: isComing ? Curves.easeInOut.transform(chosen) : 1,
                ),
            ],
          ),
          ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 1 - fold,
              child: Opacity(
                opacity: (1 - 2 * fold).clamp(0, 1),
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    tab.title,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: style.copyWith(color: Color.lerp(tones.ink2, tones.lead, soon)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gives way a little under a finger, and springs back.
class _Squeezed extends StatefulWidget {
  const _Squeezed({required this.child});
  final Widget child;

  @override
  State<_Squeezed> createState() => _SqueezedState();
}

class _SqueezedState extends State<_Squeezed> {
  bool _isDown = false;

  void _press(bool isDown) => setState(() => _isDown = isDown);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _press(true),
    onPointerUp: (_) => _press(false),
    onPointerCancel: (_) => _press(false),
    child: AnimatedScale(
      scale: _isDown ? 0.92 : 1,
      duration: motion(context, _isDown ? 90 : 280),
      curve: _isDown ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}
