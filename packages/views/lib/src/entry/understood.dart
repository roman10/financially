import 'package:ledger/ledger.dart';

import '../review/seen.dart';
import '../shared/days.dart';
import '../shared/money.dart';

/// What a line that a person types was understood as.
class Understood {
  const Understood(this.line, this.text, [this.entry]);
  final String line;

  /// The same in full sentences, or what the line still needs.
  final String text;

  /// Null if it needs something.
  final NewEntry? entry;
}

/// `today`, `yesterday` or `on 3 Mar`
String whenOf(Day day, Day today) => switch (today.start.difference(day.start).inDays) {
  0 => 'today',
  1 => 'yesterday',
  _ => 'on ${day.near(today)}',
};

/// Something that a person paid or got, before it is in the ledger.
class NewEntry {
  const NewEntry({
    required this.title,
    required this.day,
    required this.money,
    required this.account,
    required this.purpose,
    required this.isOut,
    this.shares,
  });
  final String title;
  final Day day;

  /// Above zero.
  final Money money;

  /// Their own account that it left, or reached if it isn't [isOut].
  final Purpose account;

  /// Null if the line doesn't tell. Then it is asked with the other questions.
  final Purpose? purpose;
  final bool isOut;

  /// What reached [account] instead of [money], which is then what they cost in all. Or what left it
  /// if they were sold, and then [purpose] is the account that got the money.
  final Shares? shares;

  /// `Kopi, S$4.50` or `10 ACME`
  String get what => shares?.text ?? '$title, $money';
}

/// Units of an investment, and what one of them cost or was sold for.
class Shares {
  const Shares(this.number, this.code, {required this.price});
  final Decimal number;
  final String code;
  final Money price;

  /// `10 ACME`, also for a code that looks like a currency's.
  String get text => textOf(number, code);
  static String textOf(Decimal number, String code) => '${Money(number, '').number}\u00a0$code';
}

/// The one of [all] that is called [name], or starts with it if that is more than a few letters.
Purpose? purposeNamed(String name, List<Purpose> all) {
  final wanted = name.toLowerCase();
  return all.where((purpose) => purpose.name.toLowerCase() == wanted).firstOrNull ??
      all.where((p) => wanted.length > 3 && p.name.toLowerCase().startsWith(wanted)).singleOrNull;
}
