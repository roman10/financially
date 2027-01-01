import 'dart:math';

import 'package:ledger/statement.dart';

/// A number as text, with a decimal point.
typedef Numeral = ({String numeral});

/// How a cell shows the number in it, such as `#,##0.00` or `dd/mm/yyyy`.
class NumberFormat {
  NumberFormat(String code) : _sections = _split(code);
  final List<_Section> _sections;

  /// The code of [number], which every program knows, so that files leave most of them out.
  static String known(int number) => switch (number) {
    2 || 4 || 7 || 8 || 39 || 40 || 43 || 44 => '0.00',
    >= 14 && <= 17 || >= 27 && <= 31 || >= 50 && <= 58 => 'd/m/yyyy',
    18 || 20 || >= 32 && <= 35 || 45 || 46 => 'h:mm',
    19 || 21 || 47 => 'h:mm:ss',
    22 || 36 => 'd/m/yyyy h:mm',
    _ => 'General',
  };

  /// What a cell with [value] holds: a [Numeral], a [DateTime] for a day, or text for a time and for
  /// nothing. Days are counted from 1904 if [from1904], and from 1900 otherwise.
  ///
  /// A number is written with a minus sign and a decimal point, whatever the format does with them.
  /// Letters that the format puts beside it, such as DR, stay beside it.
  Object show(double value, {required bool from1904}) {
    final section =
        _sections[switch (_sections.length) {
          1 => 0,
          2 => value < 0 ? 1 : 0,
          _ => value < 0 ? 1 : (value == 0 ? 2 : 0),
        }];
    if (section.isDay) {
      if (_day(value, from1904: from1904) case final day?) return day;
    } else if (section.isTime) {
      return _time(value, seconds: section.hasSeconds);
    } else if (value == 0 && section.hidesZero) {
      return '';
    }
    final number = _padded(_number(value, section.decimals), section.whole);
    return (
      numeral: [section.before, number, section.after].where((part) => part.isNotEmpty).join(' '),
    );
  }

  static DateTime? _day(double value, {required bool from1904}) {
    final days = value.isFinite ? value.floor() : -1;
    // Excel has a 29 February 1900, which never was. The last day it knows is in the year 9999.
    if (days < (from1904 ? 0 : 1) || days == 60 && !from1904 || days > 2958465) return null;
    final start = from1904
        ? DateTime.utc(1904)
        : (days < 60 ? DateTime.utc(1899, 12, 31) : DateTime.utc(1899, 12, 30));
    final day = start.add(Duration(days: days));
    return day.year > 9999 ? null : day;
  }

  static String _time(double value, {required bool seconds}) {
    if (!value.isFinite) return '$value';
    final all = (value % 1 * 86400).round();
    return [
      all ~/ 3600 % 24,
      all ~/ 60 % 60,
      if (seconds) all % 60,
    ].map((n) => '$n'.padLeft(2, '0')).join(':');
  }

  /// The first 15 digits of [value], as Excel does it, because the rest is noise: 0.1 + 0.2 is
  /// 0.30000000000000004. If the format shows cents, it's rounded to what the format shows. Without
  /// cents nothing is rounded, so that they aren't lost.
  static String _number(double value, int? decimals) {
    // Whole numbers can be exact for a little longer, such as the number of a card.
    if (value.abs() < 9007199254740992 && value == value.truncateToDouble()) {
      return '${Decimal(BigInt.from(value)).withScale(decimals ?? 0)}';
    }
    final isNoise = value.abs() < 1e-9 && (decimals ?? 0) < 2;
    // Not all digits are known, so it must not look as if they were.
    if (!value.isFinite || value.abs() >= 1e15 || isNoise) return value.toStringAsExponential();
    final [digits, power] = value.toStringAsExponential(14).split('e');
    final exact = Decimal(
      BigInt.parse(digits.replaceFirst('.', '')),
      14 - int.parse(power),
    ).trimmed;
    final shown = decimals ?? 0;
    if (shown < 2 || exact.scale <= shown) {
      return '${exact.scale < shown ? exact.withScale(shown) : exact}';
    }
    // Half a cent goes away from zero.
    final cut = BigInt.from(10).pow(exact.scale - shown), half = cut ~/ BigInt.two;
    final rounded = Decimal((exact.unscaled.abs() + half) ~/ cut, shown);
    return '${exact.isNegative ? -rounded : rounded}';
  }

