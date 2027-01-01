/// The measures that several parts share.
abstract final class Sizes {
  /// The window as it opens for the first time, and the smallest it can be. `MainFlutterWindow.swift`
  /// has them too.
  static const windowWidth = 1336.0, windowHeight = 846.0;
  static const leastWidth = 1000.0, leastHeight = 680.0;

  /// The sidebar without a choice, and how wide the person can make it.
  static const sidebar = 208.0, leastSidebar = 180.0, mostSidebar = 320.0;

  /// What a screen keeps beside a sidebar that is made wider. In the smallest window that is all there
  /// is, so no screen ever has to fit into less.
  static const leastBesideSidebar = leastWidth - sidebar;

  /// What the window's three buttons and that of the sidebar need from the top and from the left, where
  /// nothing else can be. `MainFlutterWindow.swift` says where the three are.
  static const belowButtons = 46.0, besideButtons = 116.0;

  /// The same for the buttons of the `WindowMenu` and the sidebar, whose middle is that of the [topBar].
  static const belowMenu = 56.0, besideMenu = 86.0;

  /// The panel at the right of a list, and what the list beside it keeps in any case. In the smallest
  /// window there is room for both.
  static const leastDetail = 320.0, mostDetail = 560.0, leastBesideDetail = 440.0;

  /// Of the bar at the top of a screen, with the line below it.
  static const topBar = 65.0;

  /// Between the edge of a screen and what is on it.
  static const edge = 24.0;

  /// Corners of things to press, and of panels and lists.
  static const buttonRadius = 8.0, rowRadius = 7.0;
}
