import 'package:flutter/foundation.dart';
import 'package:paired_store/paired_store.dart';
import 'package:wifi/wifi.dart';

/// How the Mac and its phones find each other. `Info.plist` of the Mac and of the iPhone name the
/// services of both too.
const wifiNames = kReleaseMode ? releaseNames : devNames;

/// Never change these: phones that are paired with a released version would be lost.
const releaseNames = WifiNames(
  codeScheme: 'pursefolk',
  discovery: LanDiscovery(serviceType: '_pursefolk._tcp', namePrefix: 'Pursefolk-'),
  port: 45874,
);

/// Other than a release has, so that the two never meet.
const devNames = WifiNames(
  codeScheme: 'pursefolk-dev',
  discovery: LanDiscovery(serviceType: '_pursefolk-dev._tcp', namePrefix: 'PursefolkDev-'),
  port: 45873,
);

/// [name] as one line that a device can't write words of its own into. Null when nothing is left,
/// like [cleanDeviceName], so the caller puts something of its own there.
///
/// Every device name on a screen came from that device. `cleanDeviceName` trims one and cuts it to
/// 40 runes, and takes nothing else out, so a device can put line breaks and marks that turn text
/// around into what it calls itself. Shown as it came, that lets a device write a line into a
/// sentence about it — above all the question whether this phone's ledger may go to a Mac, where a
/// line of the device's own reads as the app's.
///
/// Emoji and the marks that scripts need to join letters are left alone: only what breaks a line,
/// what can't be seen, and what changes the direction of reading is taken out.
String? plainDeviceName(String name) {
  final plain = name.replaceAll(_breaksALine, ' ').replaceAll(_severalSpaces, ' ').trim();
  return plain.isEmpty ? null : plain;
}

final _breaksALine = RegExp(
  r'[\p{Cc}\p{Zl}\p{Zp}\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  unicode: true,
);
final _severalSpaces = RegExp(r'\s{2,}');
