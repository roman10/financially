import '../day.dart';
import '../decimal.dart';
import '../ids.dart';
import '../statement.dart';
import 'held.dart';
import 'bank_row.dart' show daysBetween;

/// How long after a trade a bank can move its money and list its units.
const mostDaysToSettle = 5;

/// Units that a bank lists in an account and that no trade brought there, such as those from a rights
/// issue or from a dividend in shares, or everything that was there before the oldest file.
class StatedArrival {
  StatedArrival(this.commodity, this.units, this.cost, this.paidBy, {required this.isFirst});
  final String commodity;
  final Decimal units;

  /// What was paid for them. Zero if they were free.
  final Decimal cost;

  /// The rows of the account with the money for them. Empty if none have it.
  final List<HeldRow> paidBy;

  /// Whether no earlier list says that they weren't there, so that they can have come at any time.
  final bool isFirst;
}

/// Compares what banks list in accounts with what is known to have come and gone.
///
/// Such a list can have names of the bank's own. Which investment one is follows from the trades: from a
/// row that pays for one and has the name in its text, or because just one of them cost as much.
class StatedUnits {
  /// [accountOf] says where the units of a trade are, by id, and [moneyOf] what the trade cost or
  /// brought in. [isOpen] is whether nobody has said yet what a row with money was for.
  StatedUnits(this._bank, {required this.accountOf, required this.moneyOf, required this.isOpen}) {
    lists =
        [
          for (final from in _bank.statements)
            if (from.statement.holdings case final holdings?)
              if (holdings.all.any((one) => one.cost != null)) from,
        ]..sort((a, b) {
          final byDay = _dayOf(a).compareTo(_dayOf(b));
          return byDay != 0 ? byDay : a.id.compareTo(b.id);
        });
    if (lists.isEmpty) return;
    for (final row in _bank.rows) {
      if (row.trade == null) continue;
      final money = moneyOf(row);
      if (money != null) (_trades[accountOf(row)] ??= []).add((row, money));
    }
    for (final trades in _trades.values) {
      trades.sort((a, b) {
        final byDay = a.$1.row.day.compareTo(b.$1.row.day);
        return byDay != 0 ? byDay : a.$1.entryId.compareTo(b.$1.entryId);
      });
    }
    for (final accountId in {for (final from in lists) from.accountId}) {
      _findNames(accountId);
    }
  }

  final BankFiles _bank;
  final String Function(HeldRow trade) accountOf;
  final Decimal? Function(HeldRow trade) moneyOf;
  final bool Function(HeldRow row) isOpen;

  /// The statements that say what an account holds and what that cost, by day.
  late final List<HeldStatement> lists;

  static Day _dayOf(HeldStatement from) => from.statement.holdings!.day;

  /// The trades with units in each account, by day.
  final _trades = <String, List<(HeldRow, Decimal money)>>{};

  // -------------------------------------------------------------------------
  // Names

  /// What the bank's own names stand for, by account.
  final _names = <(String accountId, String? ownCode), String>{};

  /// The names in each statement of which it isn't clear whether the ledger has the investment.
  final _unclear = <(String statementId, String ownCode)>{};

  /// Which investment [holding] is. Null if it can't be told whether the ledger has it already.
  String? commodityOf(HeldStatement from, StatedHolding holding) => switch (holding.ownCode) {
    null => holding.commodity,
    final code when _unclear.contains((from.id, code)) => null,
    final code => _names[(from.accountId, code)] ?? holding.commodity,
  };

  /// A bank adds up in its own way what several trades cost.
  static final _cents = Decimal.parse('0.05');

