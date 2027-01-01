import 'package:ledger/ledger.dart';

import '../shared/money.dart';

/// The parts of a line such as “4.50 kopi yesterday” that mean the same in every ledger.
class Line {
  const Line(this.words, {this.day, this.amount, this.currency, this.isIn = false});

  /// [names] are numbers that can also name an account, such as the last digits of a card.
  factory Line.of(String text, {required Day today, Set<String> names = const {}}) {
    final (:day, :rest) = _dayIn(text, today);
    final line = _withAmount(rest, day, today, names);
    // “12 may cafe” isn’t about the 12th of May if that leaves no amount.
    return line.amount == null && day != null ? _withAmount(text, null, today, names) : line;
  }

  /// What is left of the line.
  final List<String> words;

  /// Null if the line doesn't say.
  final Day? day;

  /// Never below zero.
  final Decimal? amount;

  /// Its code, or `$` if the line doesn't say which dollar.
  final String? currency;

  /// Whether the amount has a plus.
  final bool isIn;
}

/// A line about shares, such as “10 acme at 20.50 dividend”, with the price of one of them.
class LineWithPrice {
  const LineWithPrice(this.line, {this.price, this.currency});

  /// What looks like a price comes out of [text] first, so that the rest says how many there were.
  factory LineWithPrice.of(String text, {required Day today, Set<String> names = const {}}) {
    for (final match in _amount.allMatches(text).toList().reversed) {
      final before = _at.firstMatch(text.substring(0, match.start));
      final after = _each.firstMatch(text.substring(match.end));
      if (before == null && after == null) continue;
      final rest = [
        text.substring(0, before?.start ?? match.start),
        text.substring(match.end + (after?.end ?? 0)),
      ].join(' ');
      return LineWithPrice(
        Line.of(rest, today: today, names: names),
        price: _numberIn(match),
        currency: _currencyIn(match),
      );
    }
    return LineWithPrice(Line.of(text, today: today, names: names));
  }

  /// Its amount is how many there were.
  final Line line;

  /// Null if the line doesn't say.
  final Decimal? price;

  /// Of [price], as in [Line.currency].
  final String? currency;

  static final _at = RegExp(r'(?<!\S)(?:at\s+|@\s*)$', caseSensitive: false);
  static final _each = RegExp(r'^\s+(?:each|(?:a|per) (?:share|unit))(?!\S)', caseSensitive: false);
}

/// By what people write, in small letters: the symbol or the code.
final _currencies = {
  for (final MapEntry(key: code, value: symbol) in currencySymbols.entries) ...{
    code.toLowerCase(): code,
    symbol.toLowerCase(): code,
  },
  for (final code in ['CHF', 'SEK', 'NOK', 'DKK', 'AED', 'BND']) code.toLowerCase(): code,
  r'$': r'$',
};

/// Digits that aren't a part of a word, with a currency before or after them.
final _amount = () {
  final currency = (_currencies.keys.toList()..sort((a, b) => b.length - a.length))
      .map(RegExp.escape)
      .join('|');
  return RegExp(
    '(?<![\\p{L}\\p{Nd}.,/+-])([+-]?)(?:($currency)\\s?)?'
    r'(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+,\d{2}|\d*\.\d+|\d+)'
    '(?:\\s?($currency))?(?![\\p{L}\\p{Nd}/-]|[.,]\\d)',
    unicode: true,
    caseSensitive: false,
  );
}();

final _cents = RegExp('[.,]'), _centsAfterComma = RegExp(r'^\d+,\d{2}$');

Line _withAmount(String text, Day? day, Day today, Set<String> names) {
  final line = text.trim(), found = _amount.allMatches(line).toList();
  if (found.isEmpty) return Line(_wordsOf(line), day: day);
  // “kopi 5 4417” is S$5 with the card.
  if (found.length > 1 && names.contains(found.last[0])) found.removeLast();
  // “2 kopi 4.50” is S$4.50: what looks most like money, and else what the line starts or ends
  // with.
  final best =
      found.where((m) => m[2] != null || m[4] != null).firstOrNull ??
      found.where((m) => m[3]!.contains(_cents)).firstOrNull ??
      (found.first.start == 0 ? found.first : found.last);
  final words = _wordsOf('${line.substring(0, best.start)} ${line.substring(best.end)}');
  return Line(
    words,
    day: day ?? _weekdayIn(words, today),
    amount: _numberIn(best),
    currency: _currencyIn(best),
    isIn: best[1] == '+',
  );
}

