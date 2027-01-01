import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/sizes.dart';

/// What the window does for the app: `MainFlutterWindow.swift` on the Mac, `window_channel.cc` on Linux.
abstract final class DesktopWindow {
  static const _channel = MethodChannel('pursefolk/window');

  /// Whether the system draws a title bar above the app. Without one, the app draws up to the top,
  /// moves the window itself, and leaves room for the window's buttons. With one, the button of the
  /// `WindowMenu` is in their place.
  static bool get hasTitleBar => defaultTargetPlatform == TargetPlatform.linux;

  static Future<void> drag() => _channel.invokeMethod('drag');
  static Future<void> zoom() => _channel.invokeMethod('zoom');
  static Future<void> close() => _channel.invokeMethod('close');

  /// Whether [chooseFiles] takes folders too. Otherwise they are asked for with [chooseFolders].
  static bool get choosesBoth => defaultTargetPlatform != TargetPlatform.linux;

  /// The files that the person chooses to import, or none. `file_selector` can't ask for folders with
  /// them, as the Mac does.
  static Future<List<String>> chooseFiles() async =>
      await _channel.invokeListMethod<String>('chooseFiles') ?? const [];

  /// Only where [choosesBoth] is false.
  static Future<List<String>> chooseFolders() async =>
      await _channel.invokeListMethod<String>('chooseFolders') ?? const [];

  /// Makes the folder at [path], and keeps it out of Time Machine's backups. On Linux only some backups
  /// ask for that, see `window_channel.cc`.
  static Future<void> leaveOutOfBackups(String path) =>
      _channel.invokeMethod('leaveOutOfBackups', path);

  /// While [isOn], the Mac doesn't slow the app down when its window is hidden, because other
  /// devices are waiting for it. The Mac can still go to sleep. Linux slows no app down.
  static Future<void> stayResponsive({required bool isOn}) =>
      _channel.invokeMethod('stayResponsive', isOn);

  /// What the person called this computer.
  static Future<String?> computerName() => _channel.invokeMethod('computerName');

  /// The app's own folder, which exists and is named after the app's ID.
  static Future<String> supportFolder() async =>
      (await _channel.invokeMethod<String>('supportFolder'))!;

  /// Calls [lock] whenever the screen of the computer locks or goes dark. Only a Mac says so.
  static void onScreenLocked(VoidCallback lock) => _channel.setMethodCallHandler((call) async {
    if (call.method == 'screenLocked') lock();
  });

  /// What [keepLayout] kept on this computer, for `WindowLayout`. Null if there is nothing yet.
  static Future<Map<Object?, Object?>?> layout() => _channel.invokeMapMethod('layout');
  static Future<void> keepLayout(Map<String, Object> layout) =>
      _channel.invokeMethod('keepLayout', layout);
}

/// Whether the window's buttons are over the screen, because no sidebar is under them. On the Mac they
/// are those that close it and so on, and with a title bar that of the `WindowMenu`.
class WindowButtons extends InheritedWidget {
  const WindowButtons({required this.areOver, required super.child, super.key});
  final bool areOver;

  /// What they need from the top and from the left, where nothing else can be.
  static double get below => DesktopWindow.hasTitleBar ? Sizes.belowMenu : Sizes.belowButtons;
  static double get beside => DesktopWindow.hasTitleBar ? Sizes.besideMenu : Sizes.besideButtons;

  static bool areOverScreen(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WindowButtons>()?.areOver ?? false;

  @override
  bool updateShouldNotify(WindowButtons old) => old.areOver != areOver;
}

/// A screen without a `TopBar`, which makes room for the window's buttons by itself.
class BelowWindowButtons extends StatelessWidget {
  const BelowWindowButtons({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: WindowButtons.areOverScreen(context) ? WindowButtons.below : 0),
    child: child,
  );
}

/// Moves the window like the title bar that it hasn't got. If it has one, this does nothing.
class WindowHandle extends StatelessWidget {
  const WindowHandle({required this.child, super.key});

  /// What can be pressed in it works as usual. Texts have to let the pointer through.
  final Widget child;

  // Behind the child and not around it, because then each click in it would have to wait for whether
  // it becomes a double click.
  @override
  Widget build(BuildContext context) => DesktopWindow.hasTitleBar ? child : _build();

  Widget _build() => Stack(
    children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onPanStart: (_) => DesktopWindow.drag(),
          onDoubleTap: DesktopWindow.zoom,
        ),
      ),
      child,
    ],
  );
}
