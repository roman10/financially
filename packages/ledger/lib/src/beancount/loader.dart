import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../model.dart';
import 'parser.dart';

/// Reads a Beancount file and everything it includes, directly or not.
///
/// Settings come from the top file only, as in Beancount; settings found in included files are
/// reported. The one exception, also as in Beancount, is that `operating_currency` is collected
/// from every file. Entries are returned in the order Beancount applies them.
ParsedFile loadBeancount(String path) {
  final top = p.normalize(p.absolute(path));
  final paths = [top], problems = <Problem>[], files = <ParsedFile>[];
  if (!FileSystemEntity.isFileSync(top)) {
    paths.clear();
    problems.add(Problem('missing-file', 'There is no file at “$path”.', source: top));
  }

  // Files are visited level by level, because that decides how entries on one day are ordered.
  for (var i = 0; i < paths.length; i++) {
    final file = _read(paths[i], problems);
    files.add(file);
    for (final include in file.includes) {
      void report(String code, String message) =>
          problems.add(Problem(code, message, source: include.source, line: include.line));
      final found = _find(p.normalize(p.join(p.dirname(paths[i]), include.value)));
      if (found.isEmpty) report('missing-file', 'No file matches “${include.value}”.');
      for (final path in found) {
        if (paths.contains(path)) {
          report('repeated-include', '“${p.basename(path)}” was already read, so it is skipped.');
        } else {
          paths.add(path);
        }
      }
    }
  }

  final settings = <Located<Setting>>[], trailing = <String>[];
  for (final (i, file) in files.indexed) {
    for (final setting in file.settings) {
      final value = setting.value;
      final isKnown = settings.any((other) => _same(other.value, value));
      final isShared = value is Option && value.name == 'operating_currency' && !isKnown;
      if (i == 0 || isShared || value is RawSetting) {
        settings.add(setting);
        continue;
      }
      trailing.addAll([...value.before, ?value.comment]);
      if (!isKnown) problems.add(_ignored(setting));
    }
    trailing.addAll(file.trailing);
  }

  final entries = [
    for (final (i, file) in files.indexed)
      for (final entry in file.entries) (i, _moved(entry, from: paths[i], to: top)),
  ];
  entries.sort((x, y) {
    final (a, b) = (x.$2, y.$2);
    var order = a.value.day.compareTo(b.value.day);
    if (order == 0) order = a.value.rank.compareTo(b.value.rank);
    if (order == 0) order = a.line.compareTo(b.line);
    return order != 0 ? order : x.$1.compareTo(y.$1);
  });

  return ParsedFile(
    settings: settings,
    includes: [for (final file in files) ...file.includes],
    entries: [for (final (_, entry) in entries) entry],
    trailing: trailing,
    problems: [for (final file in files) ...file.problems, ...problems],
  );
}

ParsedFile _read(String path, List<Problem> problems) {
  const nothing = ParsedFile(settings: [], includes: [], entries: [], trailing: [], problems: []);
  final List<int> bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } on FileSystemException {
    problems.add(Problem('missing-file', 'This file could not be opened.', source: path));
    return nothing;
  }
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    // Older Windows programs write Latin-1. Every byte is valid in it, so nothing is lost.
    text = latin1.decode(bytes);
    problems.add(
      Problem(
        'not-utf8',
        'This file is not saved as UTF-8, so check that accented letters look right.',
        source: path,
      ),
    );
  }
  return parseBeancount(text, source: path);
}

bool _same(Setting x, Setting y) => switch ((x, y)) {
  (Option x, Option y) => x.name == y.name && x.value == y.value,
  (Plugin x, Plugin y) => x.module == y.module && x.config == y.config,
  _ => false,
};

Problem _ignored(Located<Setting> setting) {
  final name = switch (setting.value) {
    Option(:final name) => name,
    Plugin(:final module) => module,
    RawSetting(:final text) => text,
  };
  return Problem(
    'ignored-setting',
    '“$name” has no effect in an included file; move it to the main file.',
    source: setting.source,
    line: setting.line,
  );
}

/// Documents are found relative to the file that mentions them, so a path has to change when its
/// entry moves to the top file.
Located<Entry> _moved(Located<Entry> entry, {required String from, required String to}) {
  final document = entry.value;
  if (document is! Document || p.isAbsolute(document.path)) return entry;
  if (p.dirname(from) == p.dirname(to)) return entry;
  final path = p.relative(p.join(p.dirname(from), document.path), from: p.dirname(to));
  return Located(
    Document(document.head, document.account, path),
    source: entry.source,
    line: entry.line,
    endLine: entry.endLine,
  );
}

final _wildcard = RegExp(r'[*?[]');

/// The files an include refers to: `*`, `?` and `[abc]` match within a name, and `**` matches any
/// depth of folders. Names come in the order the disk lists them, the same as in Beancount.
List<String> _find(String pattern) {
  final parts = p.split(pattern);
  if (parts.last == '**') parts.add('*');
  var found = [parts.first];
  for (final part in parts.skip(1)) {
    found = [
      for (final base in found)
        if (part == '**')
          ..._foldersIn(base)
        else if (part.contains(_wildcard))
          ..._list(base).map((e) => e.path).where((path) => _matches(p.basename(path), part))
        else
          p.join(base, part),
    ];
  }
  return found.where(_isFile).toList();
}

/// A link to nothing counts too, so that it is reported when it can't be opened.
bool _isFile(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound &&
    !FileSystemEntity.isDirectorySync(path);

List<FileSystemEntity> _list(String folder) {
  try {
    return Directory(folder).listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
}

/// [folder] and every folder below it, leaving out hidden ones. Links are followed, except back to
/// a folder they are in, which would never end.
Iterable<String> _foldersIn(String folder, [Set<String> above = const {}]) sync* {
  if (!FileSystemEntity.isDirectorySync(folder)) return;
  final real = Directory(folder).resolveSymbolicLinksSync();
  if (above.contains(real)) return;
  yield folder;
  for (final entity in _list(folder)) {
    if (!p.basename(entity.path).startsWith('.')) {
      yield* _foldersIn(entity.path, {...above, real});
    }
  }
}

bool _matches(String name, String pattern) {
  if (name.startsWith('.') && !pattern.startsWith('.')) return false;
  final source = pattern.replaceAllMapped(
    RegExp(r'\[(!?)([^\]]+)\]|[^\[]|\['),
    (m) => switch (m[0]!) {
      '*' => '.*',
      '?' => '.',
      _ when m[2] != null =>
        '[${m[1]!.isEmpty ? '' : '^'}${m[2]!.replaceAllMapped(RegExp(r'[\\^]'), (c) => '\\${c[0]}')}]',
      final other => RegExp.escape(other),
    },
  );
  try {
    return RegExp('^$source\$', dotAll: true).hasMatch(name);
  } on FormatException {
    return false; // A range written backwards, such as [z-a].
  }
}
