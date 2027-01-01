import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/widgets.dart';

/// Keeps the second tap of two from answering what comes after the first. The next question is there by
/// then, and what is under the finger isn't what the person means.
class DoubleTap {
  Timer? _waiting;

  /// Whether a tap can still be the second of two.
  bool get isWaiting => _waiting != null;

  /// Does [act], unless this can still be a second tap. Then it takes no other for a moment.
  void once(VoidCallback act) {
    if (isWaiting) return;
    wait();
    act();
  }

  /// Also for a tap that was meant for something that went away by itself.
  void wait() {
    _waiting?.cancel();
    _waiting = Timer(kDoubleTapTimeout, () => _waiting = null);
  }

  void dispose() => _waiting?.cancel();
}
