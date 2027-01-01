import 'package:ledger/statement.dart';

/// What a cell holds when the bank leaves it empty.
bool isBlank(String cell) => const {'', '-', 'N/A'}.contains(cell);

final _spaces = RegExp(r'\s+');

final _moreThanSpaces = RegExp(r'  |[^\S ]');

/// Runs of spaces and line breaks made single.
String singleSpaced(String text) {
  final trimmed = text.trim();
  return trimmed.contains(_moreThanSpaces) ? trimmed.replaceAll(_spaces, ' ') : trimmed;
}

/// Column names are compared without spaces or capitals, which banks change now and then.
String columnKey(String name) => name.replaceAll(_spaces, '').toLowerCase();

final _number = RegExp(r'^([+-]?) ?\$?(\d{1,3}(?:,\d{3})+|\d+)?(\.\d+)?$');

/// How a bank writes its numbers, where that isn't like `-1,234.50`.
class NumberStyle {
  const NumberStyle({
    this.decimalComma = false,
    this.minus,
    this.plus,
    this.symbol,
    this.thousands,
  });

  /// Whether `1.234,50` is more than a thousand.
  final bool decimalComma;

  /// What stands behind a number that is below zero, such as CR on a card. Or `()`, if such a number
  /// is in brackets.
  final String? minus;

  /// What stands behind one that isn't, where the bank writes something behind both.
  final String? plus;

  /// What the bank writes for the currency, before the number or behind it, such as `£`.
  final String? symbol;

  /// What separates thousands, if it isn't the comma, or the point with [decimalComma].
  final String? thousands;

  /// This one for numbers with [symbol] beside them.
  NumberStyle withSymbol(String symbol) => NumberStyle(
    decimalComma: decimalComma,
    minus: minus,
    plus: plus,
    symbol: symbol,
    thousands: thousands,
  );

  /// Null if [text] isn't a number written this way. The [symbol] can be missing.
  Decimal? parse(String text) {
    var number = text;
    if (symbol case final symbol?) {
      final (before, behind) = _around[symbol] ??= (
        RegExp('^([(+−-]?) ?${RegExp.escape(symbol)} ?'),
        RegExp(' ?${RegExp.escape(symbol)}(\\)?)\$'),
      );
      final other = number.replaceFirstMapped(before, (m) => m[1]!);
      number = other == number ? number.replaceFirstMapped(behind, (m) => m[1]!) : other;
    }
    if (thousands case final thousands?) {
      number = number.replaceAll(
        RegExp('(?<=\\d)${thousands == ' ' ? r'\s' : RegExp.escape(thousands)}(?=\\d{3}(?!\\d))'),
        '',
      );
    }
    if (plus case final plus? when number.endsWith(plus)) {
      final above = parseNumber(
        number.substring(0, number.length - plus.length).trim(),
        decimalComma: decimalComma,
      );
      // With a minus sign as well, it could be either.
      return above == null || above.isNegative ? null : above;
    }
    return parseNumber(number, decimalComma: decimalComma, minus: minus);
  }

  static final _around = <String, (RegExp, RegExp)>{};

  @override
  bool operator ==(Object other) => other is NumberStyle && other._given == _given;

  @override
  int get hashCode => _given.hashCode;

  (bool, String?, String?, String?, String?) get _given =>
      (decimalComma, minus, plus, symbol, thousands);
}

