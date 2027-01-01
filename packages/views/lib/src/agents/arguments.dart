import 'dart:math';

import 'package:agents/agents.dart';
import 'package:ledger/ledger.dart';

import '../shared/days.dart';
import '../shared/words.dart';
import 'given.dart';
import 'refused.dart';

/// What an agent asked for, once it is sure that it fits what the tool takes.
class Arguments {
  Arguments._(this._tool, this._given);

  /// Throws a [Refused] that says what is wrong. Whatever an agent sends can be here, so that never has
  /// any of it in it, but for the names of the tool's own inputs.
  factory Arguments.checked(AgentTool tool, Map<String, Object?> given) {
    for (final name in given.keys) {
      if (tool.inputs.containsKey(name)) continue;
      throw Refused(switch (tool.inputs.keys) {
        final names when names.isEmpty => '${tool.id} takes nothing, so leave that out.',
        final names => '${tool.id} only takes ${listed([...names])}.',
      });
    }
    for (final name in tool.required) {
      if (!given.containsKey(name)) throw Refused('${tool.id} needs “$name”.');
    }
    for (final MapEntry(key: name, :value) in given.entries) {
      if (_problemWith(tool.inputs[name]!, value) case final problem?) {
        throw Refused('“$name” has to be $problem.');
      }
    }
    return Arguments._(tool, given);
  }
  final AgentTool _tool;
  final Map<String, Object?> _given;

  /// More than any name, search or id has.
  static const _longest = 200;

  /// What it should be instead. Null if it fits.
  static String? _problemWith(Map<String, Object?> schema, Object? value) {
    switch (schema['type']) {
      case 'boolean':
        return value is bool ? null : 'true or false';
      case 'integer':
        final least = schema['minimum'] as int?, most = schema['maximum'] as int?;
        final number = _wholeOf(value);
        final fits = number != null && number >= (least ?? number) && number <= (most ?? number);
        if (fits) return null;
        return switch ((least, most)) {
          (final least?, final most?) => 'a whole number from $least to $most',
          (final least?, null) => 'a whole number of $least or more',
          _ => 'a whole number',
        };
      default:
        final most = schema['maxLength'] as int? ?? _longest;
        if (value is! String) return 'a text';
        if (value.length > most) return 'a text of up to $most characters';
        final pattern = schema['pattern'] as String?;
        if (pattern == null) return null;
        final fits = RegExp(pattern).hasMatch(value);
        // The pattern of a day fits 30 February too.
        if (pattern == _month) {
          return fits && Day.tryParse('$value-01') != null ? null : 'a month such as 2026-11';
        }
        if (pattern == _day) {
          return fits && Day.tryParse(value) != null ? null : 'a day such as 2026-11-30';
        }
        return fits ? null : 'an amount such as 12.50, without a sign or a currency';
    }
  }

  static final _month = AgentTool.getNetWorth.inputs['month']!['pattern']! as String;
  static final _day = AgentTool.addEntry.inputs['day']!['pattern']! as String;

  /// JSON has no whole numbers of its own, so some agents send `50.0`.
  static int? _wholeOf(Object? value) => switch (value) {
    final int whole => whole,
    final double number when number.abs() < 1e15 && number == number.truncateToDouble() =>
      number.toInt(),
    _ => null,
  };

  bool has(String name) => _given.containsKey(name);

  /// Null if it was left out, and also if there is nothing in it.
  String? text(String name) => switch (_given[name]) {
    final String text when plain(text).isNotEmpty => plain(text),
    _ => null,
  };

  /// What the tool says if it was left out.
  /// There is nothing after [_farthest], and adding to a larger one would go wrong.
  int number(String name) =>
      min(_wholeOf(_given[name] ?? _tool.inputs[name]!['default'])!, _farthest);
  static const _farthest = 1_000_000_000;
  bool isSet(String name) => _given[name] == true;

  Day? day(String name) => has(name) ? Day.parse(_given[name]! as String) : null;
  Month? month(String name) => has(name) ? Day.parse('${_given[name]}-01').month : null;
  Decimal? amount(String name) => has(name) ? Decimal.parse(_given[name]! as String) : null;
}

/// What an agent asked for as the record has it: “category: Eating out, from: 2026-11-01”. It can be
/// anything, so it is cut short. [called] says what the thing with an id is called.
String askedIn(AgentTool tool, Map<String, Object?> given, {String? Function(String id)? called}) {
  const most = 12, longest = 100;
  return [
    for (final MapEntry(key: name, :value) in given.entries.take(most))
      switch ((name, value)) {
        ('id', final String id) =>
          '${_idsAre[tool] ?? 'id'}: ${_short(called?.call(id) ?? id, longest)}',
        (_, true) when _words.containsKey(name) => _words[name]!,
        (_, false) when _words.containsKey(name) => 'not ${_words[name]}',
        _ => '${_words[name] ?? _short(name.replaceAll('_', ' '), 40)}: ${_short(value, longest)}',
      },
    if (given.length > most) 'and ${given.length - most} more',
  ].join(', ');
}

const _idsAre = {
  AgentTool.getTransaction: 'transaction',
  AgentTool.suggestCategory: 'transaction',
  AgentTool.fileTransaction: 'transaction',
  AgentTool.readFile: 'file',
};
const _words = {
  'min_amount': 'at least',
  'max_amount': 'at most',
  'unsorted': 'not sorted yet',
  'is_income': 'came in',
  'limit': 'at most this many',
  'offset': 'after the first',
  'from_line': 'from line',
};

String _short(Object? value, int most) {
  // Only the start of something endless has to be looked at.
  final text = switch (value) {
    final String text => text,
    null || num() || bool() => '$value',
    _ => 'something that isn’t a text or a number',
  };
  return cut(plain(cut(text, most * 2)), most);
}

/// [text] on one line and without what nobody can see in it, which could turn it around or make two
/// texts look the same. What joins the parts of an emoji stays, and what joins or parts letters, as in
/// Persian and Hindi. Latin letters are never joined.
///
/// Names that a person gave are compared like this too, because an agent can only send them so.
String plain(String text) => onOneLine(text.replaceAll(_lines, ' ').replaceAll(_unseen, ''));
final _lines = RegExp(r'[\p{Zl}\p{Zp}]', unicode: true);
final _unseen = RegExp(
  r'(?!(?<=[\p{Extended_Pictographic}\p{Emoji_Modifier}\uFE0F])\u200D(?=\p{Extended_Pictographic}))'
  r'(?!(?<=(?!\p{Script=Latin})[\p{L}\p{M}])[\u200C\u200D](?=(?!\p{Script=Latin})\p{L}))'
  r'[\p{Cf}\p{Cs}\u115F\u1160\u3164\uFFA0]',
  unicode: true,
);
