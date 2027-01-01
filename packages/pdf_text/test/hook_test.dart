import 'dart:io';
import 'dart:typed_data';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:test/test.dart';

import '../hook/build.dart' as hook;

/// What a library is for: its processor, its system, and the oldest version of it.
(int, int, int) _builtFor(Uint8List library) {
  final data = ByteData.sublistView(library);
  int word(int at) => data.getUint32(at, Endian.little);
  expect(word(0), 0xfeedfacf, reason: 'one processor’s library, not several in one file');
  for (var i = 0, at = 32; i < word(16); i++, at += word(at + 4)) {
    // LC_BUILD_VERSION
    if (word(at) == 0x32) return (word(4), word(at + 8), word(at + 12) >> 16);
  }
  fail('It doesn’t say what it was built for.');
}

/// Whether it has instructions that only an iPhone XS or newer knows, which every build for a newer iOS is
/// full of: `ldapr`, in any size.
bool _isForNewerPhones(Uint8List library) {
  final data = ByteData.sublistView(library);
  for (var at = 0; at + 4 <= library.length; at += 4) {
    if (data.getUint32(at, Endian.little) & 0x3ffffc00 == 0x38bfc000) return true;
  }
  return false;
}

/// Without the lock, because only a Mac can build that for an iPhone.
void _bringPdfium(List<String> args) => build(args, hook.bringPdfium);

void main() {
  const arm64 = 0x0100000c, x64 = 0x01000007, device = 2, simulator = 7;
  for (final (name, sdk, architecture, processor, system) in [
    ('an iPhone', IOSSdk.iPhoneOS, Architecture.arm64, arm64, device),
    ('the simulator', IOSSdk.iPhoneSimulator, Architecture.arm64, arm64, simulator),
    ('the simulator on an Intel Mac', IOSSdk.iPhoneSimulator, Architecture.x64, x64, simulator),
  ]) {
    test('$name gets a PDFium that runs there, from the oldest iOS the app supports', () async {
      await testCodeBuildHook(
        mainMethod: _bringPdfium,
        targetOS: OS.iOS,
        targetArchitecture: architecture,
        targetIOSSdk: sdk,
        check: (input, output) {
          final asset = output.assets.code.single;
          // The name that lib/src/library.dart asks for.
          expect(asset.id, 'package:pdf_text/libpdfium');
          final library = File.fromUri(asset.file!).readAsBytesSync();
          expect(_builtFor(library), (processor, system, 15));
          if (system == device) expect(_isForNewerPhones(library), isFalse);
        },
      );
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('elsewhere pdfium_dart brings it, and this adds nothing', () async {
    for (final system in [OS.macOS, OS.android, OS.linux]) {
      await testCodeBuildHook(
        mainMethod: _bringPdfium,
        targetOS: system,
        targetArchitecture: Architecture.arm64,
        check: (input, output) => expect(output.assets.code, isEmpty),
      );
    }
  });
}