/// Reads `1,234.50`, `-3`, `$12.00` or `-$12.00`. With [decimalComma] it reads `1.234,50`. With a
/// [minus] such as CR, a number with that behind it is below zero. With `()`, one in brackets is.
///
/// Null if [text] is anything else, such as `1,23`, where the comma can't be separating thousands.
Decimal? parseNumber(String text, {bool decimalComma = false, String? minus}) {
  // Some banks write the longer sign for it.
  if (text.contains('−')) {
    return parseNumber(text.replaceAll('−', '-'), decimalComma: decimalComma, minus: minus);
  }
  final (before, after) = minus == '()' ? ('(', ')') : ('', minus);
  if (after != null && text.startsWith(before) && text.endsWith(after)) {
    final number = text.substring(before.length, text.length - after.length).trim();
    // A number with a sign at both ends could be either.
    if (number.startsWith(RegExp('[+-]'))) return null;
    final amount = parseNumber(number, decimalComma: decimalComma);
    return amount == null ? null : -amount;
  }
  final plain = decimalComma
      ? text.replaceAllMapped(RegExp('[.,]'), (m) => m[0] == ',' ? '.' : ',')
      : text;
  final m = _number.firstMatch(plain);
  if (m == null) return null;
  return Decimal.tryParse('${m[1]}${m[2] ?? ''}${m[3] ?? ''}');
}

/// A time beside a day, with or without what it is counted from. It has no group.
const timeShape =
    r'\d{1,2}:\d{2}(?::\d{2}(?:[.,]\d+)?)?(?: ?[AaPp]\.?[Mm]\.?)?(?: ?(?:Z|UTC|GMT|[+-]\d{2}:?\d{2}))?';

/// How a bank writes its days, such as `%d %b %Y` for `31 Jan 2026`. A time beside one is `%t`, and is
/// left out: the day is the one that the bank wrote.
class DayPattern {
  DayPattern._(this.pattern, this._shape, this._parts, {required this.neverLater});
  final String pattern;
  final RegExp _shape;

  /// The letter of each group in [_shape].
  final List<String> _parts;

  /// Whether a day without a year is at most a year before the one it's near, and never after it.
  final bool neverLater;

  static const _groups = {
    'd': r'(\d{1,2})',
    'm': r'(\d{1,2})',
    // Four letters are only for one month, which is often written like that.
    'b': '([A-Za-z]{3}|[Ss]ept|SEPT)',
    'B': '([A-Za-z]{3,})',
    'Y': r'(\d{4})',
    'y': r'(\d{2})',
  };
  static const _months = [
    'january', 'february', 'march', 'april', 'may', 'june', //
    'july', 'august', 'september', 'october', 'november', 'december',
  ];

  /// Whether it gives a year. If not, [parse] has to be told what the day is near.
  bool get hasYear => _parts.any((part) => part.toLowerCase() == 'y');

  /// Null if [pattern] doesn't give a day and a month once each, and a year at most once.
  static DayPattern? tryParse(String pattern, {bool neverLater = false}) {
    final parts = <String>[], shape = StringBuffer('^');
    // Without anything between them, 1122030 could be 1 December or 11 February.
    final isPacked = RegExp('%[dmYy]%[dmYy]').hasMatch(pattern);
    for (var i = 0; i < pattern.length; i++) {
      if (pattern[i] != '%') {
        shape.write(RegExp.escape(pattern[i]));
        continue;
      }
      final part = ++i < pattern.length ? pattern[i] : '';
      if (part == 't') {
        shape.write('(?:$timeShape)');
        continue;
      }
      if (!_groups.containsKey(part)) return null;
      parts.add(part);
      shape.write(isPacked && 'dm'.contains(part) ? r'(\d{2})' : _groups[part]);
    }
    final kinds = [for (final p in parts) p.toLowerCase() == 'b' ? 'm' : p.toLowerCase()]..sort();
    if (!const {'dm', 'dmy'}.contains(kinds.join())) return null;
    return DayPattern._(pattern, RegExp('$shape\$'), parts, neverLater: neverLater);
  }

