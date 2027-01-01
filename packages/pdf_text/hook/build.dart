import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:download/download.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The newest PDFium for iOS that runs on every iPhone the app supports.
///
/// Those of after August 2025, such as the one that pdfium_dart uses elsewhere, are compiled for
/// iOS 26. They have instructions that the processors before the A12 don't know, so an iPhone 7, 8 or X
/// would stop the app. This one says iOS 26 too, but has none of those and asks the system for nothing
/// new, so it only has to say so, see [_from]. The test checks the instructions: look at what else it
/// asks for as well, with `llvm-nm -u`, before raising it.
const _release =
    'https://github.com/bblanchon/pdfium-binaries/releases/download/chromium%2F7390/pdfium-ios-';
const _builds = {
  (IOSSdk.iPhoneOS, Architecture.arm64): (
    'device-arm64',
    '7aca2b556cd8406a6d61d5f6a7aaae132936012061226c81ee2e6236d89aebfd',
  ),
  (IOSSdk.iPhoneSimulator, Architecture.arm64): (
    'simulator-arm64',
    'f788219f7699c1a60fc9db99a01820bc1a3020b1acde07ecd3d99c493434c026',
  ),
  (IOSSdk.iPhoneSimulator, Architecture.x64): (
    'simulator-x64',
    '8e67ed43364b6afb5afb047c1ffa634daecf7603037aa6dc0208a9d49157d872',
  ),
};

/// The oldest iOS that the app supports, as in its Xcode project.
const _oldest = 15;

void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  // The lock of `lib/src/turn.dart`.
  await CBuilder.library(
    name: 'pdf_text_turn',
    assetName: 'src/turn.dart',
    sources: ['src/turn.c'],
    flags: [
      // Flutter gives the library a longer name there, which needs room.
      if (input.config.code.targetOS case OS.iOS || OS.macOS) '-headerpad_max_install_names',
    ],
  ).run(input: input, output: output);
  await bringPdfium(input, output);
});

/// Brings PDFium to the iPhone. pdfium_dart brings it everywhere else, and leaves iOS to a plugin
/// that would change where the Mac’s comes from too.
Future<void> bringPdfium(BuildInput input, BuildOutputBuilder output) async {
  final code = input.config.code;
  if (code.targetOS != OS.iOS) return;

  final (name, hash) =
      _builds[(code.iOS.targetSdk, code.targetArchitecture)] ??
      (throw UnsupportedError('PDFium for iOS on ${code.targetArchitecture}'));
  final library = File.fromUri(
    input.outputDirectoryShared.resolve('${hash.substring(0, 12)}/libpdfium.dylib'),
  );
  if (!library.existsSync()) {
    final url = '$_release$name.tgz';
    final files = TarDecoder().decodeBytes(
      const GZipDecoder().decodeBytes(await download(url, hash: hash)),
    );
    final found =
        files.findFile('lib/libpdfium.dylib') ?? (throw StateError('There is no library in $url.'));
    library.parent.createSync(recursive: true);
    // Renamed once it is whole, so that a build that was stopped leaves no half of it.
    final part = File('${library.path}.$pid')..writeAsBytesSync(_from(_oldest, found.readBytes()!));
    part.renameSync(library.path);
  }
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'libpdfium',
      linkMode: DynamicLoadingBundled(),
      file: library.uri,
    ),
  );
}

/// [library], saying that it runs from this [version] of iOS. Flutter signs it after this.
Uint8List _from(int version, Uint8List library) {
  final data = ByteData.sublistView(library);
  int word(int at) => data.getUint32(at, Endian.little);
  for (var i = 0, at = 32; i < word(16); i++, at += word(at + 4)) {
    // LC_BUILD_VERSION
    if (word(at) != 0x32) continue;
    data.setUint32(at + 12, version << 16, Endian.little);
    return library;
  }
  throw StateError('PDFium for iOS doesn’t say what it was built for.');
}
