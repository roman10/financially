import 'dart:math';

import 'package:ledger/ledger.dart';

import 'gains.dart';
import 'prices.dart';

/// What money brought for the time that it was invested, which is the rate that a savings account
/// would have had to pay for the same: what bankers call XIRR.
///
/// What was paid later counts for less time. Dividends and fees are in it, as they are in
/// [Gains.afterFees].
class Return {
  const Return._(this.rate, this.days);

  /// Of [some] investments together, all in one currency, if what is left was sold on [on]. Null if
  /// nobody can tell, if nothing was paid for them, or if they weren't there for a day.
  static Return? of(Iterable<Gains> some, Prices prices, {required Day on}) {
    final flows = <Day, Decimal>{};
    void add(Day day, Decimal amount) => flows[day] = (flows[day] ?? Decimal.zero) + amount;
    // The ledger can have more after [on].
    var worthAll = Decimal.zero, last = on, lastDealing = Day(1, 1, 1);
    var isHeld = false;
    for (final gains in some) {
      final Gains(:positions, :currency, :worth, :afterFees) = gains;
      if (worth == null || afterFees == null) return null;
      for (final Position(:dealings, :dividends) in positions) {
        for (final Dealing(:entry, :units, :gain, :cost, :paidBefore, :fees) in dealings) {
          if (entry.day.compareTo(lastDealing) > 0) lastDealing = entry.day;
          // What units brought that left, or below zero what was paid for those that came.
          var now = (gain ?? Decimal.zero) - cost;
          paidBefore.forEach((day, amount) {
            final before = units.isNegative ? amount : -amount;
            add(day, before);
            now -= before;
          });
          for (final MapEntry(key: paidIn, value: fee) in fees.entries) {
            now -= prices.worthIn(currency, fee, paidIn, on: entry.day)!;
          }
          add(entry.day, now);
        }
        for (final Dividend(:entry, :amount, currency: paidIn) in dividends) {
          add(entry.day, prices.worthIn(currency, amount, paidIn, on: entry.day)!);
        }
      }
      worthAll += worth;
      if (!gains.units.isZero) isHeld = true;
    }
    if (lastDealing.compareTo(on) > 0) last = lastDealing;
    add(last, worthAll);
    // One third of a cost isn't exact, so units that became others can leave a trace.
    flows.removeWhere((_, amount) => amount.abs() < _halfCent);
    if (!flows.values.any((amount) => amount.isNegative)) return null;
    final days = flows.keys.toList()..sort((a, b) => a.compareTo(b));
    int since(Day day) => day.start.difference(days.first.start).inDays;
    final toLastMoney = since(days.last);
    // What is lost brings no money on the day that it goes, but it was there until then.
    final toEnd = max(toLastMoney, since(isHeld ? last : lastDealing));
    if (toEnd < 1) return null;
    if (!flows.values.any((amount) => amount.sign > 0)) return Return._(-1, toEnd);
    if (toLastMoney < 1) return null;
    final growth = _growth([
      for (final day in days) (since(day) / toLastMoney, double.parse('${flows[day]}')),
    ]);
    if (growth == null) return null;
    final all = growth.isNegative ? toEnd : toLastMoney;
    return Return._(exp(growth * min(all, 365) / toLastMoney) - 1, all);
  }

  /// 0.05 for five percent. It is for each year if [isYearly], or else for all [days].
  final double rate;

  /// How long it was from the first money to the last.
  final int days;

  /// What came of a few weeks says nothing about a year.
  bool get isYearly => days >= 365;

  static final _halfCent = Decimal.parse('0.005');

  /// How much money grew over the whole time, as the exponent of e, so that all [flows] are worth
  /// nothing together. Each has its time from 0 to 1. Null if not exactly one rate does that.
  static double? _growth(List<(double, double)> flows) {
    double sum(double growth) =>
        flows.fold(0, (sum, flow) => sum + flow.$2 * exp(-growth * flow.$1));
    double? found;
    var before = sum(-_most);
    for (var i = 1; i <= _steps; i++) {
      final to = _most * (2 * i / _steps - 1), after = sum(to);
      if (before.isNegative == after.isNegative) continue;
      if (found != null) return null;
      var low = to - 2 * _most / _steps, high = to;
      for (var j = 0; j < 50; j++) {
        final middle = (low + high) / 2;
        sum(middle).isNegative == before.isNegative ? low = middle : high = middle;
      }
      found = (low + high) / 2;
      before = after;
    }
    return found;
  }

  /// From next to nothing to many million times as much.
  static const _most = 20.0, _steps = 400;
}
