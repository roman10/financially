import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../overview/held.dart';
import '../shared/names.dart';
import 'flows.dart';

/// How the cash of a business went from the end of one month to the end of the next, part by part.
///
/// Like a [WorthChange] it has to close. What isn't cash is taken off by what was moved into it or out
/// of it, so what shares or a loan in another currency became worth is in none of this.
class CashChange {
  const CashChange({
    required this.from,
    required this.to,
    required this.cameIn,
    required this.wentOut,
    required this.putIn,
    required this.paidOut,
    required this.lent,
    required this.borrowed,
    required this.invested,
    required this.rates,
    required this.others,
    required this.mostRest,
  });

  /// For the month at [index] of [Wealth.months], where [worth] is how everything changed in it.
  factory CashChange.at(
    LedgerNow now,
    Wealth wealth,
    int index,
    WorthChange worth, {
    required bool Function(PileKey) isCash,
  }) {
    final flows = Flows.of(now, wealth.belongings.whose), month = wealth.months[index];
    final before = worthsOf(wealth, index - 1), after = worthsOf(wealth, index);
    var from = Decimal.zero, to = Decimal.zero, rates = flows.exchangedIn(month);
    var lent = Decimal.zero, borrowed = Decimal.zero;
    // What went to the CPF or was paid from there is in no cash.
    var invested = worth.cpf;
    for (final key in {...before.keys, ...after.keys}) {
      final was = before[key] ?? Decimal.zero, then = after[key] ?? Decimal.zero;
      final moved = key.$2 == now.mainCurrency ? then - was : flows.movedIn(key, month);
      if (isCash(key)) {
        from += was;
        to += then;
        rates += then - was - moved;
      } else if (key.$1 == loanFromOwner) {
        lent -= moved;
      } else if (key.$1.startsWith('Liabilities:')) {
        borrowed -= moved;
      } else {
        invested -= moved;
      }
    }
    return CashChange(
      from: from,
      to: to,
      cameIn: worth.cameIn,
      wentOut: worth.wentOut,
      putIn: flows.ofOwner(putInByOwner, month),
      paidOut: flows.ofOwner(paidToOwner, month),
      lent: lent,
      borrowed: borrowed,
      invested: invested,
      rates: rates,
      others: {
        for (final MapEntry(key: why, value: amount) in worth.others.entries)
          if (why != OtherChange.owner) why: amount,
      },
      mostRest: worth.mostRest,
    );
  }

  /// Several in a row as one.
  factory CashChange.over(List<CashChange> parts) {
    Decimal sum(Decimal Function(CashChange) of) =>
        parts.fold(Decimal.zero, (sum, part) => sum + of(part));
    return CashChange(
      from: parts.first.from,
      to: parts.last.to,
      cameIn: sum((part) => part.cameIn),
      wentOut: sum((part) => part.wentOut),
      putIn: sum((part) => part.putIn),
      paidOut: sum((part) => part.paidOut),
      lent: sum((part) => part.lent),
      borrowed: sum((part) => part.borrowed),
      invested: sum((part) => part.invested),
      rates: sum((part) => part.rates),
      others: {
        for (final why in OtherChange.values)
          if (sum((part) => part.others[why] ?? Decimal.zero) case final all when !all.isZero)
            why: all,
      },
      mostRest: sum((part) => part.mostRest),
    );
  }

  /// The cash at the end of the month before, and of this one.
  final Decimal from, to;

  /// The income and costs of the business, however they were paid. What isn't paid from cash is in
  /// [lent] or [borrowed] too.
  final Decimal cameIn, wentOut;

  /// What the owner put in for good, what they were paid, which is below zero, and how much more is
  /// owed to them.
  final Decimal putIn, paidOut, lent;

  /// How much more is owed to others, on cards and for loans.
  final Decimal borrowed;

  /// What came from selling investments and other things. Below zero for what was paid for them.
  final Decimal invested;

  /// What exchange rates did to the cash.
  final Decimal rates;
  final Map<OtherChange, Decimal> others;

  /// How much [rest] can be from rounding alone.
  final Decimal mostRest;

  Decimal get change => to - from;
  Decimal get byBusiness => cameIn - wentOut;
  Decimal get byOwner => putIn + paidOut + lent;

  /// All that is neither the business nor the owner, with what can't be explained.
  Decimal get byOthers => change - byBusiness - byOwner;

  /// What nothing here explains, which is a mistake of the app if it isn't [isClosed].
  Decimal get rest =>
      others.values.fold(byOthers - borrowed - invested - rates, (left, amount) => left - amount);
  bool get isClosed => rest.abs() <= mostRest;
}
