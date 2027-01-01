import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:toml/toml.dart';

import 'changed_layout.dart';
import 'format.dart';
import 'formats.dart';
import 'labels.dart';
import 'read.dart';
import 'recognise.dart';
import 'scramble.dart';
import 'values.dart';

/// A person's own format with a made-up file that it reads, for giving to others.
class SharedFormat {
  const SharedFormat({
    required this.name,
    required this.format,
    required this.sample,
    required this.words,
    required this.without,
    required this.rows,
    required this.problem,
  });

  /// What both files are called, without their endings.
  final String name;

  /// The format file, and the CSV file.
  final String format, sample;

  /// Words from the bank's file that aren't ones that any bank uses, so one could be a person's name.
  /// Those that were left out are in it too.
  final List<String> words;

  /// The words that were left out.
  final Set<String> without;

  /// How many rows the format reads from the sample.
  final int rows;

  /// Why these are of no use to anybody, in plain sentences. Null if they are.
  final String? problem;
}

/// Whether [shareFormat] can make a sample for [format].
bool canShare(Format format) => isPlain(format);

/// Makes [format], which read [bytes], ready for others, without the words in [without].
///
/// It never has the comments of the format in it, because a person can write anything there. Null if
/// there can't be a sample of such a file.
SharedFormat? shareFormat(
  Format format,
  Uint8List bytes, {
  Set<String> without = const {},
  Random? random,
}) {
  final table = canShare(format) ? tableToLabel(bytes) : null;
  if (table == null) return null;
  final out = _LeavingOut(format, {for (final word in without) word.toLowerCase()});
  final name = _nameFor(format.bank);
  final toml =
      '# How to read a file of ${format.bank.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')}. Made with '
      'Pursefolk, with a made-up file to try it on.\n'
      '${TomlDocument.fromMap(out.map..['id'] = name)}\n';

  // A header can have more columns than the format names.
  final header = format.match.header.isEmpty
      ? null
      : table.lines.where((line) => isHeader(line, format.match)).firstOrNull;
  final names = header == null
      ? null
      : [for (final (at, cell) in header.cells.indexed) out.nameOf(cell, at)];
  final sample = scrambled(
    bytes,
    format: format,
    names: names,
    keep: out.words.where((word) => !out.isLeftOut(word)).toSet(),
    random: random,
  )!;

  // Each once, however it is written.
  final unusual = <String, String>{
    for (final word in [
      ...out.words,
      for (final cell in header?.cells ?? const <String>[])
        for (final word in _word.allMatches(cell)) word[0]!,
    ])
      if (!isUsualWord(word) && !_isOfBanks(word) && !_isNumber.hasMatch(word))
        word.toLowerCase(): word,
  };
  final (rows, problem) = _tried(format, toml, bytes, sample, name, hasOtherNames: out.hasRenamed);
  return SharedFormat(
    name: name,
    format: toml,
    sample: sample,
    words: [...unusual.values],
    without: without,
    rows: rows,
    problem: problem,
  );
}

/// How many rows the shared format reads from the sample, and why it is of no use, if so.
(int, String?) _tried(
  Format format,
  String toml,
  Uint8List bytes,
  String sample,
  String name, {
  required bool hasOtherNames,
}) {
  const cantBe = 'This format can’t read a made-up file, so there is nothing to share.';
  (int, int)? read(String text, Uint8List bytes) {
    try {
      final file = readStatement('$name.csv', bytes, [Format.parse(text)]);
      return (
        file.statements.fold(0, (sum, statement) => sum + statement.rows.length),
        {for (final statement in file.statements) statement.account.number}.length,
      );
    } on FormatException {
      return null;
    } on NotRecognised {
      return null;
    }
  }

  final before = read(format.text, bytes);
  if (before == null || before.$1 == 0) return (0, cantBe);
  final now = read(toml, utf8.encode(sample));
  // With other names for its columns, it isn't about the bank's own file any more.
  final isFine = now == before && (hasOtherNames || read(toml, bytes) == before);
  return (now?.$1 ?? 0, isFine ? null : cantBe);
}

/// `my-bank` for `My Bank`.
String _nameFor(String bank) {
  final name = bank
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return name.isEmpty ? 'bank' : name;
}

/// What a format says, without some words.
class _LeavingOut {
  _LeavingOut(this.format, this.without) {
    _renameColumns();
    _dropValues();
    _shortenPatterns();
  }
  final Format format;

  /// In small letters.
  final Set<String> without;
  late final Map<String, dynamic> map = keysOf(format);

  /// The words that have to be in a file as they are.
  final words = <String>{};

  /// Whether a column has another name than in the bank's file.
  bool hasRenamed = false;

  /// Numbers are left out too: one of an account could be there.
  bool isLeftOut(String word) => without.contains(word.toLowerCase()) || _longNumber.hasMatch(word);

  bool _hasLeftOut(String text) => _word.allMatches(text).any((word) => isLeftOut(word[0]!));

  /// What the column [at] is called, which the bank calls [name].
  String nameOf(String name, int at) {
    if (!_hasLeftOut(name)) return name;
    hasRenamed = true;
    return 'Column ${at + 1}';
  }

