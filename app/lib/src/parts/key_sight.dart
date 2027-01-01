import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether the person moves around with the keyboard, so that what has the focus gets a ring. After
/// a click there is none, as elsewhere on the Mac.
class KeySight extends StatefulWidget {
  const KeySight({required this.child, super.key});
  final Widget child;

  static bool isOn(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeySightScope>()?.isOn ?? false;

  @override
  State<KeySight> createState() => _KeySightState();
}

class _KeySightState extends State<KeySight> {
  bool _isOn = false;

  static final _moving = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && _moving.contains(event.logicalKey)) _set(true);
    return false;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _set(false);
  }

  void _set(bool isOn) {
    if (isOn != _isOn) setState(() => _isOn = isOn);
  }

  @override
  Widget build(BuildContext context) => _KeySightScope(isOn: _isOn, child: widget.child);
}

class _KeySightScope extends InheritedWidget {
  const _KeySightScope({required this.isOn, required super.child});
  final bool isOn;

  @override
  bool updateShouldNotify(_KeySightScope old) => old.isOn != isOn;
}
