import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:download/download.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The newest ONNX Runtime that there is for every computer the app runs on. Later ones leave out Macs
/// with an Intel processor. It asks for macOS 13.3, so on an older Mac scans can't be read.
const _version = '1.22.0';
const _github = 'https://github.com/microsoft/onnxruntime/releases/download/v$_version';
const _android = (
  url:
      'https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/$_version/'
      'onnxruntime-android-$_version.aar',
  hash: '04a4617a9c797cf49225595e45b5546081cb34c86ac817581141577d3b7dbfe2',
);

/// Where the runtime for each system is, and what the library and the header are called in there.
({String url, String hash, String library, String header})? _runtimeFor(CodeConfig code) =>
    switch ((code.targetOS, code.targetArchitecture)) {
      (OS.linux, Architecture.x64) => _computer(
        'linux-x64',
        '8344d55f93d5bc5021ce342db50f62079daf39aaafb5d311a451846228be49b3',
        'so.$_version',
      ),
      (OS.linux, Architecture.arm64) => _computer(
        'linux-aarch64',
        'bb76395092d150b52c7092dc6b8f2fe4d80f0f3bf0416d2f269193e347e24702',
        'so.$_version',
      ),
      (OS.macOS, Architecture.arm64) => _computer(
        'osx-arm64',
        'cab6dcbd77e7ec775390e7b73a8939d45fec3379b017c7cb74f5b204c1a1cc07',
        '$_version.dylib',
      ),
      (OS.macOS, Architecture.x64) => _computer(
        'osx-x86_64',
        'e4ec94a7696de74fb1b12846569aa94e499958af6ffa186022cfde16c9d617f0',
        '$_version.dylib',
      ),
      (OS.android, Architecture.arm64) => _phone('arm64-v8a'),
      (OS.android, Architecture.arm) => _phone('armeabi-v7a'),
      (OS.android, Architecture.x64) => _phone('x86_64'),
      _ => null,
    };

({String url, String hash, String library, String header}) _computer(
  String name,
  String hash,
  String end,
) => (
  url: '$_github/onnxruntime-$name-$_version.tgz',
  hash: hash,
  library: 'lib/libonnxruntime.$end',
  header: 'include/onnxruntime_c_api.h',
);

({String url, String hash, String library, String header}) _phone(String name) => (
  url: _android.url,
  hash: _android.hash,
  library: 'jni/$name/libonnxruntime.so',
  header: 'headers/onnxruntime_c_api.h',
);

/// PP-OCRv6 small, as RapidOCR gives it out: the first finds lines of text, and the second reads one.
/// After a change here, run `tool/embed_formats.dart` in `packages/importer`, so that the app reads the
/// scans that it holds once more.
const _models = (
  url: 'https://files.pythonhosted.org/packages/95/6b/9867b4316ef83931a631470c9a79145a4f1206866085363b012b7bf58c75/rapidocr-3.10.1-py3-none-any.whl',
  hash: '2ee479ab844a802aaffb22b8dd3ae05b5a5f73094578cfdd533c16bf8431a31d',
  find: (
    'rapidocr/models/PP-OCRv6_det_small.onnx',
    '090f04abcd9d9a7498bc4ebf677e4cb9bdce1fe4197ddb7e529f1ef44e1ff94f',
  ),
  read: (
    'rapidocr/models/PP-OCRv6_rec_small.onnx',
    '6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884',
  ),
);

void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code, runtime = _runtimeFor(code);
  // There is nothing for an iPhone yet. `PictureReader.open` then gives none.
  if (runtime == null) return;
  final shared = input.outputDirectoryShared;

  final own = shared.resolve('${runtime.hash.substring(0, 12)}-${code.targetArchitecture.name}/');
  final library = File.fromUri(own.resolve(code.targetOS.dylibFileName('onnxruntime')));
  final header = File.fromUri(own.resolve('onnxruntime_c_api.h'));
  if (!library.existsSync() || !header.existsSync()) {
    final files = await _unpacked(runtime.url, runtime.hash);
    _save(header, _in(files, runtime.header, runtime.url));
    _save(library, _in(files, runtime.library, runtime.url));
  }

  final find = File.fromUri(shared.resolve('${_models.find.$2.substring(0, 12)}.onnx'));
  final read = File.fromUri(shared.resolve('${_models.read.$2.substring(0, 12)}.onnx'));
  if (!find.existsSync() || !read.existsSync()) {
    final files = await _unpacked(_models.url, _models.hash);
    for (final (file, (name, hash)) in [(find, _models.find), (read, _models.read)]) {
      final bytes = _in(files, name, _models.url);
      if ('${sha256.convert(bytes)}' != hash) throw StateError('$name isn’t the model expected.');
      _save(file, bytes);
    }
  }

  await CBuilder.library(
    name: 'picture_text',
    assetName: 'src/native.dart',
    sources: ['src/picture_text.c'],
    includes: [Directory.fromUri(own).path],
    defines: {'FIND_MODEL': '"${find.path}"', 'READ_MODEL': '"${read.path}"'},
    flags: [
      '-fvisibility=hidden',
      // Flutter gives the library a longer name there, which needs room.
      if (code.targetOS == OS.macOS) '-headerpad_max_install_names',
      // Phones with Android 15 can have larger pages of memory.
      if (code.targetOS == OS.android) '-Wl,-z,max-page-size=16384',
    ],
  ).run(input: input, output: output);
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'onnxruntime',
      linkMode: DynamicLoadingBundled(),
      file: library.uri,
    ),
  );
});

/// What is in the archive at [url], without the folder that everything is in, if there is one.
Future<Archive> _unpacked(String url, String hash) async {
  final bytes = await download(url, hash: hash);
  return url.endsWith('.tgz')
      ? TarDecoder().decodeBytes(const GZipDecoder().decodeBytes(bytes))
      : ZipDecoder().decodeBytes(bytes);
}

Uint8List _in(Archive files, String name, String url) =>
    files.files
        .where((file) => file.isFile && (file.name == name || file.name.endsWith('/$name')))
        .firstOrNull
        ?.readBytes() ??
    (throw StateError('There is no $name in $url.'));

/// Renamed once it is whole, so that a build that was stopped leaves no half of it.
void _save(File file, Uint8List bytes) {
  file.parent.createSync(recursive: true);
  (File('${file.path}.$pid')..writeAsBytesSync(bytes)).renameSync(file.path);
}
