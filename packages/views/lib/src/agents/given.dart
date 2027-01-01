import 'dart:convert';

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../overview/held.dart' show inCents;
import '../shared/money.dart';

/// What an agent gets, before it is written down.
class Given {
  Given(Object json, this.what, {this.entryIds = const [], this.batchId}) : text = jsonEncode(json);

  /// [text] as it is.
  const Given.text(this.text, this.what) : entryIds = const [], batchId = null;
  final String text;

  /// Which data it is and how much of it, for the record.
  final String what;
  final List<String> entryIds;
  final String? batchId;
}

/// `{"amount": "-1234.50", "currency": "SGD"}`, with every digit. Units of an investment have the name
/// that a person gave it.
Map<String, Object?> amountJson(LedgerNow now, Decimal amount, String unit) {
  final money = now.names.amount(amount, unit);
  return money.isMoney
      ? {'amount': digits(money), 'currency': unit}
      : {'units': '${amount.trimmed}', 'of': money.called ?? unit};
}

/// Those of several currencies.
List<Map<String, Object?>> amountsJson(LedgerNow now, Map<String, Decimal> totals) => [
  for (final MapEntry(key: unit, value: amount) in totals.entries) amountJson(now, amount, unit),
];

/// `-1234.50`, as programs read it.
String digits(Money money) {
  final trimmed = money.amount.trimmed;
  final least = money.isMoney && hasCents(money.currency) ? 2 : 0;
  return '${trimmed.scale < least ? trimmed.withScale(least) : trimmed}';
}

/// An amount that was worked out, with no more digits than people pay in.
String centsOf(Decimal amount, String currency) => digits(inCents(amount, currency));

/// [text] with no more than [most] characters.
String cut(String text, int most) {
  if (text.length <= most) return text;
  final end = most - 1;
  // Half of an emoji is no text.
  final isSplit = (text.codeUnitAt(end - 1) & 0xfc00) == 0xd800;
  return '${text.substring(0, isSplit ? end - 1 : end)}…';
}