  void _findNames(String accountId) {
    final trades = _trades[accountId];
    if (trades == null) return;
    final found = <String, Set<String>>{};
    final all = lists.where((from) => from.accountId == accountId);
    final codes = {
      for (final from in all)
        for (final StatedHolding(:ownCode) in from.statement.holdings!.all) ?ownCode,
    };
    if (codes.isEmpty) return;
    final words = {
      for (final code in codes)
        code: RegExp('(?<![A-Za-z0-9])${RegExp.escape(code)}(?![A-Za-z0-9])', caseSensitive: false),
    };
    for (final row in _bank.rows) {
      if (row.row.trade != null || row.from.accountId != accountId) continue;
      final paidFor = {
        for (final (trade, money) in trades)
          if (_pays(row, trade, money)) trade.trade!.commodity,
      };
      if (paidFor.length != 1) continue;
      words.forEach((code, word) {
        if (word.hasMatch(row.row.text)) (found[code] ??= {}).add(paidFor.single);
      });
    }
    for (final from in all) {
      final held = <String, (Decimal units, Decimal paid)>{};
      for (final (trade, money) in trades) {
        if (trade.row.day.compareTo(_dayOf(from)) > 0) break;
        final Trade(:commodity, :quantity) = trade.trade!;
        final (units, paid) = held[commodity] ?? (Decimal.zero, Decimal.zero);
        held[commodity] = (units + quantity, paidAfter(units, paid, quantity, -money));
      }
      final fitting = <String, List<String>>{}, costing = <String, List<String>>{};
      for (final StatedHolding(:ownCode, :units, :cost) in from.statement.holdings!.all) {
        if (ownCode == null || cost == null || cost.sign <= 0) continue;
        held.forEach((commodity, there) {
          final (known, paid) = there;
          // Some can have come for free.
          if (known.sign <= 0 || known > units || (paid - cost).abs() > _cents) return;
          (fitting[ownCode] ??= []).add(commodity);
          (costing[commodity] ??= []).add(ownCode);
        });
      }
      fitting.forEach((code, commodities) {
        if (commodities.length == 1 && costing[commodities.single]!.length == 1) {
          (found[code] ??= {}).add(commodities.single);
        }
      });
    }
    final claims = <String, int>{};
    for (final commodity in found.values.expand((all) => all)) {
      claims[commodity] = (claims[commodity] ?? 0) + 1;
    }
    found.forEach((code, commodities) {
      if (commodities.length == 1 && claims[commodities.single] == 1) {
        _names[(accountId, code)] = commodities.single;
      }
    });
  }

  /// Whether the money in [row] can be what [trade] cost or brought in.
  bool _pays(HeldRow row, HeldRow trade, Decimal money) =>
      row.row.amount == money &&
      row.from.statement.currency == trade.from.statement.currency &&
      row.row.day.compareTo(trade.row.day) >= 0 &&
      daysBetween(row.row.day, trade.row.day) <= mostDaysToSettle;

  /// What was [paid] for the units that are left, by their average cost, after [change] more came for
  /// [cost] or left.
  static Decimal paidAfter(Decimal before, Decimal paid, Decimal change, Decimal cost) {
    if (!change.isNegative) return paid + cost;
    final after = before + change;
    return after.sign <= 0 ? Decimal.zero : paid * after / before;
  }

  // -------------------------------------------------------------------------
  // Units

  /// The rows with money for units in [arrivals].
  final paying = <String>{};

  /// The names that aren't clear in the latest list of an account, and the file that it is in.
  final unclear = <String, (HeldStatement, List<String> names)>{};

  final _before = <String, Day>{};

  /// What [from] lists that isn't there. [units] and [paid] have what is known of each investment in
  /// the account on that day, and [traded] when it was last bought or sold.
  ///
  /// Call it for all [lists] in their order.
  List<StatedArrival> arrivals(
    HeldStatement from, {
    required Map<String, Decimal> units,
    required Map<String, Decimal> paid,
    required Day? Function(String commodity) traded,
    required bool Function(String commodity) isRefused,
  }) {
    final HeldStatement(:accountId, statement: Statement(:holdings!)) = from;
    final StatedHoldings(:day, :all) = holdings;
    _findUnclear(from, units);
    final before = _before[accountId], arrived = <StatedArrival>[];
    _before[accountId] = day;
    for (final holding in all) {
      final cost = holding.cost, commodity = commodityOf(from, holding);
      if (cost == null || commodity == null || holding.units.sign <= 0) continue;
      // Banks list units when a trade is settled, so the next list is the one to compare with.
      final last = traded(commodity);
      if (last != null && daysBetween(last, day) <= mostDaysToSettle) continue;
      final more = holding.units - (units[commodity] ?? Decimal.zero);
      if (more.isNegative) continue;
      final rest = cost - (paid[commodity] ?? Decimal.zero);
      paid[commodity] = cost;
      if (more.isZero) continue;
      final price = rest <= _cents ? Decimal.zero : rest;
      final rows = price.isZero || isRefused(commodity)
          ? const <HeldRow>[]
          : _payingFor(price, from, before);
      paying.addAll(rows.map((row) => row.entryId));
      arrived.add(
        StatedArrival(
          commodity,
          more.trimmed,
          // The bank can round it.
          rows.isEmpty ? price : -_sum(rows),
          rows,
          isFirst: before == null,
        ),
      );
    }
    return arrived;
  }

