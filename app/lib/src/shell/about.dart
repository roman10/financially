import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../parts/sheet.dart';
import '../pursefolk.dart';

/// What the Mac shows by itself from the app's `Info.plist`: the name, the version and the copyright.
Future<void> showAbout(NavigatorState navigator) async {
  final version = await _version();
  if (!navigator.mounted) return;
  await showSheet<void>(
    navigator,
    (_) => Sheet(
      title: appName,
      text: '${version == null ? '' : 'Version $version\n'}Copyright © 2026 Pursefolk',
      actions: const [CancelButton(label: 'Close', autofocus: true)],
      width: 360,
    ),
  );
}

/// Flutter puts it beside the app's assets when it builds for Linux. Null if it isn't there.
Future<String?> _version() async {
  try {
    final about = jsonDecode(await rootBundle.loadString('version.json', cache: false));
    return about is Map ? about['version'] as String? : null;
  } on Object {
    return null;
  }
}
