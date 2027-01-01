import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/held.dart';
import '../prices/prices.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../transactions/sides.dart' show dealtIn;
import 'events.dart';

/// What was gained, before tax. What nobody can tell is null.
class GainShown {
  const GainShown({
    required this.onHeld,
    required this.onSold,
    required this.dividends,
    required this.fees,
    required this.afterFees,
  });

  /// On what is still there, and by selling the rest. Both are before [fees].
  final Money? onHeld, onSold;

  /// What investments paid while they were there.
  final Money? dividends;

  /// What trades cost, below zero.
  final Money? fees;

  /// All of it together.
  final Money? afterFees;
}

/// How much came of the money for the time that it was invested.
class ReturnShown {
  const ReturnShown._(this.label, this.text, {required this.isGain});
  static ReturnShown? of(Return? one) => switch (one) {
    null => null,
    Return(:final rate, :final days, :final isYearly) => ReturnShown._(
      switch (days) {
        _ when isYearly => 'Return a year',
        1 => 'Return in a day',
        _ => 'Return in $days days',
      },
      percent(rate),
      isGain: percent(rate).startsWith('+'),
    ),
  };

  /// `Return a year`, or `Return in 45 days` if a year would say too much.
  final String label;

  /// `+8.4%`
  final String text;
  final bool isGain;
}

/// Something that happened to an investment, such as `Sold 500 for S$545.00`.
class DealingShown {
  const DealingShown(this.day, this.text, this.gain, this.opens);
  final Day day;
  final String text;

  /// Null if nothing was sold, or nobody can tell.
  final Money? gain;

  /// The transaction.
  final Place opens;
}

/// An account that can hold units, with what a person calls it.
typedef HoldingAccount = ({String account, String name});

/// Something that a person recorded and that isn't counted, because it doesn't fit any more.
typedef EventLeftOut = ({String id, String text, String why});

/// An investment that a person has or had, in all accounts together.
class InvestmentShown {
  const InvestmentShown({
    required this.code,
    required this.name,
    required this.units,
    required this.cost,
    required this.averageCost,
    required this.worth,
    required this.price,
    required this.priceDay,
    required this.isPaidPrice,
    required this.isOldPrice,
    required this.gain,
    required this.returned,
    required this.wasShort,
    required this.hasOldUnits,
    required this.dealings,
    required this.accounts,
  });
  final String code, name;

  /// How many are left. Zero if all were sold.
  final Decimal units;

  /// What those that are left had cost.
  final Money cost;

  /// What one of those had cost. Null if none are left.
  final Money? averageCost;

  /// What those that are left are worth. Null if no price is known.
  final Money? worth;

  /// Of one.
  final Money? price;
  final Day? priceDay;

  /// Whether [price] is only what somebody paid, and whether it is too old to say much.
  final bool isPaidPrice, isOldPrice;
  final GainShown gain;

  /// Null if nobody can tell, or if it is only from today.
  final ReturnShown? returned;

  /// Whether more was sold than had come in, which the app can't work out gains for.
  final bool wasShort;

  /// Whether some units are from before a share split, so that nothing here is right.
  final bool hasOldUnits;

  /// The newest first.
  final List<DealingShown> dealings;

  /// Where those that are left are.
  final List<HoldingAccount> accounts;

  bool get isHeld => !units.isZero;
}

/// All investments in one currency together.
class InvestmentTotal {
  const InvestmentTotal(this.currency, this.gain, this.returned, this.without);
  final String currency;
  final GainShown gain;
  final ReturnShown? returned;

  /// The names of those that aren't in it, because something about them isn't known.
  final List<String> without;
}

class InvestmentsShown {
  const InvestmentsShown({
    required this.held,
    required this.sold,
    required this.totals,
    required this.withoutCost,
    required this.dividendsApart,
    required this.accounts,
    required this.leftOut,
  });

  /// What is worth the most first.
  final List<InvestmentShown> held;

  /// Those of which nothing is left, with the last to go first.
  final List<InvestmentShown> sold;

  /// Amounts in different currencies aren't added up, because what changed with the rate between
  /// them would look like a gain.
  final List<InvestmentTotal> totals;

  /// The names of shares and the like that the ledger has no cost of, or not of all of them.
  final List<String> withoutCost;

  /// Dividends that don't say which investment paid them, in each currency.
  final List<Money> dividendsApart;

  /// Everywhere that units can move to.
  final List<HoldingAccount> accounts;

  /// What was recorded about investments and isn't counted.
  final List<EventLeftOut> leftOut;

  bool get isEmpty => held.isEmpty && sold.isEmpty && withoutCost.isEmpty && leftOut.isEmpty;
}

