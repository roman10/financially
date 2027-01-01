import 'package:material_ui/material_ui.dart';

import '../parts/command_key.dart';
import '../parts/glyph.dart';
import '../parts/panel_divider.dart';
import '../parts/pressable.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import 'sidebar.dart';
import 'window.dart';
import 'window_layout.dart';

/// The [sidebar] with [child] beside it, or only that if the person hid the sidebar. That counts
/// whatever the window shows, also before a ledger is open, because the menu and the button at the top
/// always bring it back.
///
/// The person can drag the edge of the sidebar. Its width is in here, so that a drag builds neither the
/// sidebar nor [child] again.
class WithSidebar extends StatefulWidget {
  const WithSidebar({required this.layout, required this.sidebar, required this.child, super.key});
  final WindowLayout layout;
  final Sidebar sidebar;
  final Widget child;

  @override
  State<WithSidebar> createState() => _WithSidebarState();
}

class _WithSidebarState extends State<WithSidebar> {
  // Only to know what is in them.
  final _sidebar = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _edge = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _beside = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.layout.addListener(_onLayout);
    FocusManager.instance.addListener(_onFocus);
  }

  /// What had the keyboard last beside the sidebar. A scope forgets that when Tab leaves it.
  FocusNode? _last;

  void _onFocus() {
    if (_beside.hasFocus) _last = FocusManager.instance.primaryFocus;
  }

  /// What the pointer asks for while it drags the edge, which can be more or less than there can be.
  double? _dragged;

  /// The most that this window has room for.
  double _most = Sizes.sidebar;

  double _fit(double width) => width.clamp(Sizes.leastSidebar, _most);
  double get _settled => _fit(widget.layout.sidebarWidth ?? Sizes.sidebar);

  /// Whether the pointer is so far to the left that the sidebar goes. Until it lets go, the sidebar comes
  /// back when the pointer does.
  static bool _isAway(double? dragged) => dragged != null && dragged < Sizes.leastSidebar / 2;

  void _onLayout() {
    if (widget.layout.isSidebarHidden) {
      // Its edge went with it, so nobody lets go of that any more.
      _dragged = null;
      _leaveSidebar();
    }
    setState(() {});
  }

  /// The keys would lead nowhere if they went with the sidebar.
  void _leaveSidebar() {
    if (!_sidebar.hasFocus && !_edge.hasFocus) return;
    final isThere = _beside.descendants.contains(_last);
    (isThere ? _last : _beside.traversalDescendants.firstOrNull)?.requestFocus();
  }

  void _onDragged(double width) {
    if (_isAway(width)) _leaveSidebar();
    setState(() => _dragged = width);
  }

  void _onDropped(double width) {
    setState(() => _dragged = null);
    // It has its width again when it is shown.
    if (_isAway(width)) {
      widget.layout.isSidebarHidden = true;
    } else {
      _choose(width);
    }
  }

  void _choose(double width) {
    // Pushing against the end of a narrow window is no choice.
    if (_fit(width) != _settled) widget.layout.sidebarWidth = _fit(width);
  }

  @override
  void dispose() {
    widget.layout.removeListener(_onLayout);
    FocusManager.instance.removeListener(_onFocus);
    _sidebar.dispose();
    _edge.dispose();
    _beside.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _most = (box.maxWidth - Sizes.leastBesideSidebar).floorToDouble().clamp(
        Sizes.sidebar,
        Sizes.mostSidebar,
      );
      final width = switch (_dragged) {
        final dragged? => _fit(dragged),
        null => _settled,
      };
      final isHidden = widget.layout.isSidebarHidden, isAway = isHidden || _isAway(_dragged);
      // By its place the edge would come before the screens for Tab.
      return FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          children: [
            Row(
              children: [
                if (!isAway)
                  SizedBox(
                    width: width,
                    child: InTabOrder(
                      2,
                      child: Focus(
                        focusNode: _sidebar,
                        includeSemantics: false,
                        child: widget.sidebar,
                      ),
                    ),
                  ),
                Expanded(
                  key: const ValueKey('beside'),
                  child: InTabOrder(4, child: _besideIt(isAway: isAway)),
                ),
              ],
            ),
            if (!isHidden)
              Positioned(
                key: const ValueKey('edge'),
                // The last pixel of the sidebar is the line.
                left: (isAway ? 0 : width) - 1 - PanelDivider.beforeLine,
                top: 0,
                bottom: 0,
                width: PanelDivider.width,
                child: InTabOrder(
                  3,
                  child: Focus(
                    focusNode: _edge,
                    includeSemantics: false,
                    child: PanelDivider(
                      panel: 'sidebar',
                      isAtRight: false,
                      panelWidth: width,
                      least: Sizes.leastSidebar,
                      most: _most,
                      onDragged: _onDragged,
                      onDropped: _onDropped,
                      onMoved: _choose,
                      onReset: () => widget.layout.sidebarWidth = null,
                    ),
                  ),
                ),
              ),
            Positioned(
              key: const ValueKey('button'),
              left: SidebarButton.place.left,
              top: SidebarButton.place.top,
              child: InTabOrder(1, child: SidebarButton(widget.layout)),
            ),
          ],
        ),
      );
    },
  );

  Widget _besideIt({required bool isAway}) => Stack(
    children: [
      // Not every screen has a bar to move the window by. This is behind those that have one.
      if (isAway)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: WindowButtons.below,
          child: const WindowHandle(child: SizedBox.expand()),
        ),
      Positioned.fill(
        key: const ValueKey('child'),
        child: WindowButtons(
          areOver: isAway,
          child: Focus(focusNode: _beside, includeSemantics: false, child: widget.child),
        ),
      ),
    ],
  );
}

/// Hides the sidebar and shows it again. It is right of the window's own buttons and stays there, so that
/// a second click undoes the first.
class SidebarButton extends StatelessWidget {
  const SidebarButton(this.layout, {super.key});
  final WindowLayout layout;

  /// In the window. Its middle is as high as that of the buttons beside it.
  static Rect get place => DesktopWindow.hasTitleBar
      ? const Rect.fromLTWH(46, (Sizes.topBar - 30) / 2, 30, 30)
      : const Rect.fromLTWH(78, 9, 28, 26);

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final name = layout.isSidebarHidden ? 'Show Sidebar' : 'Hide Sidebar';
    // A press on it isn't one beside the field where somebody types, which would end the typing.
    return TextFieldTapRegion(
      // Without a node of its own, what the tooltip belongs to is lost among the lines to drag.
      child: Semantics(
        container: true,
        child: Tooltip(
          message: '$name  ${CommandKey.sidebarWritten}',
          excludeFromSemantics: true,
          child: Pressable(
            onPressed: () => layout.isSidebarHidden = !layout.isSidebarHidden,
            label: name,
            radius: Sizes.rowRadius,
            builder: (context, state) => Container(
              width: place.width,
              height: place.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: state.isHovered ? tones.band : null,
                borderRadius: BorderRadius.circular(Sizes.rowRadius),
              ),
              child: GlyphIcon(Glyph.sidebar, color: tones.ink2),
            ),
          ),
        ),
      ),
    );
  }
}
