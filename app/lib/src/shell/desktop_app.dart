import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:prices/sources.dart' show Web;

import '../devices/desktop_host.dart';
import '../devices/names.dart';
import '../ledger/ledgers.dart';
import '../safety/device_check.dart';
import '../safety/safety.dart';
import 'start.dart';
import 'window.dart';
import 'window_layout.dart';

/// The app in a window, put together with what the system gives it.
Future<(Widget, Safety)> desktopApp(Web web) async {
  // Before the first frame, so that nothing jumps.
  final layout = await WindowLayout.load(DesktopWindow.layout, keep: DesktopWindow.keepLayout);
  final safety = _safety();
  DesktopWindow.onScreenLocked(safety.lock);
  return (Start.several(_ledgers, host: _host, web: web, layout: layout), safety);
}

/// The ledger in `PURSEFOLK_LEDGER`, so that trying something out never touches the person's own ledger, or
/// the Keychain. Null without one.
String? get _trial {
  if (!kDebugMode) return null;
  final path = Platform.environment['PURSEFOLK_LEDGER'] ?? '';
  return path.isEmpty ? null : path;
}

Safety _safety() => Safety(
  check: SystemCheck(),
  store: _trial != null
      ? null
      : KeychainSafetyStore(() async => p.basename(await DesktopWindow.supportFolder())),
);

Future<Ledgers> _ledgers() async {
  if (_trial case final path?) return Ledgers.trial(path);
  final folder = await DesktopWindow.supportFolder();
  return Ledgers.inKeychain(folder, p.basename(folder));
}

DesktopHost _host(Ledgers ledgers) => DesktopHost(
  names: wifiNames,
  secrets: ledgers.hostSecrets!,
  help: const DesktopHelp(
    leaveOutOfBackups: DesktopWindow.leaveOutOfBackups,
    stayResponsive: DesktopWindow.stayResponsive,
    computerName: DesktopWindow.computerName,
  ),
);
