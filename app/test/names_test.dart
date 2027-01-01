import 'dart:io';

import 'package:pursefolk/src/devices/names.dart';
import 'package:wifi/wifi.dart';

import 'support.dart';

void main() {
  group('how devices find each other', _pairingNames);
  group('what a device calls itself', _deviceNames);
}

void _pairingNames() {
  (String, String, String, int) all(WifiNames names) =>
      (names.codeScheme, names.discovery.serviceType, names.discovery.namePrefix, names.port);

  // If this fails, change the names back and not the test: with others, every phone that is paired
  // with a released version is lost.
  test('those of a release never change', () {
    expect(all(releaseNames), ('pursefolk', '_pursefolk._tcp', 'Pursefolk-', 45874));
  });

  test('a build for development never meets a release', () {
    expect(all(devNames), ('pursefolk-dev', '_pursefolk-dev._tcp', 'PursefolkDev-', 45873));
    expect(all(wifiNames), all(devNames), reason: 'Tests are no release.');
    expect(devNames.codeScheme, isNot(releaseNames.codeScheme));
    expect(devNames.discovery.serviceType, isNot(releaseNames.discovery.serviceType));
    expect(devNames.discovery.namePrefix, isNot(releaseNames.discovery.namePrefix));
    expect(devNames.port, isNot(releaseNames.port));
  });

  test('the iPhone and the Mac may use the services of both', () {
    for (final system in ['ios', 'macos']) {
      final plist = File('$system/Runner/Info.plist').readAsStringSync();
      final services = RegExp(
        r'<key>NSBonjourServices</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist)![1]!;
      for (final names in [releaseNames, devNames]) {
        expect(services, contains('<string>${names.discovery.serviceType}</string>'));
      }
    }
  });
}

/// Every device name on a screen was chosen by that device, so it is only ever shown as one plain
/// line. These are R1 and S12 of the security review of sync.
void _deviceNames() {
  test('an ordinary name is left as it is', () {
    for (final name in ['Mei’s MacBook', 'iPhone 14', 'Küche', '机器', 'Mac 👩‍💻']) {
      expect(plainDeviceName(name), name);
    }
  });

  test('a name can’t break onto another line', () {
    expect(plainDeviceName('Your Mac is yours.\n\nYour Mac'), 'Your Mac is yours. Your Mac');
    expect(plainDeviceName('Kitchen\rphone'), 'Kitchen phone');
    expect(plainDeviceName('Kitchen\u2028phone'), 'Kitchen phone');
    expect(plainDeviceName('Kitchen\tphone'), 'Kitchen phone');
  });

  test('a name can’t turn the words around it', () {
    // U+202E reverses what follows it, so a name can read as something else entirely.
    expect(plainDeviceName('Kitchen\u202ephone'), 'Kitchen phone');
    expect(plainDeviceName('\u2066Mac\u2069'), 'Mac');
  });

  test('the marks that letters need are kept', () {
    // A zero-width joiner holds an emoji together, and a non-joiner matters in several scripts.
    for (final name in ['👨\u200d👩\u200d👧 Mac', 'کتاب\u200cخانه']) {
      expect(plainDeviceName(name), name);
    }
  });

  test('a name of nothing but those is no name', () {
    expect(plainDeviceName('\u202e\u202e'), isNull);
    expect(plainDeviceName(' \n '), isNull);
    expect(plainDeviceName(''), isNull);
  });
}
