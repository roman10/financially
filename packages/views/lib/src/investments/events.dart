import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/typed.dart';

/// Records something that happened to an investment and isn't a trade.
abstract class _RecordEvent extends LedgerChange<Message> {
  const _RecordEvent(this.code, {required this.day, required this.today});
  final String code;

  /// As the person writes it. See [dayFrom].
  final String day;
  final Day today;

  InvestmentEvent _event(LedgerNow now, Day on);

  /// What there is to say once [event] is in the ledger.
  String _said(LedgerNow now, covariant InvestmentEvent event, String name);

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final on = dayFrom(day);
    if (on.compareTo(today) > 0) throw FormatException('${on.full} hasn’t come yet.');
    final event = _event(now, on), said = _said(now, event, now.prices.assets[code].name ?? code);
    try {
      final batch = now.ledger.record(said, event);
      return Message(batch == null ? 'That is in the ledger already' : said, undo: batch?.id);
    } on ArgumentError catch (why) {
      throw ArgumentError(plainReason(now, '${why.message}', event));
    }
  }

  static Decimal _above(String text, String what) {
    final number = amountFrom(text);
    return number.sign > 0 ? number : throw FormatException('Type $what above zero.');
  }
}

/// Says that a share was split, or that several became one.
class RecordSplit extends _RecordEvent {
  const RecordSplit(
    super.code, {
    required this.units,
    required this.before,
    required super.day,
    required super.today,
  });

  /// There are so many [units] for every so many [before], as the person writes them.
  final String units, before;

  @override
  Split _event(LedgerNow now, Day on) {
    final units = _RecordEvent._above(this.units, 'how many there are now,');
    final before = _RecordEvent._above(this.before, 'how many there were,');
    if (units == before) {
      throw const FormatException('Type how many there are now for so many before.');
    }
    return Split(code, on, now: units, before: before);
  }

  @override
  String _said(LedgerNow now, Split event, String name) =>
      '$name split, ${event.now.trimmed} for ${event.before.trimmed}';
}

/// Says that units went to another account, such as to another broker.
class RecordMove extends _RecordEvent {
  const RecordMove(
    super.code, {
    required this.units,
    required this.from,
    required this.to,
    required super.day,
    required super.today,
  });

  /// As the person writes them. See [amountFrom].
  final String units;

  /// Accounts.
  final String from, to;

  @override
  UnitsMoved _event(LedgerNow now, Day on) =>
      UnitsMoved(code, on, _RecordEvent._above(units, 'a number'), from: from, to: to);

  @override
  String _said(LedgerNow now, UnitsMoved event, String name) =>
      '${Money(event.units, code, called: name).text} moved to ${now.names.of(to)}';
}

/// Says that a company became a part of another, for shares of that and perhaps money.
class RecordMerger extends _RecordEvent {
  const RecordMerger(
    super.code, {
    required this.into,
    required this.units,
    required this.before,
    required this.currency,
    this.cash = '',
    this.price = '',
    this.to,
    required super.day,
    required super.today,
  });

  /// The code or the name of the other one, as the person writes it.
  final String into;

  /// There are so many [units] of it for every so many [before].
  final String units, before;

  /// The money that came for everything, and what one new share was worth. Empty if none came.
  final String cash, price;

  /// Of [cash] and [price].
  final String currency;

  /// The account that got the money.
  final String? to;

  @override
  Merger _event(LedgerNow now, Day on) {
    if (units.trim().isEmpty && cash.trim().isNotEmpty) {
      throw const FormatException('If only money came, add that as a sale with “New entry”.');
    }
    if (cash.trim().isEmpty && (price.trim().isNotEmpty || to != null)) {
      throw const FormatException('Type how much money came, or leave out its account and price.');
    }
    return Merger(
      code,
      on,
      into: _codeFrom(now, into),
      now: _RecordEvent._above(units, 'how many new shares came,'),
      before: _RecordEvent._above(before, 'for how many old ones,'),
      cash: cash.trim().isEmpty
          ? null
          : MergerCash(
              AmountValue(_RecordEvent._above(cash, 'how much money came,'), currency),
              to: to ?? (throw const FormatException('Choose the account that got the money.')),
              newPrice: _RecordEvent._above(price, 'what one new share was worth,'),
            ),
    );
  }

  @override
  String _said(LedgerNow now, Merger event, String name) =>
      '$name became ${_nameOf(now, event.into)}';
}

