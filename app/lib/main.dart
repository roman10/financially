import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:prices/sources.dart' show Web;

import 'src/about/licences.dart';
import 'src/phone/phone_app.dart';
import 'src/pursefolk.dart';
import 'src/shell/desktop_app.dart';

Future<void> main() async {
  addLicences();
  WidgetsFlutterBinding.ensureInitialized();
  final web = Web(http.Client());
  final (home, safety) = switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.linux => await desktopApp(web),
    TargetPlatform.iOS || TargetPlatform.android => phoneApp(web),
    // Not a guess: a phone's app on a computer would look for a camera and a Mac.
    final other => throw UnsupportedError('Pursefolk doesn’t run on ${other.name} yet.'),
  };
  // Until it has read what the person chose, nothing can be seen.
  unawaited(safety.load());
  runApp(Pursefolk(home: home, safety: safety));
}