  void _renameColumns() {
    final header = _table('match')?['header'];
    if (header is! List) return;
    final renamed = <String, String>{};
    for (final (at, names) in format.match.header.indexed) {
      if (!names.any(_hasLeftOut)) continue;
      final now = 'Column ${at + 1}';
      header[at] = now;
      hasRenamed = true;
      for (final name in names) {
        renamed[columnKey(name)] = now;
      }
    }
    if (renamed.isEmpty) return;
    Object? said(Object? column) => switch (column) {
      final String name => renamed[columnKey(name)] ?? name,
      final List<dynamic> columns => [for (final column in columns) said(column)],
      _ => column,
    };
    for (final (table, keys) in [
      ('columns', null),
      ('direction', {'column'}),
      ('fee', {'column'}),
      ('continued', {'text', 'account', 'currency', 'price_currency'}),
    ]) {
      _table(table)
          ?.updateAll((key, value) => keys == null || keys.contains(key) ? said(value) : value);
    }
    if (_table('expect') case final expect?) {
      map['expect'] = {
        for (final MapEntry(:key, :value) in expect.entries) said(key)! as String: value,
      };
    }
  }

  /// What the format expects in the rows. Without a value it doesn't read the rows that have it.
  void _dropValues() {
    if (_table('words') case final said?) {
      map['words'] = {
        for (final MapEntry(:key, :value) in said.entries)
          if (!_hasLeftOut(key) && !_hasLeftOut('$value')) key: value,
      };
      for (final text in [...said.keys, ...said.values.cast<String>()]) {
        words.addAll([for (final word in _word.allMatches(text)) word[0]!]);
      }
    }
    for (final (table, keys) in [
      ('expect', null),
      ('direction', {'money_in', 'money_out'}),
    ]) {
      _table(table)?.updateAll((key, values) {
        if (values is! List || !(keys?.contains(key) ?? true)) return values;
        final texts = values.cast<String>();
        for (final text in texts) {
          words.addAll([for (final word in _word.allMatches(text)) word[0]!]);
        }
        return [
          for (final text in texts)
            if (!_hasLeftOut(text)) text,
        ];
      });
    }
  }

  void _shortenPatterns() {
    if (_table('match') case final match? when match['contains'] != null) {
      _setOrDrop(match, 'contains', _shortened(match['contains'] as String));
    }
    for (final table in ['rows', 'fee', 'own_money']) {
      final keys = _table(table);
      if (keys == null) continue;
      for (final key in [...keys.keys]) {
        if (table == 'fee' && key != 'unless') continue;
        switch (keys[key]) {
          case final String pattern:
            _setOrDrop(keys, key, _shortened(pattern));
          case final List<dynamic> patterns:
            final left = [for (final pattern in patterns) ?_shortened(pattern as String)];
            _setOrDrop(keys, key, left.isEmpty ? null : left);
        }
      }
    }
    if (_table('own_money')?.isEmpty ?? false) map.remove('own_money');
    final find = _table('find');
    if (find == null) return;
    for (final key in [...find.keys]) {
      _setOrDrop(find, key, _shortened(find[key] as String));
    }
    // The day of a balance says nothing without it.
    if (!find.containsKey('balance')) {
      find.remove('opening_balance');
      if (_table('rows')?['closing_balance'] == null) find.remove('balance_day');
    }
    if (!find.containsKey('balance_day')) {
      _table('read')
        ?..remove('balance_day')
        ..remove('ends_on_balance_day');
      _table('rows')?.remove('days_overlap');
    }
  }

  Map<String, dynamic>? _table(String key) => map[key] as Map<String, dynamic>?;

  static void _setOrDrop(Map<String, dynamic> table, String key, Object? value) =>
      value == null ? table.remove(key) : table[key] = value;

  /// [pattern] with anything where a word was that is left out. Null if no word is left of those it
  /// had, because it would then fit nearly every line.
  String? _shortened(String pattern) {
    var had = false, has = false;
    final short = pattern.replaceAllMapped(_inPattern, (found) {
      final word = found[1];
      if (word == null) return found[0]!;
      words.add(word);
      if (isLeftOut(word)) {
        had = true;
        return '.*?';
      }
      has = true;
      return word;
    });
    if (!had) return pattern;
    return has ? short.replaceAll(RegExp(r'\.\*\?(?: *\.\*\?)+'), '.*?') : null;
  }
}

/// A word of a pattern as its group, or else what stands for something, such as `\d`, `[A-Z]` or `(?:`.
final _inPattern = RegExp(
  r'\\.|\(\?(?:<?[=!]|<\w+>|[\w-]*[:)])|\[(?:\\.|[^\]\\])*\]|\{[^}]*\}|([\p{L}\p{N}][\p{L}\p{N}\p{M}]*)',
  unicode: true,
);
final _word = RegExp(r'[\p{L}\p{N}][\p{L}\p{N}\p{M}]*', unicode: true);
final _isNumber = RegExp(r'^\d+$');
final _longNumber = RegExp(r'\d{4}');

/// Whether a format that comes with the app has [word] too.
bool _isOfBanks(String word) => _ofBanks.contains(word.toLowerCase());
final _ofBanks = {
  for (final format in builtInFormats())
    for (final names in format.match.header)
      for (final name in names)
        for (final word in _word.allMatches(name)) word[0]!.toLowerCase(),
};
