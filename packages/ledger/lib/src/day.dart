/// A calendar day with no time or time zone, held as `YYYY-MM-DD` so it sorts as text.
extension type const Day._(String iso) implements String {
  factory Day(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    if (year < 1 || year > 9999 || d.year != year || d.month != month || d.day != day) {
      throw FormatException('Not a calendar day', '$year-$month-$day');
    }
    return Day._of(d);
  }

  factory Day._of(DateTime d) => Day._(
    '${'${d.year}'.padLeft(4, '0')}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}',
  );

  static final _pattern = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$');

  /// Accepts `2026-01-31` and `2026/1/31`.
  static Day? tryParse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    try {
      return Day(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    } on FormatException {
      return null;
    }
  }

  static Day parse(String text) =>
      tryParse(text) ?? (throw FormatException('Not a calendar day', text));

  /// Midnight in UTC.
  DateTime get start => DateTime.utc(
    int.parse(iso.substring(0, 4)),
    int.parse(iso.substring(5, 7)),
    int.parse(iso.substring(8)),
  );

  Day addDays(int n) => Day._of(start.add(Duration(days: n)));
}
