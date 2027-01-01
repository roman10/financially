import 'dart:io';

import 'package:path/path.dart' as p;

import 'built_in.g.dart';
import 'format.dart';

final _builtIn = List<Format>.unmodifiable([
  for (final MapEntry(:key, :value) in builtInSources.entries) Format.parse(value, source: key),
]);

/// The formats that come with the app.
List<Format> builtInFormats() => _builtIn;

/// A person's own formats: every `.toml` file in [folder]. None if there is no such folder.
///
/// Throws a [FormatException] with one plain sentence if a file has a mistake in it. With
/// [onTrouble], that sentence goes there instead and the file is left out, so that one file nobody
/// can read doesn't take the others with it.
List<Format> formatsIn(String folder, {void Function(String trouble)? onTrouble}) {
  final directory = Directory(folder);
  if (!directory.existsSync()) return const [];
  final files = [
    for (final file in directory.listSync().whereType<File>())
      if (p.extension(file.path).toLowerCase() == '.toml') file.path,
  ]..sort();
  final sources = <String, String>{}, formats = <Format>[];
  for (final path in files) {
    final name = p.basename(path);
    try {
      final String text;
      try {
        text = File(path).readAsStringSync();
      } on FileSystemException {
        throw FormatException('$name: this file can’t be read as text.');
      }
      final format = Format.parse(text, source: name);
      if (sources[format.id] case final other?) {
        throw FormatException('$name: “id” is ${format.id}, which $other already has.');
      }
      sources[format.id] = name;
      formats.add(format);
    } on FormatException catch (e) {
      if (onTrouble == null) rethrow;
      onTrouble(e.message);
    }
  }
  return formats;
}

/// All of both, where one of [own] replaces the one with the same id in [builtIn].
List<Format> mergeFormats(List<Format> builtIn, List<Format> own) {
  final replaced = {for (final f in own) f.id};
  return [...builtIn.where((f) => !replaced.contains(f.id)), ...own];
}
