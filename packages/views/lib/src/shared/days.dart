import 'package:ledger/ledger.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// How days are written.
extension DayText on Day {
  /// `3 Nov`
  String get short => '${start.day} ${month.short}';

  /// `3 November`
  String get long => '${start.day} ${month.name}';

  /// `3 Nov 2030`
  String get full => '$short ${start.year}';

  /// [short], or [full] if it isn't in the year of [today].
  String near(Day today) => start.year == today.start.year ? short : full;

  /// [long], with its year if that isn't the one of [today].
  String longNear(Day today) => start.year == today.start.year ? long : '$long ${start.year}';

  Month get month => Month.of(this);
}

/// A calendar month, held as `YYYY-MM` so it sorts as text.
extension type const Month._(String iso) implements String {
  Month(int year, int month) : this.of(Day(year, month, 1));
  Month.of(Day day) : this._(day.iso.substring(0, 7));

  Day get first => Day.parse('$iso-01');
  Day get last => (this + 1).first.addDays(-1);

  Month operator +(int months) {
    final from = first.start, to = DateTime.utc(from.year, from.month + months);
    return Month(to.year, to.month);
  }

  /// How many months it is after [other].
  int operator -(Month other) {
    final to = first.start, from = other.first.start;
    return (to.year - from.year) * 12 + to.month - from.month;
  }

  int get year => first.start.year;

  /// `Nov`
  String get short => name.substring(0, 3);

  /// `November`
  String get name => _months[first.start.month - 1];

  /// `November 2030`
  String get full => '$name ${first.start.year}';

  /// [name], or [full] if it isn't in the year of [today].
  String near(Day today) => first.start.year == today.start.year ? name : full;
}

/// One or more whole months in a row.
final class MonthRange {
  const MonthRange(this.first, this.last);
  final Month first, last;

  /// The months of a calendar year.
  MonthRange.year(int year) : this(Month(year, 1), Month(year, 12));

  /// The only month. Null if there are several.
  Month? get month => first == last ? first : null;

  bool has(Day day) => day.month.compareTo(first) >= 0 && day.month.compareTo(last) <= 0;

  List<Month> get months => monthsFrom(first, last);

  /// `November`, `2029`, `September to November` or `November 2029 to January 2030`. Without a year
  /// if all of it is in the one of [today].
  String near(Day today) {
    final from = first.first.start, to = last.first.start;
    if (first == last) return first.near(today);
    if (from.year != to.year) return '${first.full} to ${last.full}';
    if (from.month == 1 && to.month == 12) return '${from.year}';
    return '${first.name} to ${last.near(today)}';
  }

  @override
  bool operator ==(Object other) =>
      other is MonthRange && other.first == first && other.last == last;
  @override
  int get hashCode => Object.hash(first, last);

  /// For tests.
  @override
  String toString() => '$first to $last';
}

/// Twelve months that somebody counts as a year. It is called after the calendar year that it ends in.
final class FinancialYear {
  const FinancialYear(this.end);
  static const calendar = FinancialYear(12);

  /// The last month, from 1 to 12.
  final int end;

  /// `March`
  String get endName => _months[end - 1];

  /// The year that [month] is in.
  int of(Month month) => month.year + (month.first.start.month > end ? 1 : 0);

  MonthRange months(int year) => MonthRange(Month(year, end) + -11, Month(year, end));

  bool isLast(Month month) => month.first.start.month == end;

  /// `2030`, or `FY2030` if it isn't the calendar year.
  String nameOf(int year) => this == calendar ? '$year' : 'FY$year';

  @override
  bool operator ==(Object other) => other is FinancialYear && other.end == end;
  @override
  int get hashCode => end.hashCode;
}

extension OneMonth on Month {
  /// Only this month.
  MonthRange get only => MonthRange(this, this);
}

/// A year of months, the last of them [newest], as every screen shows them.
List<Month> monthsUntil(Month newest) => monthsFrom(newest + -11, newest);

/// All months from the [first] to the [last].
List<Month> monthsFrom(Month first, Month last) => [
  for (var on = 0; on <= last - first; on++) first + on,
];
