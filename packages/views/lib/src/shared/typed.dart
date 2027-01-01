import 'package:ledger/ledger.dart';

import 'days.dart';

/// An amount as a person writes it in a field, such as `1,234.50` or `S\$1,234.50`. Throws a
/// [FormatException] that says how to write it.
Decimal amountFrom(String text) {
  final digits = text.replaceAll(RegExp(r'[^\d.,\-−]'), '').replaceAll('−', '-');
  if (_number.hasMatch(digits)) return Decimal.parse(digits.replaceAll(',', ''));
  throw const FormatException('Write the amount like 1,234.50.');
}

/// A day as a person writes it in a field, such as `3 Dec 2029`, `2029-12-03` or `3/12/2029`. Throws
/// a [FormatException] that says how to write it.
Day dayFrom(String text) {
  final trimmed = text.trim();
  if (Day.tryParse(trimmed) case final day?) return day;
  if (_written.firstMatch(trimmed.toLowerCase()) case final match?) {
    final [day, month, year] = [for (var i = 1; i < 4; i++) match[i]!];
    final number =
        int.tryParse(month) ??
        [for (var m = 1; m <= 12; m++) Month(2000, m).name.toLowerCase()]
                .indexWhere((name) => name.startsWith(month)) +
            1;
    if (Day.tryParse('$year-$number-$day') case final day?) return day;
  }
  throw const FormatException('Write the day like 3 Dec 2029.');
}

final _number = RegExp(r'^-?(\d{1,3}(,\d{3})+|\d+)(\.\d+)?$');
final _written = RegExp(r'^(\d{1,2})[ /.-]+([a-z]{3,}|\d{1,2})[ /.-]+(\d{4})$');
