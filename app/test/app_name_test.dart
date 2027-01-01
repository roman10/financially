import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pursefolk/src/pursefolk.dart';

/// The names are in the project of each system, so nothing but this keeps them the same.
void main() {
  const names = {'Debug': 'Debug Pursefolk', 'Profile': 'QA Pursefolk', 'Release': 'Pursefolk'};

  test('the app knows its name', () {
    expect(appName, names['Debug'], reason: 'Tests are a debug build.');
  });

  test('on the Mac each build has its name', () {
    final config = File('macos/Runner/Configs/AppInfo.xcconfig').readAsStringSync();
    expect(config, contains('\nPRODUCT_NAME = ${names['Release']}\n'));
    for (final build in ['Debug', 'Profile']) {
      expect(config, contains('\nPRODUCT_NAME[config=$build] = ${names[build]}\n'));
    }
  });

  test('on the iPhone each build has its name', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final found = {
      for (final build in RegExp(
        r'APP_DISPLAY_NAME = "?([^";]+)"?;(?:(?!\n\t\t\};).)*?\n\t\t\tname = (\w+);',
        dotAll: true,
      ).allMatches(project))
        build[2]: build[1],
    };
    expect(found, names);
  });

  test('on Android each build has its name', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final found = RegExp(r'manifestPlaceholders\["appName"\] = "(.+)"').allMatches(gradle);
    // As they are in the file: the default, which a release keeps, then debug and profile.
    expect(
      [for (final name in found) name[1]],
      [names['Release'], names['Debug'], names['Profile']],
    );
  });

  test('on Linux each build has its name, its icon and the right app ID', () {
    final project = File('linux/CMakeLists.txt').readAsStringSync();
    final found = [
      for (final build in RegExp(
        r'set\(APPLICATION_ID "(.+)"\)\s+set\(APP_NAME "(.+)"\)\s+set\(APP_ICONS "(.+)"\)',
      ).allMatches(project))
        (build[1], build[2], build[3]),
    ];
    // As they are in the file: release, profile, and then all others.
    expect(found, [
      ('com.roman10.pursefolk', names['Release'], 'release'),
      ('com.roman10.pursefolk.dev', names['Profile'], 'profile'),
      ('com.roman10.pursefolk.dev', names['Debug'], 'debug'),
    ]);
    Set<String> icons(String build) => {
      for (final file in Directory('linux/icons/$build').listSync()) file.uri.pathSegments.last,
    };
    expect(icons('release'), contains('256.png'));
    expect(icons('debug'), icons('release'));
    expect(icons('profile'), icons('release'));
  });

  test('on Linux the entry in the menu belongs to the release', () {
    // The system finds the window's entry by the app ID.
    const id = 'com.roman10.pursefolk';
    final entry = File('linux/package/$id.desktop').readAsLinesSync();
    expect(entry, containsAll(['Name=${names['Release']}', 'Icon=$id', 'StartupWMClass=$id']));
  });

  test('for Apple each build has its icon', () {
    for (final system in ['ios', 'macos']) {
      final project = File('$system/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      final found = {
        for (final build in RegExp(
          r'ASSETCATALOG_COMPILER_APPICON_NAME = "?([^";]+)"?;(?:(?!\n\t\t\};).)*?\n\t\t\tname = (\w+);',
          dotAll: true,
        ).allMatches(project))
          build[2]: build[1],
      };
      expect(found, {'Debug': 'AppIcon-Debug', 'Profile': 'AppIcon-QA', 'Release': 'AppIcon'});
      for (final icon in found.values) {
        final set = '$system/Runner/Assets.xcassets/$icon.appiconset';
        expect(File('$set/Contents.json').existsSync(), isTrue, reason: set);
      }
    }
  });

  test('on Android a debug and a QA build replace every icon of the release', () {
    Set<String> icons(String build) {
      final res = Directory('android/app/src/$build/res');
      return {
        for (final file in res.listSync(recursive: true).whereType<File>())
          if (file.path.endsWith('.png') || file.path.endsWith('ic_launcher_background.xml'))
            file.path.substring(res.path.length),
      };
    }

    expect(icons('debug'), icons('main'));
    expect(icons('profile'), icons('main'));
  });
}
