import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../parts/buttons.dart';
import '../parts/empty_state.dart';
import '../parts/glyph.dart';
import '../phone/phone_scale.dart';
import '../shell/window.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import 'device_check.dart';
import 'safety.dart';

/// Covers the whole app while [Safety.isLocked], and locks it when nobody uses it any more.
///
/// The app goes on behind it, so that syncing doesn't stop and nothing that was typed is lost.
class LockGate extends StatefulWidget {
  const LockGate({required this.child, super.key});
  final Widget child;

  /// How long a phone can be away from the app. Shorter, and it would ask again after each look into a
  /// message.
  static const longestAway = Duration(minutes: 1);

  /// How long nobody touches the window of a computer, which can be in sight all day. The computer
  /// also says when its own screen locks.
  static const longestIdle = Duration(minutes: 15);

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  late final Safety _safety = Safety.of(context);
  late final AppLifecycleListener _lifecycle;
  late final bool _onPhone = isPhone(context);
  Timer? _idle;

  /// When the phone left the app, and when somebody last did something on a computer.
  DateTime? _leftAt;
  late DateTime _usedAt;

  /// Whether nothing may be seen because a phone shows the app among the others, or will in a moment.
  bool _isCovered = false;

  /// What had the keyboard before the lock.
  FocusNode? _focused;
  bool _wasLocked = true;

  /// Whether the lock screen was drawn already.
  bool _isLockShown = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _onState);
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isListening) return;
    _isListening = true;
    _usedAt = _safety.now();
    _wasLocked = _safety.isLocked;
    _safety.addListener(_onSafety);
    _onSafety();
    // It can have opened locked.
    if (_wasLocked) _askSoon();
  }

  bool _isListening = false, _wasKnown = false;

  void _onSafety() {
    final isLocked = _safety.isLocked;
    if (isLocked && !_wasLocked) {
      _focused = FocusManager.instance.primaryFocus;
    } else if (!isLocked && _wasLocked) {
      _usedAt = _safety.now();
      // After the app can have it again.
      final focused = _focused;
      _focused = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (focused?.context?.mounted ?? false) focused!.requestFocus();
      });
    }
    _wasLocked = isLocked;
    if (!isLocked) _isLockShown = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _isLockShown = _safety.isLocked);
    // What was kept has just been read.
    if (!_wasKnown && _safety.isKnown) {
      _wasKnown = true;
      if (isLocked) _askSoon();
    }
    if (_onPhone || !_safety.locks || isLocked) {
      _idle?.cancel();
      _idle = null;
    } else {
      _idle ??= Timer.periodic(const Duration(seconds: 20), (_) => _lockIfIdle());
    }
    if (mounted) setState(() {});
  }

  void _onState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_safety.findOut());
    if (!_onPhone) return _lockIfIdle();
    switch (state) {
      case AppLifecycleState.inactive:
        // The system's own question makes the app inactive too.
        if (_safety.locks && !_safety.isAsking) setState(() => _isCovered = true);
      case AppLifecycleState.hidden:
        _leftAt ??= _safety.now();
      case AppLifecycleState.resumed:
        final wasAway = _wasAway;
        _leftAt = null;
        if (wasAway) _safety.lock();
        setState(() => _isCovered = false);
        // Not after each cancel, because some phones leave the app to ask.
        if (wasAway && _safety.isLocked) _askSoon();
      case AppLifecycleState.paused || AppLifecycleState.detached:
    }
  }

  /// Whether the phone was out of the app for so long that somebody else can have it now.
  bool get _wasAway {
    final left = _leftAt;
    if (left == null) return false;
    final shown = _safety.shownAt;
    return _isLonger(
      LockGate.longestAway,
      since: shown != null && shown.isAfter(left) ? shown : left,
    );
  }

  /// A clock that went back says nothing about how long it was.
  bool _isLonger(Duration than, {required DateTime since}) {
    final passed = _safety.now().difference(since);
    return passed.isNegative || passed >= than;
  }

  void _lockIfIdle() {
    if (_onPhone || !_isLonger(LockGate.longestIdle, since: _usedAt)) return;
    _safety.lock();
  }

  /// The computer can have slept meanwhile, and no timer runs then. So this comes before what was done.
  bool _use() {
    if (_onPhone || !_safety.locks || _safety.isLocked) return false;
    _lockIfIdle();
    if (_safety.isLocked) return true;
    _usedAt = _safety.now();
    return false;
  }

  /// The key that wakes the computer does nothing else. Those after it wait for the lock screen, because
  /// until that is there the app behind it still has the keyboard.
  KeyEventResult _onKey(KeyEvent event) =>
      _use() || _safety.isLocked && !_isLockShown ? KeyEventResult.handled : KeyEventResult.ignored;
  void _onPointer(PointerEvent event) => _use();

  /// Not on a computer that locked by itself, because nobody may be there. It waits for the button.
  void _askSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (!mounted || state != null && state != AppLifecycleState.resumed) return;
      if (_safety.isKnown && _safety.isLocked) unawaited(_safety.unlock());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    _idle?.cancel();
    _safety.removeListener(_onSafety);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLocked = _safety.isLocked, isShut = isLocked || _isCovered;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: isLocked,
          child: ExcludeSemantics(
            excluding: isShut,
            child: IgnorePointer(ignoring: isShut, child: widget.child),
          ),
        ),
        if (isShut)
          ColoredBox(
            color: context.tones.paper,
            // Nothing to press before it is known whether there is a lock.
            child: isLocked && _safety.isKnown ? _Locked(_safety) : null,
          ),
      ],
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked(this.safety);
  final Safety safety;

  @override
  Widget build(BuildContext context) {
    final screen = FocusScope(
      autofocus: true,
      child: EmptyState(
        title: 'Pursefolk is locked',
        text: 'Open it with $whatItAsksFor.',
        picture: GlyphIcon(Glyph.lock, size: 34, stroke: 1.2, color: context.tones.ink2),
        action: Button('Open', autofocus: true, onPressed: () => unawaited(safety.unlock())),
      ),
    );
    if (isPhone(context)) return SafeArea(child: PhoneScale(child: screen));
    // The window can still be moved.
    return Column(
      children: [
        const WindowHandle(child: SizedBox(height: 52, width: double.infinity)),
        Expanded(child: screen),
      ],
    );
  }
}
