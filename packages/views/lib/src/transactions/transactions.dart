import 'package:ledger/ledger.dart' show Day, Decimal;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/held.dart' show inCents;
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import 'about.dart';
import 'lines.dart';

export 'about.dart' show AboutFilter;
export 'lines.dart' show TransactionRow;

class TransactionList {
  const TransactionList({
    required this.filter,
    required this.rows,
    this.months = const {},
    this.about,
    this.widest = '',
  });

  /// What this is the answer to. A screen can still show it when the filter is another one.
  final TransactionFilter filter;

  /// Newest first.
  final List<TransactionRow> rows;

  /// What the rows of each month come to: “S$1,234.50 out · about S$6,480 in”. Empty if money only
  /// moved between own accounts.
  final Map<Month, String> months;

  /// What the filter shows. Null without a filter.
  final AboutFilter? about;

  /// The longest amount in [rows], for the width of its column.
  final String widest;
}

/// The transactions that fit a filter.
class TransactionsQuery extends LedgerQuery<TransactionList> {
  const TransactionsQuery(this.filter, {required this.today});
  final TransactionFilter filter;

  /// Decides which months need their year.
  final Day today;
  @override
  Object? get given => (filter, today);

  @override
  TransactionList answer(LedgerNow now) {
    final found = Lines.of(now).where(filter, today: today).toList();
    final rows = [for (final line in found) line.row];
    var widest = '';
    for (final TransactionRow(:amount) in rows) {
      if (amount.length > widest.length) widest = amount;
    }
    return TransactionList(
      filter: filter,
      rows: rows,
      months: _months(now, found),
      about: filter.isEmpty ? null : aboutFilter(now, filter, found, today: today),
      widest: widest,
    );
  }

  static Map<Month, String> _months(LedgerNow now, List<Line> found) {
    final out = <Month, _Sum>{}, into = <Month, _Sum>{};
    for (final (:row, :counted, inFile: _, category: _) in found) {
      final month = row.day.month, went = out[month] ??= _Sum(), came = into[month] ??= _Sum();
      for (final put in counted) {
        (put.number.isNegative ? went : came).add(now, put.number.abs(), put.currency, row.day);
      }
    }
    return {
      for (final MapEntry(key: month, value: went) in out.entries)
        month: [
          if (went.written(now) case final text when text.isNotEmpty) '$text out',
          if (into[month]!.written(now) case final text when text.isNotEmpty) '$text in',
        ].join(' · '),
    };
  }
}

/// Money in the main currency, at the rate of each day. What has no rate stays apart.
class _Sum {
  Decimal _main = Decimal.zero;
  bool _isConverted = false;
  final _apart = <String, Decimal>{};

  void add(LedgerNow now, Decimal number, String currency, Day day) {
    final main = now.mainCurrency;
    if (currency == main) {
      _main += number;
    } else if (now.prices.of(currency, currency: main, on: day) case final rate?) {
      _main += number * rate.number;
      _isConverted = true;
    } else {
      _apart[currency] = (_apart[currency] ?? Decimal.zero) + number;
    }
  }

  String written(LedgerNow now) {
    final main = Money(_main, now.mainCurrency), about = inCents(_main, now.mainCurrency);
    return listed([
      if (!_main.isZero)
        !_isConverted
            ? main.text
            // Less than one would be nothing without its cents.
            : 'about ${_main.withScale(0).isZero ? about.text : about.whole}',
      for (final MapEntry(key: currency, value: number) in _apart.entries)
        if (!number.isZero) now.names.amount(number, currency).text,
    ]);
  }
}
