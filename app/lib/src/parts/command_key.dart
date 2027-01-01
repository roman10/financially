import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The key that menus and shortcuts are pressed with, and how it is written: ⌘ on the Mac and Ctrl on
/// Linux. Everything that has to do with it asks here.
abstract final class CommandKey {
  static bool get _isControl => defaultTargetPlatform == TargetPlatform.linux;

  static SingleActivator and(
    LogicalKeyboardKey key, {
    bool alt = false,
    bool includeRepeats = true,
  }) => SingleActivator(
    key,
    meta: !_isControl,
    control: _isControl,
    alt: alt,
    includeRepeats: includeRepeats,
  );

  /// Shows and hides the sidebar: ⌃⌘S as in the Mac's own apps, and F9 as in those of GNOME.
  static SingleActivator get sidebar => _isControl
      ? const SingleActivator(LogicalKeyboardKey.f9)
      : const SingleActivator(LogicalKeyboardKey.keyS, meta: true, control: true);

  /// How the system writes [sidebar].
  static String get sidebarWritten => _isControl ? 'F9' : '⌃⌘S';

  /// Hides and shows all amounts: ⇧⌘H on the Mac, as ⌘H hides the app, and Ctrl+Shift+H on Linux.
  static SingleActivator get amounts => SingleActivator(
    LogicalKeyboardKey.keyH,
    meta: !_isControl,
    control: _isControl,
    shift: true,
    includeRepeats: false,
  );

  /// Goes back: ⌘[ on the Mac, and Alt+Left on Linux.
  static SingleActivator get back => _isControl
      ? const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true)
      : const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true);

  static bool get isPressed => _isControl
      ? HardwareKeyboard.instance.isControlPressed
      : HardwareKeyboard.instance.isMetaPressed;

  /// Whether a key is held that makes something else of the next one, so that a list leaves it alone.
  static bool get isAnotherPressed {
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isAltPressed ||
        (_isControl ? keyboard.isMetaPressed : keyboard.isControlPressed);
  }

  /// How the system writes it with [key], as in “⌘ Return” or “⌥⌘1”, or “Ctrl+Return” or “Ctrl+Alt+1”.
  static String write(String key, {bool alt = false}) => _isControl
      ? 'Ctrl+${alt ? 'Alt+' : ''}$key'
      : '${alt ? '⌥' : ''}⌘${key.length > 1 ? ' ' : ''}$key';
}