/// Says that a company gave shares of another, or rights to buy more.
class RecordSpinOff extends _RecordEvent {
  const RecordSpinOff(
    super.code, {
    required this.into,
    required this.units,
    required this.before,
    required this.percent,
    required super.day,
    required super.today,
  });

  /// As in [RecordMerger].
  final String into, units, before;

  /// How much of the cost of the old ones goes to the new ones, as the person writes it.
  final String percent;

  @override
  SpinOff _event(LedgerNow now, Day on) => SpinOff(
    code,
    on,
    into: _codeFrom(now, into),
    now: _RecordEvent._above(units, 'how many new ones came,'),
    before: _RecordEvent._above(before, 'for how many old ones,'),
    costPart: amountFrom(percent) * Decimal.parse('0.01'),
  );

  @override
  String _said(LedgerNow now, SpinOff event, String name) =>
      '$name gave ${_nameOf(now, event.into)}';
}

/// Says that shares were bought with rights.
class RecordRightsUsed extends _RecordEvent {
  const RecordRightsUsed(
    super.code, {
    required this.units,
    required this.into,
    required this.got,
    required this.paid,
    required this.currency,
    required this.account,
    required this.from,
    required super.day,
    required super.today,
  });

  /// How many rights were used, how many shares of what came for them, and what was paid for all.
  final String units, into, got, paid;

  /// Of [paid].
  final String currency;

  /// Where the rights are, and the account that paid.
  final String account, from;

  @override
  RightsUsed _event(LedgerNow now, Day on) => RightsUsed(
    code,
    on,
    _RecordEvent._above(units, 'how many you used,'),
    account: account,
    into: _codeFrom(now, into),
    got: _RecordEvent._above(got, 'how many shares came,'),
    paid: AmountValue(_RecordEvent._above(paid, 'what you paid,'), currency),
    from: from,
  );

  @override
  String _said(LedgerNow now, RightsUsed event, String name) =>
      '${Money(event.got, event.into, called: _nameOf(now, event.into)).text} bought with $name';
}

/// Says that units are gone and nothing came for them.
class RecordExpiry extends _RecordEvent {
  const RecordExpiry(
    super.code, {
    required this.units,
    required this.account,
    required super.day,
    required super.today,
  });

  /// As the person writes them.
  final String units;
  final String account;

  @override
  UnitsExpired _event(LedgerNow now, Day on) =>
      UnitsExpired(code, on, _RecordEvent._above(units, 'a number'), account: account);

  @override
  String _said(LedgerNow now, UnitsExpired event, String name) =>
      '${Money(event.units, code, called: name).text} gone';
}

String _nameOf(LedgerNow now, String code) => now.prices.assets[code].name ?? code;

/// The code of an investment that a person writes with its code or its name.
String _codeFrom(LedgerNow now, String text) {
  final said = text.trim().toLowerCase();
  if (said.isEmpty) throw const FormatException('Type the code of the new one, like ACME.');
  final named = now.prices.assets.names.entries.where((one) => one.value.toLowerCase() == said);
  return named.length == 1 ? named.single.key : said.toUpperCase();
}

/// Takes away something recorded that doesn't fit what the ledger holds.
class ForgetEvent extends LedgerChange<Message> {
  const ForgetEvent(this.id);
  final String id;

  @override
  Message make(LedgerNow now, void Function(Object) tell) => Message(
    'Removed',
    undo: now.ledger.delete('Removed what didn’t fit an investment', [id])?.id,
  );
}

/// What the ledger says about [event], with the names that a person knows.
String plainReason(LedgerNow now, String why, InvestmentEvent event) {
  final commodity = event.commodity;
  final plain = {
    if (event
        case UnitsMoved(from: final account) ||
            RightsUsed(:final account) ||
            UnitsExpired(:final account))
      account: now.names.of(account),
    for (final code in {commodity, if (event is CompanyEvent) ...event.about})
      code: _nameOf(now, code),
    // Also of another event that it names.
    for (final Match(:group) in _isoDay.allMatches(why)) group(0)!: Day.parse(group(0)!).full,
  };
  // All at once and only as whole words, because a code can be a letter that other words have too.
  final said = RegExp(
    '(?<![\\p{L}\\p{N}:-])(?:${plain.keys.map(RegExp.escape).join('|')})(?![\\p{L}\\p{N}:-])',
    unicode: true,
  );
  return why.replaceAllMapped(said, (match) => plain[match[0]]!);
}

final _isoDay = RegExp(r'\b\d{4}-\d\d-\d\d\b');