  /// With zeros at the start, which banks use for the numbers of accounts.
  static String _padded(String number, int whole) =>
      number.replaceFirstMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(whole, '0'));

  /// One format for all numbers, or up to four for those above zero, below it, zero, and for text.
  static List<_Section> _split(String code) {
    final sections = [<String>[]];
    for (final part in _part.allMatches(code)) {
      part[0] == ';' ? sections.add([]) : sections.last.add(part[0]!);
    }
    return [for (final parts in sections) _Section(parts)];
  }

  /// Quoted text, one character after a backslash, room as wide as a character, a character that
  /// fills the cell, something in brackets, or anything else.
  static final _part = RegExp(
    r'"[^"]*"?|\\.|_.|\*.|\[[^\]]*\]|am/pm|a/p|general|.',
    caseSensitive: false,
    dotAll: true,
  );
}

class _Section {
  factory _Section(List<String> parts) {
    var before = '', after = '', digits = '', letters = '';
    for (final part in parts) {
      final first = part[0], small = part.toLowerCase();
      String? text;
      if (first == '"') {
        text = part.replaceAll('"', '');
      } else if (first == r'\') {
        text = part.substring(1);
      } else if (first == '[') {
        // [$USD-409] is a currency and a language, [h] is hours, and [Red] is only a colour.
        if (part.startsWith(r'[$')) text = part.substring(2, part.length - 1).split('-').first;
        if (RegExp(r'^\[[hms]+\]$').hasMatch(small)) letters += small;
      } else if (RegExp(r'^[dmyhs]$').hasMatch(small)) {
        letters += small;
      } else if (part.length == 1 && r'0#?.,%/eE'.contains(part)) {
        digits += part;
      } else if (part.length == 1) {
        text = part;
      }
      // Only letters and signs of currencies. Brackets are for showing that a number is below zero.
      final mark = (text ?? '').replaceAll(RegExp(r'[\x00-\x23\x25-\x40\[-`{-~\s]'), '');
      digits.isEmpty ? before += mark : after += mark;
    }
    final isDay = letters.contains(RegExp('[dy]')) || letters.contains('m') && !_hours(letters);
    final plain = RegExp(r'^([0#?,]*[0#?])(?:\.([0#?]*))?$').firstMatch(digits);
    return _Section._(
      // The reader of amounts would leave this one out as well.
      before: before == r'$' ? '' : before,
      after: after,
      isDay: isDay,
      isTime: !isDay && _hours(letters),
      hasSeconds: letters.contains('s'),
      hidesZero:
          !digits.contains('0') && !parts.any((p) => p == '@' || p.toLowerCase() == 'general'),
      // Excel allows 30.
      whole: min(30, '0'.allMatches(plain?[1] ?? '').length),
      decimals: plain == null ? null : min(30, plain[2]?.length ?? 0),
    );
  }

  const _Section._({
    required this.before,
    required this.after,
    required this.isDay,
    required this.isTime,
    required this.hasSeconds,
    required this.hidesZero,
    required this.whole,
    required this.decimals,
  });

  static bool _hours(String letters) => letters.contains(RegExp('[hs]'));

  /// Letters and signs of currencies, on either side of the number.
  final String before, after;
  final bool isDay, isTime, hasSeconds;

  /// Whether nothing, or only a dash, is shown for zero.
  final bool hidesZero;

  /// How many digits there are at least before the decimal point.
  final int whole;

  /// How many digits are shown after it. Null if the format shows something other than the number
  /// itself, such as a percentage.
  final int? decimals;
}