  /// Null if [text] isn't a day written this way. With [swapped], what the pattern takes for the day
  /// is the month, and the other way round. Nobody does that after a year.
  ///
  /// If the pattern has no year, it's the one that brings the day closest to [near], or with
  /// [neverLater] the last one that doesn't bring it after [near]. Null if that isn't clear.
  Day? parse(String text, {bool swapped = false, Day? near}) {
    final m = _shape.firstMatch(singleSpaced(text));
    if (m == null || swapped && _parts.first.toLowerCase() == 'y') return null;
    var year = 0, month = 0, day = 0;
    for (final (i, part) in _parts.indexed) {
      final value = m[i + 1]!;
      switch (part) {
        case 'Y':
          year = int.parse(value);
        case 'y':
          year = int.parse(value);
          year += year < 70 ? 2000 : 1900;
        case 'm':
          month = int.parse(value);
        case 'd':
          day = int.parse(value);
        case 'b':
          month = 1 + _months.indexWhere((name) => name.startsWith(value.toLowerCase()));
        case 'B':
          month = 1 + _months.indexOf(value.toLowerCase());
      }
    }
    if (swapped) (day, month) = (month, day);
    Day? inYear(int year) => Day.tryParse('${'$year'.padLeft(4, '0')}-$month-$day');
    if (hasYear) return inYear(year);
    if (near == null) return null;
    if (neverLater) {
      final year = near.start.year, same = inYear(year);
      return same != null && same.compareTo(near) <= 0 ? same : inYear(year - 1);
    }
    final from = near.start;
    for (final year in [from.year, from.year - 1, from.year + 1]) {
      final found = inYear(year);
      if (found != null && found.start.difference(from).inDays.abs() <= _halfAYear) return found;
    }
    return null;
  }

  /// In days. A day further away than this from both sides could be in either year.
  static const _halfAYear = 182;

  /// [day] written this way, so that [parse] finds it again. If it can't, because the pattern has
  /// two digits for a year that needs four, it's written as `2030-01-31`.
  String write(Day day) {
    final [year, month, date] = day.split('-');
    final name = _months[int.parse(month) - 1];
    final short = '${name[0].toUpperCase()}${name.substring(1, 3)}';
    final text = pattern.replaceAllMapped(
      RegExp('%(.)'),
      (part) => switch (part[1]!) {
        'Y' => year,
        'y' => year.substring(2),
        'm' => month,
        'b' => short,
        'B' => '$short${name.substring(3)}',
        't' => '12:00',
        _ => date,
      },
    );
    return parse(text) == day ? text : day;
  }
}

final _currency = RegExp(r'^[A-Z]{3}$');
bool isCurrency(String text) => _currency.hasMatch(text);

/// Whether [text] is one of the currencies that most bank files are in.
bool isKnownCurrency(String text) => _currencies.contains(text);

/// The three capital letters of the currency that a file calls [text]. Some files write `usd`. That is
/// only taken for the currencies that most files are in, so that no other word becomes one.
String currencyNamed(String text) =>
    text == text.toLowerCase() && isKnownCurrency(text.toUpperCase()) ? text.toUpperCase() : text;

const _currencies = {
  'AED', 'AUD', 'BRL', 'CAD', 'CHF', 'CNH', 'CNY', 'CZK', 'DKK', 'EUR', 'GBP', 'HKD', 'HUF', //
  'IDR', 'ILS', 'INR', 'JPY', 'KRW', 'MXN', 'MYR', 'NOK', 'NZD', 'PHP', 'PLN', 'RON', 'SAR', //
  'SEK', 'SGD', 'THB', 'TRY', 'TWD', 'USD', 'VND', 'ZAR',
};

final _commodity = RegExp(r"^(?!(TRUE|FALSE|NULL)$)[A-Z]([A-Z0-9'._-]*[A-Z0-9])?$");

/// [text] in capitals, with a dash for anything Beancount doesn't allow in the name of a
/// commodity. Null if that still isn't one, because it starts with a digit or is a word that
/// Beancount keeps for itself.
String? commodityName(String text) {
  final name = text
      .toUpperCase()
      .replaceAll(RegExp(r"[^A-Z0-9'._-]+"), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return _commodity.hasMatch(name) ? name : null;
}

/// What the ledger calls the investment that a table of [bank] has the [code] of. One that starts with
/// a digit, such as the CUSIP of a bond, gets the name of the bank in front. Null if it isn't one.
String? commodityOf(String code, {required String bank}) =>
    commodityName(code) ?? (code.startsWith(RegExp('[0-9]')) ? commodityName('$bank-$code') : null);
