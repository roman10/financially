import 'dart:io';

import 'package:importer/src/fingerprint.dart';
import 'package:path/path.dart' as p;

/// Puts the format files into Dart source, so the app has them without reading any files.
///
/// Run it after changing a format, or anything in `lib` here or in `packages/pdf_text`, or in
/// `packages/picture_text`:
/// `dart run tool/embed_formats.dart` in `packages/importer`.
void main() {
  final package = p.dirname(p.dirname(p.fromUri(Platform.script)));
  File(p.join(package, builtInFile)).writeAsStringSync(embed(package));
}

const builtInFile = 'lib/src/built_in.g.dart';

/// The Dart source for the format files in [package], and what tells that files are read as before.
String embed(String package) {
  final folder = p.join(package, 'formats');
  final files = [
    for (final file in Directory(folder).listSync().whereType<File>())
      if (p.extension(file.path) == '.toml') file,
  ]..sort((a, b) => a.path.compareTo(b.path));
  final source = StringBuffer('''
// Made from the files in formats/ by tool/embed_formats.dart. Change those, not this.

/// Another one whenever the formats or the code that reads files changed. The app then reads the files
/// that it holds once more.
const builtInReading = '${_reading(package)}';

const builtInSources = {
''');
  for (final file in files) {
    final text = file.readAsStringSync();
    if (text.contains('"""')) throw FormatException('${file.path} can’t have """ in it.');
    source.write('  \'${p.basename(file.path)}\': r"""\n$text""",\n');
  }
  source.write('};\n');
  return '$source';
}

String _reading(String package) {
  final files = [
    for (final folder in [
      'formats',
      'lib',
      '../pdf_text/lib',
      '../picture_text/hook',
      '../picture_text/lib',
    ])
      for (final file in Directory(p.join(package, folder)).listSync(recursive: true))
        if (file is File &&
            const {'.dart', '.toml'}.contains(p.extension(file.path)) &&
            p.basename(file.path) != p.basename(builtInFile))
          (p.relative(file.path, from: package), file),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return fingerprint([
    for (final (name, file) in files) ...[name, file.readAsStringSync()],
  ]);
}