/// What a match of [_amount] says.
Decimal _numberIn(Match match) {
  final digits = match[3]!;
  final plain = digits.replaceAll(',', _centsAfterComma.hasMatch(digits) ? '.' : '');
  return Decimal.parse(plain.startsWith('.') ? '0$plain' : plain);
}

String? _currencyIn(Match match) => _currencies[(match[2] ?? match[4])?.toLowerCase()];

final _spaces = RegExp(r'\s+');
List<String> _wordsOf(String text) => text.split(_spaces).where((word) => word.isNotEmpty).toList();

RegExp _phrase(String pattern) =>
    RegExp('(?<!\\S)(?:on\\s+)?(?:$pattern)(?!\\S)', caseSensitive: false);

const _months =
    'jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|'
    'oct(?:ober)?|nov(?:ember)?|dec(?:ember)?';
final _today = _phrase('today'), _yesterday = _phrase('yesterday');
final _iso = _phrase(r'(\d{4})-(\d{1,2})-(\d{1,2})');
final _slashed = _phrase(r'(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?');
final _named = _phrase('(\\d{1,2})(?:st|nd|rd|th)?\\s+($_months)(?:\\s+(\\d{4}))?');

/// The day that a text says, with the text without it.
({Day? day, String rest}) _dayIn(String text, Day today) {
  int monthOf(String name) =>
      _months.split('|').indexWhere((month) => month.startsWith(name.substring(0, 3))) + 1;
  for (final (phrase, dayOf) in <(RegExp, Day? Function(Match))>[
    (_today, (_) => today),
    (_yesterday, (_) => today.addDays(-1)),
    (_iso, (m) => _dayOf(m[1], int.parse(m[2]!), m[3]!, today)),
    (_slashed, (m) => _dayOf(m[3], int.parse(m[2]!), m[1]!, today)),
    (_named, (m) => _dayOf(m[3], monthOf(m[2]!.toLowerCase()), m[1]!, today)),
  ]) {
    final match = phrase.firstMatch(text);
    if (match == null) continue;
    if (dayOf(match) case final day?) {
      return (day: day, rest: '${text.substring(0, match.start)} ${text.substring(match.end)}');
    }
  }
  return (day: null, rest: text);
}

/// Without a [year], the last time that the day came.
Day? _dayOf(String? year, int month, String day, Day today) {
  Day? inYear(int year) {
    final at = DateTime.utc(year, month, int.parse(day));
    return at.month == month ? Day(at.year, at.month, at.day) : null;
  }

  if (year != null) return inYear(int.parse(year) + (year.length == 2 ? 2000 : 0));
  final now = inYear(today.start.year);
  return now != null && now.compareTo(today) > 0 ? inYear(today.start.year - 1) : now;
}

final _weekday = RegExp(
  r'^(?:mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:rs?(?:day)?)?|fri(?:day)?|'
  r'sat(?:urday)?|sun(?:day)?)$',
);

/// Takes a day of the week out of [words], unless they start with it, as in “Sun Cafe”.
Day? _weekdayIn(List<String> words, Day today) {
  final at = words.indexWhere((word) => _weekday.hasMatch(word.toLowerCase()), 1);
  if (at < 1) return null;
  final wanted = const [
    'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun', //
  ].indexOf(words[at].substring(0, 3).toLowerCase());
  final hasMore = at > 1 && const {'on', 'last'}.contains(words[at - 1].toLowerCase());
  words.removeRange(hasMore ? at - 1 : at, at + 1);
  return today.addDays(-((today.start.weekday - 1 - wanted) % 7));
}
