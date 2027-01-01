import 'package:ledger/ledger.dart' show Day, Decimal;

import '../shared/days.dart';

/// What there is to find of a transaction. [text] is in small letters.
typedef Searchable = ({String text, Set<String> amounts, Set<Decimal> numbers, Set<Day> days});

/// What a person looks for. Each word has to be somewhere, and a number can also be the amount.
///
/// Amounts can have a limit, as in “>100”, “over 100” or “between 10 and 20”, and days can be “3
/// November”, “November”, “Nov 2030”, “last month” or “yesterday”. All of these words can also be in a
/// name, so what has them in its text is found too.
class Search {
  factory Search(String text, {required Day today}) {
    final wanted = <bool Function(Searchable)>[];
    var rest = text.toLowerCase().replaceAll(_gaps, ' ').trim();
    void take(RegExp phrase, bool Function(Searchable) Function(RegExpMatch) finds) {
      rest = rest.replaceAllMapped(phrase, (match) {
        final said = match[0]!.trim(), isIt = finds(match as RegExpMatch);
        wanted.add((it) => isIt(it) || it.text.contains(said));
        return ' ';
      });
    }

    take(_between, (match) {
      final from = _numberIn(match[1]!), to = _numberIn(match[2]!);
      return (it) => it.numbers.any((n) => n.compareTo(from) >= 0 && n.compareTo(to) <= 0);
    });
    take(_limited, (match) => _limit(_signs[match[1]]!, match[2]!));
    take(_dated, (match) {
      final month = _monthIn(match.namedGroup('month')!);
      final day = int.tryParse(match.namedGroup('day') ?? '');
      final year = int.tryParse(match.namedGroup('year') ?? '');
      return _onDay(
        (it) =>
            it.start.month == month &&
            (day == null || it.start.day == day) &&
            (year == null || it.start.year == year),
      );
    });
    take(_near, (match) {
      final said = match[1]!, month = today.month;
      return _onDay(switch (said) {
        'today' => (it) => it == today,
        'yesterday' => (it) => it == today.addDays(-1),
        'this month' => (it) => it.month == month,
        'last month' => (it) => it.month == month + -1,
        'this year' => (it) => it.start.year == today.start.year,
        _ => (it) => it.start.year == today.start.year - 1,
      });
    });

    // `> 100` is one thing.
    for (final word in rest.replaceAllMapped(_apart, (match) => match[1]!).split(' ')) {
      if (word.isEmpty) continue;
      final match = _signed.firstMatch(word), after = match?[2] ?? '';
      // The number is still to be typed.
      if (match != null && after.isEmpty) continue;
      if (match != null && _number.hasMatch(after)) {
        wanted.add(_limit(match[1]!, after));
        continue;
      }
      final amount = _amountIn(word);
      wanted.add(
        (it) =>
            it.text.contains(word) ||
            amount != null && it.amounts.any((written) => written.startsWith(amount)),
      );
    }
    return Search._(wanted);
  }
  const Search._(this._wanted);
  final List<bool Function(Searchable)> _wanted;

  bool get isEmpty => _wanted.isEmpty;
  bool finds(Searchable it) => _wanted.every((isIn) => isIn(it));

  static bool Function(Searchable) _onDay(bool Function(Day) test) =>
      (it) => it.days.any(test);

  static bool Function(Searchable) _limit(String sign, String amount) {
    final limit = _numberIn(amount);
    final fits = switch (sign) {
      '>' => (int order) => order > 0,
      '<' => (int order) => order < 0,
      '>=' || '≥' => (int order) => order >= 0,
      _ => (int order) => order <= 0,
    };
    return (it) => it.numbers.any((number) => fits(number.compareTo(limit)));
  }

  static final _gaps = RegExp(r'\s+');

  /// `1,234`, `S$12.50` or `100.`
  static const _amount = r'[^\d\s<>=≤≥]{0,3}\d[\d,]*(?:\.\d*)?';
  static final _number = RegExp(r'^[^\d]{0,3}(\d[\d,]*(?:\.\d*)?)$');
  static final _signed = RegExp(r'^([<>]=?|[≤≥])(.*)$'), _apart = RegExp(r'([<>≤≥]=?)\s+(?=\S)');

  /// Where a phrase begins and ends.
  static const _from = r'(?<!\S)', _until = r'(?!\S)';

  static const _signs = {
    'over': '>',
    'above': '>',
    'more than': '>',
    'at least': '>=',
    'under': '<',
    'below': '<',
    'less than': '<',
    'at most': '<=',
    'up to': '<=',
  };
  static final _limited = RegExp('$_from(${_signs.keys.join('|')}) ($_amount)$_until');
  static final _between = RegExp('${_from}between ($_amount) and ($_amount)$_until');

  static final _months = [for (var i = 1; i <= 12; i++) Month(2000, i).name.toLowerCase()];
  static final _anyMonth = [
    ..._months,
    'sept',
    for (final name in _months) name.substring(0, 3),
  ].join('|');
  static int _monthIn(String said) => _months.indexWhere((name) => name.startsWith(said)) + 1;

  /// A short name needs a day or a year beside it, because “mar” can become “market”.
  static final _dated = RegExp(
    '$_from(?:(?:in|on|from|during) )?'
    '(?=\\d{1,2} |(?:$_anyMonth) \\d{4}$_until|(?:${_months.join('|')})$_until)'
    '(?:(?<day>\\d{1,2}) )?(?<month>$_anyMonth)(?: (?<year>\\d{4}))?$_until',
  );
  static final _near = RegExp(
    '$_from(?:(?:in|on|from|during) )?((?:this|last) (?:month|year)|today|yesterday)$_until',
  );

  /// `1,234` finds 1,234.00 and 1,234.50, and `12.5` finds 12.50.
  static String? _amountIn(String word) {
    final digits = _number.firstMatch(word)?[1]?.replaceAll(',', '');
    return digits == null || digits.contains('.') ? digits : '$digits.';
  }

  static Decimal _numberIn(String word) {
    final digits = _number.firstMatch(word)![1]!.replaceAll(',', '');
    return Decimal.parse(digits.endsWith('.') ? '${digits}0' : digits);
  }
}