  /// Finds the names in [from] that could be for any of [units], which another investment in the list
  /// doesn't account for.
  void _findUnclear(HeldStatement from, Map<String, Decimal> units) {
    final HeldStatement(:id, :accountId, :statement) = from;
    final all = statement.holdings!.all;
    unclear.remove(accountId);
    final open = [
      for (final holding in all)
        if (holding.ownCode case final code? when !_names.containsKey((accountId, code))) holding,
    ];
    if (open.isEmpty) return;
    final known = {for (final holding in all) commodityOf(from, holding)};
    final isLoose =
        units.entries.any((one) => one.value.sign > 0 && !known.contains(one.key)) ||
        // A broker says that these are in such an account, but not in which.
        _bank.rows.any(
          (row) =>
              row.trade?.heldIn == statement.account.ledgerAccount &&
              accountOf(row) == row.from.accountId,
        );
    if (!isLoose) return;
    _unclear.addAll([for (final holding in open) (id, holding.ownCode!)]);
    unclear[accountId] = (from, [for (final holding in open) holding.name ?? holding.ownCode!]);
  }

  // -------------------------------------------------------------------------
  // Money

  /// How long what is paid for one arrival can take, such as when a bank gives back a part.
  static const _mostDaysApart = 14;

  /// How long before the last list something can have been paid for units that only the next one has.
  static const _mostDaysAhead = 45;

  /// The rows that nobody has explained and that come to [cost], if there is one way to choose them: up
  /// to three payments, and what came back of them.
  List<HeldRow> _payingFor(Decimal cost, HeldStatement list, Day? before) {
    final since = before?.addDays(-_mostDaysAhead), until = _dayOf(list);
    final trades = _trades[list.accountId] ?? const [];
    final rows =
        [
          for (final row in _bank.rows)
            if (row.from.accountId == list.accountId &&
                row.from.statement.currency == list.statement.currency)
              if (row.row case StatementRow(:final day, :final amount?, trade: null)
                  when !amount.isZero && row.tradeId == null)
                if (day.compareTo(until) <= 0 && (since == null || day.compareTo(since) >= 0))
                  if (!paying.contains(row.entryId) && isOpen(row))
                    if (!trades.any((one) => _pays(row, one.$1, one.$2))) row,
        ]..sort((a, b) {
          final byDay = a.row.day.compareTo(b.row.day);
          return byDay != 0 ? byDay : a.entryId.compareTo(b.entryId);
        });
    final payments = [
      for (final row in rows)
        if (row.row.amount!.isNegative) row,
    ];
    final refunds = [
      for (final row in rows)
        if (!row.row.amount!.isNegative) row,
    ];
    final bySize = <int, List<List<HeldRow>>>{};
    void check(List<HeldRow> chosen) {
      if (-_sum(chosen) == cost) (bySize[chosen.length] ??= []).add(chosen);
    }

    void choose(List<HeldRow> chosen, int next) {
      if (chosen.isNotEmpty) {
        final first = chosen.first.row.day;
        check(chosen);
        for (final refund in refunds) {
          final day = refund.row.day;
          if (day.compareTo(chosen.last.row.day) < 0) continue;
          if (daysBetween(first, day) > _mostDaysApart) break;
          check([...chosen, refund]);
        }
        if (chosen.length == 3) return;
      }
      for (var i = next; i < payments.length; i++) {
        if (chosen.isNotEmpty) {
          if (daysBetween(chosen.first.row.day, payments[i].row.day) > _mostDaysApart) break;
        }
        choose([...chosen, payments[i]], i + 1);
      }
    }

    choose(const [], 0);
    if (bySize.isNotEmpty) {
      final fewest = bySize.keys.reduce((a, b) => a < b ? a : b);
      return switch (bySize[fewest]!) {
        [final only] => only,
        _ => const [],
      };
    }
    final close = [
      for (final row in payments)
        if ((row.row.amount! + cost).abs() <= _rounding) row,
    ];
    return close.length == 1 ? close : const [];
  }

  static final _rounding = Decimal.parse('0.02');

  static Decimal _sum(List<HeldRow> rows) =>
      rows.fold(Decimal.zero, (sum, row) => sum + row.row.amount!);

  /// The ids that the transactions for arrivals can have.
  late final Set<String> ids = {
    for (final from in lists)
      for (final holding in from.statement.holdings!.all)
        for (final commodity in {holding.commodity, ?_names[(from.accountId, holding.ownCode)]})
          idOf(from.accountId, commodity, _dayOf(from)),
  };

  /// The id of the transaction for units that the list of [day] has.
  static String idOf(String accountId, String commodity, Day day) =>
      IdMaker.of(['stated-units', accountId, commodity, day.iso], day: day);
}
