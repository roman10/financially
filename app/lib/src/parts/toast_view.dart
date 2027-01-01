import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart' show hideAmountsIn;

import '../shell/toasts.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import 'buttons.dart';
import 'glyph.dart';
import 'pressable.dart';

/// Where the messages of [toasts] appear, over the bottom of the window.
class ToastView extends StatelessWidget {
  const ToastView(this.toasts, {super.key});
  final Toasts toasts;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: toasts,
    builder: (context, _) => AnimatedSwitcher(
      duration: motion(context, 120),
      child: toasts.shown == null ? const SizedBox.shrink() : _card(toasts.shown!),
    ),
  );

  Widget _card(Toast toast) => _ToastCard(
    toast,
    // While it fades out, there can be a new one already, which isn't its to take away.
    onGone: () {
      if (toasts.shown == toast) toasts.dismiss();
    },
    key: ObjectKey(toast),
  );
}

/// Lets Esc take away the message of [toasts], if nothing nearer to the focus wants that key.
class EscDismissesToast extends StatefulWidget {
  const EscDismissesToast(this.toasts, {required this.child, super.key});
  final Toasts toasts;
  final Widget child;

  @override
  State<EscDismissesToast> createState() => _EscDismissesToastState();
}

class _EscDismissesToastState extends State<EscDismissesToast> {
  late final _dismiss = _DismissToast(() => widget.toasts);

  @override
  Widget build(BuildContext context) =>
      Actions(actions: {DismissIntent: _dismiss}, child: widget.child);
}

class _DismissToast extends Action<DismissIntent> {
  _DismissToast(this._toasts);
  final Toasts Function() _toasts;

  @override
  bool isEnabled(DismissIntent intent) => _toasts().shown != null;

  @override
  void invoke(DismissIntent intent) => _toasts().dismiss();
}

class _ToastCard extends StatefulWidget {
  const _ToastCard(this.toast, {required this.onGone, super.key});
  final Toast toast;
  final VoidCallback onGone;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> {
  static const _usual = Duration(seconds: 6), _underPointer = Duration(seconds: 30);

  Timer? _timer;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _goAfter(_usual);
    // The Mac may not say that the pointer left if another app is in front by then.
    _lifecycle = AppLifecycleListener(onInactive: () => _goAfter(_usual));
  }

  void _goAfter(Duration time) {
    _timer?.cancel();
    if (!widget.toast.stays) _timer = Timer(time, widget.onGone);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, onPhone = isPhone(context);
    final text = Semantics(
      liveRegion: true,
      child: Text(hideAmountsIn(widget.toast.text), style: TextStyle(color: tones.onInk)),
    );
    final buttons = [
      for (final (label, act) in widget.toast.actions)
        TextLink(
          label,
          isAlone: true,
          style: TextStyle(color: tones.onInk),
          onPressed: () {
            // First, because what it does may say something new.
            widget.onGone();
            act();
          },
        ),
      // One that stays has its own button, and a phone has no pointer to keep it there.
      if (!widget.toast.stays && !onPhone)
        Pressable(
          onPressed: widget.onGone,
          label: 'Dismiss',
          builder: (context, state) => Padding(
            padding: const EdgeInsets.all(4),
            child: Opacity(
              opacity: state.isHovered ? 1 : 0.7,
              child: GlyphIcon(Glyph.cross, size: 13, color: tones.onInk),
            ),
          ),
        ),
    ];
    return MouseRegion(
      // It stays longer while the pointer moves on it, but not for ever: a pointer can be left there.
      // Not `onEnter`, which also comes if the message appears under a pointer that lies still.
      onHover: (_) => _goAfter(_underPointer),
      onExit: (_) => _goAfter(_usual),
      child: DecoratedBox(
        decoration: BoxDecoration(color: tones.ink, borderRadius: BorderRadius.circular(9)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: onPhone ? 2 : 9),
          child: onPhone
              // What can be done goes below a text that leaves too little room for it.
              ? Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  children: [
                    Padding(padding: const EdgeInsets.only(top: 10, bottom: 8), child: text),
                    ...buttons,
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    Flexible(child: text),
                    ...buttons,
                  ],
                ),
        ),
      ),
    );
  }
}
