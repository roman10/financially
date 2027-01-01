import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'parts/key_sight.dart';
import 'safety/hidden_amounts.dart';
import 'safety/lock_gate.dart';
import 'safety/safety.dart';
import 'theme/scrolling.dart';
import 'theme/theme.dart';
import 'theme/tones.dart';
import 'theme/type.dart';

/// What the system calls this build. A debug and a QA (profile) build say what they are, so that nobody
/// takes one for the release with their own ledger. Each system's project has these names too.
const appName = kReleaseMode
    ? 'Pursefolk'
    : kProfileMode
    ? 'QA Pursefolk'
    : 'Debug Pursefolk';

/// The theme and the text style around [home], which is the whole app or, in a test, a part of it.
class Pursefolk extends StatelessWidget {
  const Pursefolk({required this.home, this.safety, super.key});
  final Widget home;

  /// Null in most tests, where nothing is hidden and every question has a yes.
  final Safety? safety;

  @override
  Widget build(BuildContext context) => switch (safety) {
    null => _app(),
    // Over everything, also what opens above the window.
    final safety => SafetyScope(safety, child: HidesAmounts(safety, child: _app())),
  };

  Widget _app() => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: themeOf(Tones.light, Brightness.light),
    darkTheme: themeOf(Tones.dark, Brightness.dark),
    themeAnimationDuration: Duration.zero,
    scrollBehavior: const Scrolling(),
    builder: (context, child) => Material(
      color: context.tones.paper,
      child: DefaultTextStyle(
        style: Type.base.copyWith(color: context.tones.ink),
        child: KeySight(child: LockGate(child: child!)),
      ),
    ),
    home: home,
  );
}