class InvestmentsQuery extends LedgerQuery<InvestmentsShown> {
  const InvestmentsQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  @override
  InvestmentsShown answer(LedgerNow now) {
    final groups = <(String, String), List<Position>>{};
    final Investments(:positions, :dividendsApart) = Investments.of(
      now.ledger.book,
      on: today,
      names: now.prices.assets.names,
    );
    for (final position in positions) {
      (groups[(position.commodity, position.currency)] ??= []).add(position);
    }
    final oldUnits = {
      for (final BankAccountState(:name, :hasOldUnits) in now.ledger.bankAccounts)
        if (hasOldUnits) name,
    };
    final gains = [
      for (final positions in groups.values) Gains.of(positions, now.prices, on: today),
    ];
    final all = [for (final one in gains) _shown(now, one, oldUnits)];
    int byWorth(InvestmentShown a, InvestmentShown b) {
      final (one, other) = (_worthIn(now, a), _worthIn(now, b));
      return one == other ? a.name.compareTo(b.name) : other.compareTo(one);
    }

    return InvestmentsShown(
      held: all.where((one) => one.isHeld).toList()..sort(byWorth),
      sold: all.where((one) => !one.isHeld).toList()
        ..sort((a, b) => b.dealings.first.day.compareTo(a.dealings.first.day)),
      totals: _totals(now, gains, all),
      withoutCost: _withoutCost(now, all),
      dividendsApart: [
        for (final MapEntry(key: currency, value: sum) in _sumsOf(dividendsApart).entries)
          inCents(sum, currency),
      ],
      accounts: [
        for (final account in ownAccounts(now.ledger))
          if (account.startsWith('Assets:') && account != cashAccount)
            (account: account, name: now.names.of(account)),
      ],
      leftOut: [
        for (final (:id, :event, :why) in now.ledger.eventsLeftOut)
          (
            id: id,
            text: '${event.day.full}: ${_said(now, event)}',
            why: plainReason(now, why, event),
          ),
      ],
    );
  }

  static String _said(LedgerNow now, InvestmentEvent event) {
    final name = now.prices.assets[event.commodity].name ?? event.commodity;
    return switch (event) {
      Split(now: final units, :final before) =>
        '${_number(units)} $name for every ${_number(before)}',
      UnitsMoved(:final units, :final from, :final to) =>
        '${_number(units)} $name from ${now.names.of(from)} to ${now.names.of(to)}',
      _ => event.narration,
    };
  }

  static Map<String, Decimal> _sumsOf(List<Dividend> dividends) {
    final sums = <String, Decimal>{};
    for (final Dividend(:currency, :amount) in dividends) {
      sums[currency] = (sums[currency] ?? Decimal.zero) + amount;
    }
    return sums..removeWhere((_, sum) => sum.isZero);
  }

  /// In the main currency, to compare them.
  Decimal _worthIn(LedgerNow now, InvestmentShown one) {
    final Money(:amount, :currency) = one.worth ?? one.cost;
    final rate = now.prices.of(currency, currency: now.mainCurrency, on: today);
    return rate == null ? Decimal.zero : amount * rate.number;
  }

  InvestmentShown _shown(LedgerNow now, Gains gains, Set<String> oldUnits) {
    final Gains(:positions, :currency, :quote) = gains;
    final code = positions.first.commodity;
    Money? money(Decimal? amount) => amount == null ? null : inCents(amount, currency);
    return InvestmentShown(
      code: code,
      name: now.prices.assets[code].name ?? code,
      units: gains.units,
      cost: money(gains.cost)!,
      averageCost: switch (gains.averageCost) {
        final each? => Money(each, currency),
        null => null,
      },
      worth: money(gains.worth),
      price: quote == null ? null : Money(quote.number, currency),
      priceDay: quote?.day,
      isPaidPrice: quote?.steps.firstOrNull?.origin == PriceOrigin.trade,
      isOldPrice: quote?.isOld ?? false,
      gain: GainShown(
        onHeld: money(gains.onHeld),
        onSold: money(gains.onSold),
        dividends: money(gains.dividends),
        fees: money(gains.fees)?.negated,
        afterFees: money(gains.afterFees),
      ),
      returned: ReturnShown.of(Return.of([gains], now.prices, on: today)),
      wasShort: positions.any((position) => position.wasShort),
      hasOldUnits: positions.any((position) => oldUnits.contains(position.account)),
      dealings: _dealings(now, positions),
      accounts: [
        for (final Position(:account, :units) in positions)
          if (units.sign > 0) (account: account, name: now.names.of(account)),
      ],
    );
  }

  List<DealingShown> _dealings(LedgerNow now, List<Position> positions) {
    // One transaction can be about several accounts.
    final byEntry = <Entry, List<Dealing>>{}, paid = <Entry, List<Dividend>>{};
    for (final Position(:dealings, :dividends) in positions) {
      for (final dividend in dividends) {
        (paid[dividend.entry] ??= []).add(dividend);
      }
      for (final dealing in dealings) {
        (byEntry[dealing.entry] ??= []).add(dealing);
      }
    }
    final entries = {...byEntry.keys, ...paid.keys}.toList()..sort((a, b) => Entry.compare(b, a));
    return [
      for (final entry in entries)
        ...switch (byEntry[entry] ?? const <Dealing>[]) {
          [] => [
            for (final Dividend(:amount, :currency) in paid[entry]!)
              _line(entry, 'Dividend of ${inCents(amount, currency).text}'),
          ],
          final dealings when _tellsItself.contains(eventIn(entry)) => [
            _line(entry, _toldBy(entry as Transaction), _gainOfAll(dealings)),
          ],
          final dealings when dealings.every((one) => one.kind == DealingKind.moved) => [
            _line(entry, _moved(now, dealings)),
          ],
          final dealings => [
            for (final dealing in dealings)
              if (dealing.kind != DealingKind.moved)
                _line(
                  entry,
                  '${_text(dealing)}${paid.containsKey(entry) ? ', as a dividend' : ''}',
                  _gainOf(dealing),
                ),
          ],
        },
    ];
  }

