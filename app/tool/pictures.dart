import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../test/support.dart';
import 'scenes/accounts.dart';
import 'scenes/agents.dart';
import 'scenes/entry.dart';
import 'scenes/files.dart';
import 'scenes/investments.dart';
import 'scenes/overview.dart';
import 'scenes/prices.dart';
import 'scenes/reports.dart';
import 'scenes/review.dart';
import 'scenes/scene.dart';
import 'scenes/shell.dart';
import 'scenes/transactions.dart';

/// Makes a picture of each scene, in light and dark, without a window. See the README.
///
///     flutter test tool/pictures.dart --dart-define=to=/a/folder --dart-define=only=review
void main() {
  const to = String.fromEnvironment('to'), only = String.fromEnvironment('only');
  const system = String.fromEnvironment('system') == 'linux' ? testLinux : testMac;
  const size = Size(
    1.0 * int.fromEnvironment('width', defaultValue: 1336),
    1.0 * int.fromEnvironment('height', defaultValue: 846),
  );
  final scenes = [
    ...shell,
    ...overview,
    ...accounts,
    ...reports,
    ...review,
    ...entry,
    ...transactions,
    ...files,
    ...prices,
    ...investments,
    ...agents,
  ];

  late Ledger demo;
  setUpAll(() {
    if (to.isEmpty) throw ArgumentError('Give a folder with --dart-define=to=/a/folder.');
    Directory(to).createSync(recursive: true);
    demo = demoLedger();
  });
  tearDownAll(() => demo.close());

  for (final scene in scenes.where((scene) => scene.name.startsWith(only))) {
    for (final brightness in Brightness.values) {
      system('${scene.name} ${brightness.name}', (tester) async {
        debugDisableShadows = false;
        // A scene can add something to it.
        final empty = Ledger.inMemory();
        addTearDown(empty.close);
        // Where a scene can keep a format.
        final beside = Directory.systemTemp.createTempSync('pursefolk-pictures');
        addTearDown(() => beside.deleteSync(recursive: true));
        final ledger = switch (scene) {
          Scene(ledger: 'empty') => empty,
          // It changes what is in it.
          AgentScene() => demoLedger(),
          _ => demo,
        };
        if (scene is AgentScene) addTearDown(ledger.close);
        final host = PretendedAgents()..isTaken = scene is AgentScene && scene.isTaken;
        try {
          final app = await pumpApp(
            tester,
            ledger,
            link: LedgerDesk(ledger, folder: FormatsFolder('${beside.path}/formats')),
            place: scene.place,
            sharing: scene.sharing,
            agents: host,
            safety: Safety.passing()..hidesAmounts = const bool.fromEnvironment('hidden'),
            size: size,
            brightness: brightness,
          );
          await _readImages(tester);
          if (scene is AgentScene) await scene.asks?.call(tester, app, ledger, host);
          await scene.act?.call(tester, app);
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final picture = await _picture(tester);
            File('$to/${scene.name}-${brightness.name}.png').writeAsBytesSync(picture);
          });
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  }
}

/// A test doesn't wait for them, so they would be missing.
Future<void> _readImages(WidgetTester tester) => tester.runAsync(() async {
  for (final element in find.byType(Image).evaluate()) {
    await precacheImage((element.widget as Image).image, element);
  }
});

Future<Uint8List> _picture(WidgetTester tester) async {
  final view = tester.binding.renderViews.single;
  final image = await (view.debugLayer! as OffsetLayer).toImage(view.paintBounds);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
