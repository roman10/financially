import 'package:ledger/ledger.dart';

import '../shared/days.dart';
import '../shared/words.dart';

/// A bank's list of payments that isn't a statement, and what to get in its place.
class _Kind {
  const _Kind({
    required this.title,
    required this.paymentsIn,
    required this.why,
    required this.link,
    required this.most,
    required this.note,
  });

  /// The line that says what it is.
  final String title;

  /// The day of each payment, and the currency of the balance that it changed.
  final Iterable<(String currency, Day day)> Function(List<String> lines) paymentsIn;

  /// What it is, and what it lacks.
  final String why;

  /// Where the bank makes the statements.
  final String link;

  /// How many days one statement can be of.
  final int most;

  /// What else to know there.
  final String note;
}

const _kinds = {
  'Wise': _Kind(
    title: 'Transaction history',
    paymentsIn: _wisePayments,
    why:
        'Wise’s transaction history. It has no balances, so Pursefolk can’t check that nothing is '
        'missing. Wise’s balance statements have them.',
    link: 'https://wise.com/balances/statements/balance-statement/create',
    most: 365,
    note:
        'If Wise starts later than that, take its first day. A currency that you closed is under '
        '“Removed currencies”.',
  ),
};

/// Each payment is on two lines, and only the second ends with what the balance paid:
///
///     Spent by EXAMPLE PERSON | Example Cafe  6.80 EUR
///     3 April 2030 | Transaction: CARD-3 | Category: Food  0.10 SGD  10.10 SGD
///
/// It ends with `SGD, USD` if both paid a part. The words of a watermark, or the number of the page, can
/// be on lines in between.
Iterable<(String currency, Day day)> _wisePayments(List<String> lines) sync* {
  var above = '';
  for (final line in lines) {
    if (_besides.hasMatch(line)) continue;
    if (line.contains('| Transaction: ') &&
        !_nothingPaid.hasMatch(above) &&
        !_zero.hasMatch(line)) {
      if (_daysIn(line).firstOrNull case final day?) {
        for (final currency in _currencies.firstMatch(line)?[0]?.split(', ') ?? const <String>[]) {
          yield (currency, day);
        }
      }
    }
    above = line;
  }
}

final _besides = RegExp(r'^(This|is not|an official|statemen(t\.)?|\d+ / \d+)$');
final _nothingPaid = RegExp(r'\b(Card checked|Cancelled) \|');
final _zero = RegExp(r' 0(\.0+)? [A-Z]{3}$');
final _currencies = RegExp(r'\b[A-Z]{3}(, [A-Z]{3})*$');

List<Day> _daysIn(String line) => [
  for (final match in _day.allMatches(line))
    ?Day.tryParse('${match[3]}-${_months.indexOf(match[2]!.toLowerCase()) + 1}-${match[1]}'),
];
const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec', //
];
final _day = RegExp('\\b(\\d{1,2}) (${_months.join('|')})[a-z]* (\\d{4})\\b', caseSensitive: false);

/// What a list of payments that can't be proven is about.
class History {
  const History(this.first, this.last, this.paid);

  /// Of what it was made for, whether or not there are payments on them.
  final Day first, last;

  /// The days of the first and the last payment in each currency.
  final Map<String, (Day, Day)> paid;

  /// Null if [lines] aren't those of such a list of [bank].
  static History? inLines(String? bank, List<String> lines) {
    final kind = _kinds[bank];
    if (kind == null || !lines.take(_top).contains(kind.title)) return null;
    for (final line in lines.take(_top)) {
      if (_daysIn(line) case [final first, final last] when first.compareTo(last) <= 0) {
        final paid = <String, (Day, Day)>{};
        for (final (currency, day) in kind.paymentsIn(lines)) {
          final (from, to) = paid[currency] ?? (day, day);
          paid[currency] = (day.compareTo(from) < 0 ? day : from, day.compareTo(to) > 0 ? day : to);
        }
        return History(first, last, paid);
      }
    }
    return null;
  }

  /// How far down it says what it is, and of which days.
  static const _top = 30;

  /// As it was kept, or null if it can't be read.
  static History? fromFields(Object? fields) {
    if (fields case {
      'first': final String first,
      'last': final String last,
      'paid': final Map<Object?, Object?> paid,
    }) {
      if ((Day.tryParse(first), Day.tryParse(last)) case (final first?, final last?)) {
        return History(first, last, {
          for (final MapEntry(:key, :value) in paid.entries)
            if ((key, value) case (final String currency, [final String from, final String to]))
              if ((Day.tryParse(from), Day.tryParse(to)) case (final from?, final to?))
                currency: (from, to),
        });
      }
    }
    return null;
  }

  Map<String, Object> toFields() => {
    'first': first.iso,
    'last': last.iso,
    'paid': {
      for (final MapEntry(key: currency, value: (from, to)) in paid.entries)
        currency: [from.iso, to.iso],
    },
  };

  /// Whether the rows of [statements] of the same bank go from its first payment to its last one, in each
  /// currency. What is missing in between is told by their balances.
  bool isIn(Iterable<({String currency, Day first, Day last})> statements) {
    bool isThere(String currency, Day from, Day to) {
      final some = statements.where(
        (of) =>
            of.currency == currency &&
            of.first.compareTo(last) <= 0 &&
            of.last.compareTo(first) >= 0,
      );
      // A statement can have the same payment some days later.
      return some.any((of) => of.first.compareTo(from.addDays(_later)) <= 0) &&
          some.any((of) => of.last.compareTo(to) >= 0);
    }

    return paid.isNotEmpty && paid.entries.every((of) => isThere(of.key, of.value.$1, of.value.$2));
  }

  static const _later = 5;
}

/// The statements to get from a bank in place of lists of payments.
class StatementsToGet {
  const StatementsToGet._(this.bank, this._kind, this.periods, this.currencies);

  /// Null if there are no lists, or if nothing is known of the [bank].
  static StatementsToGet? of(String? bank, List<History> all) {
    final kind = _kinds[bank];
    if (bank == null || kind == null || all.isEmpty) return null;
    final periods = {for (final of in all) ..._split(of.first, of.last, kind.most)}.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    return StatementsToGet._(
      bank,
      kind,
      periods,
      {for (final of in all) ...of.paid.keys}.toList()..sort(),
    );
  }

  /// By calendar year if one statement can't have them all.
  static Iterable<(Day, Day)> _split(Day first, Day last, int most) sync* {
    if (last.start.difference(first.start).inDays < most) {
      yield (first, last);
      return;
    }
    for (var from = first; from.compareTo(last) <= 0;) {
      final end = Day(from.start.year, 12, 31), to = end.compareTo(last) < 0 ? end : last;
      yield (from, to);
      from = to.addDays(1);
    }
  }

  final String bank;
  final _Kind _kind;
  final List<(Day, Day)> periods;
  final List<String> currencies;

  /// Why the files aren't enough.
  String why({required bool isOne}) => '${isOne ? 'This is' : 'These are'} ${_kind.why}';

  /// Where to make them. It opens in the person's browser.
  Uri get link => Uri.parse(_kind.link);

  String get title => 'Make ${counted(periods.length, 'statement')} in $bank';

  /// What to choose there.
  List<(String, String)> get choices => [
    ('Dates', periods.map(_said).join('\n')),
    if (currencies.isNotEmpty) ('Currencies', listed(currencies)),
    ('File type', 'CSV'),
  ];
  String get note => _kind.note;

  static String _said((Day, Day) period) {
    final (first, last) = period;
    return '${first.start.year == last.start.year ? first.short : first.full} to ${last.full}';
  }
}