  static DealingShown _line(Entry entry, String text, [Money? gain]) =>
      DealingShown(entry.day, text, gain, TransactionsPlace(entryId: entry.id));

  /// The events that no dealing says enough about, because units became others or nothing.
  static const _tellsItself = {Merger.kind, SpinOff.kind, RightsUsed.kind, UnitsExpired.kind};

  /// A person can have taken the text away.
  static String _toldBy(Transaction entry) => switch (entry.narration) {
    final text? when text.isNotEmpty => hideAmountsIn(text),
    _ => dealtIn(entry),
  };

  /// Null if nothing was gained or lost.
  static Money? _gainOfAll(List<Dealing> dealings) {
    final gains = [for (final Dealing(:gain) in dealings) ?gain];
    final sum = inCents(
      gains.fold(Decimal.zero, (sum, gain) => sum + gain),
      dealings.first.currency,
    );
    return sum.amount.isZero ? null : sum;
  }

  static Money? _gainOf(Dealing dealing) => switch (dealing) {
    Dealing(:final gain?, :final currency) => inCents(gain, currency),
    _ => null,
  };

  static String _text(Dealing dealing) {
    final Dealing(:units, :cost, :gain, :currency) = dealing;
    final number = _number(units);
    String money(Decimal amount) => inCents(amount, currency).text;
    return switch (dealing.kind) {
      DealingKind.bought => 'Bought $number for ${money(cost)}',
      DealingKind.received => 'Got $number, worth ${money(cost)}',
      DealingKind.sold => gain == null ? 'Sold $number' : 'Sold $number for ${money(gain - cost)}',
      DealingKind.given => '$number left without money',
      DealingKind.moved => '$number moved',
    };
  }

  /// From one account to another, or a split.
  static String _moved(LedgerNow now, List<Dealing> dealings) {
    Decimal sum(Iterable<Dealing> some) =>
        some.fold(Decimal.zero, (sum, dealing) => sum + dealing.units.abs());
    final left = dealings.where((one) => one.units.isNegative).toList();
    final came = dealings.where((one) => !one.units.isNegative).toList();
    final (before, after) = (sum(left), sum(came));
    // The others are told of where they are.
    if (came.isEmpty) return '${_number(before)} became another investment';
    if (left.isEmpty) return '${_number(after)} came for another investment';
    if (before != after) return '${_number(before)} became ${_number(after)}';
    String names(List<Dealing> some) =>
        {for (final Dealing(:account) in some) now.names.of(account)}.join(', ');
    return '${_number(after)} moved from ${names(left)} to ${names(came)}';
  }

  /// `1,234.5`
  static String _number(Decimal units) => Money(units.abs(), '', called: '').number;

  List<InvestmentTotal> _totals(LedgerNow now, List<Gains> gains, List<InvestmentShown> all) {
    final byCurrency = <String, List<InvestmentShown>>{};
    for (final one in all) {
      (byCurrency[one.cost.currency] ??= []).add(one);
    }
    return [
      for (final MapEntry(key: currency, value: some) in byCurrency.entries)
        if (some.where((one) => one.gain.afterFees != null).toList() case final known)
          InvestmentTotal(
            currency,
            GainShown(
              onHeld: sumOf([for (final one in known) one.gain.onHeld!], currency),
              onSold: sumOf([for (final one in known) one.gain.onSold!], currency),
              dividends: sumOf([for (final one in known) one.gain.dividends!], currency),
              fees: sumOf([for (final one in known) one.gain.fees!], currency),
              afterFees: sumOf([for (final one in known) one.gain.afterFees!], currency),
            ),
            ReturnShown.of(
              Return.of(
                gains.where((one) => one.currency == currency && one.afterFees != null),
                now.prices,
                on: today,
              ),
            ),
            [
              for (final one in some)
                if (one.gain.afterFees == null) one.name,
            ],
          ),
    ];
  }

  List<String> _withoutCost(LedgerNow now, List<InvestmentShown> all) {
    final withCost = <String, Decimal>{};
    for (final InvestmentShown(:code, :units) in all) {
      withCost[code] = (withCost[code] ?? Decimal.zero) + units;
    }
    return [
      for (final MapEntry(key: code, value: units) in unitsHeld(now, on: today).entries)
        if (now.prices.assets[code] case final asset
            when asset.kind.isTraded && units != (withCost[code] ?? Decimal.zero))
          asset.name ?? code,
    ];
  }
}
