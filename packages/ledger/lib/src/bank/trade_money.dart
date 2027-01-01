import '../decimal.dart';
import '../statement.dart';
import 'held.dart';

/// Finds the money of trades that other rows show too, so that it counts once.
///
/// A broker's list of trades says how many units there were and what they cost, and its account
/// statement has the money, with the number of the trade in the text. If both are held, the
/// transaction for the trade has the units and that money, and stands for all of these rows. It can
/// be several, such as one for the units and one for a tax.
class TradeMoney {
  /// [_settled] says what a person made of a row with money. Sets [HeldRow.tradeId] of all rows.
  TradeMoney(this._bank, this._settled) {
    _find();
    final trades = {
      for (final MapEntry(key: trade, value: rows) in inTrades.entries)
        for (final row in rows) row.entryId: trade.entryId,
    };
    for (final row in _bank.statements.expand((statement) => statement.rows)) {
      row.tradeId = row.row.trade == null ? trades[row.entryId] : null;
    }
  }

  final BankFiles _bank;
  final Settled? Function(HeldRow) _settled;

  /// The rows with the money of each trade.
  final inTrades = <HeldRow, List<HeldRow>>{};

  /// Why the money of a trade stays in rows of its own, in plain sentences.
  final whyApart = <HeldRow, String>{};

  /// The trades with units that a person has already added to the row with the money.
  final alreadyThere = <HeldRow>{};

  /// Whether what [trade] cost or brought in is what other rows are about.
  bool isInOtherRows(HeldRow trade) => inTrades.containsKey(trade) || whyApart.containsKey(trade);

  /// What [trade] cost or brought in, by the rows with its money.
  Decimal? of(HeldRow trade) => switch (inTrades[trade]) {
    final rows? => _sum(rows),
    null => null,
  };

  static Decimal _sum(List<HeldRow> rows) =>
      rows.fold(Decimal.zero, (sum, held) => sum + held.row.amount!);

  /// Whole words with enough digits that they can only be one number. A shorter one could be an
  /// amount, a day or how many units there were.
  static final _numbers = RegExp('(?<![A-Za-z0-9])[A-Za-z]*[0-9]{6,}[A-Za-z0-9]*(?![A-Za-z0-9])');

  void _find() {
    (String, String, String) key(HeldRow held, String number) =>
        (held.from.accountId, held.from.statement.currency, number);
    final trades = <(String, String, String), List<HeldRow>>{};
    for (final held in _bank.rows) {
      if (held.row case StatementRow(:final reference?, trade: Trade(isPaidHere: true))) {
        if (_numbers.stringMatch(reference) == reference) {
          (trades[key(held, reference)] ??= []).add(held);
        }
      }
    }
    if (trades.isEmpty) return;
    final money = <(String, String, String), List<HeldRow>>{};
    for (final held in _bank.rows) {
      final StatementRow(:trade, :amount, :text, :reference) = held.row;
      if (trade != null || amount == null) continue;
      final named = {
        for (final match in _numbers.allMatches(text)) key(held, match[0]!),
        if (reference != null) key(held, reference),
      }.where(trades.containsKey);
      for (final number in named) {
        // Money for two trades can't be told apart.
        (money[number] ??= []).addAll([held, if (named.length > 1) held]);
      }
    }
    money.forEach((number, rows) {
      final [trade, ...others] = trades[number]!;
      final sum = _sum(rows), said = trade.row.amount, currency = number.$2;
      final days = {for (final HeldRow(:row) in rows) row.day};
      final why = switch (null) {
        _ when others.isNotEmpty || rows.toSet().length < rows.length =>
          'It isn’t clear which money in the account is for this trade.',
        _ when said != null && !_isSame(sum, said) =>
          'This says ${said.abs()} $currency for the trade, but the account’s own rows for it come to '
              '${sum.abs()} $currency, so check both.',
        _ when days.length > 1 || days.single != trade.row.day =>
          'The money for this trade moved on ${days.map((day) => day.iso).join(' and ')} and not on '
              'the day of the trade.',
        _ when rows.any((row) => _settled(row) == Settled.withUnits) =>
          'You already added units to the transaction with the money for this trade.',
        _ when rows.any((row) => _settled(row) != null) =>
          'You changed or deleted the transaction with the money for this trade, so that stays as it '
              'is.',
        _ => null,
      };
      if (why == null) {
        inTrades[trade] = rows;
      } else {
        final hasUnits = rows.any((row) => _settled(row) == Settled.withUnits);
        for (final trade in trades[number]!) {
          whyApart[trade] = why;
          if (hasUnits) alreadyThere.add(trade);
        }
      }
    });
  }

  /// Files can round differently.
  static bool _isSame(Decimal a, Decimal b) {
    final scale = a.scale < b.scale ? a.scale : b.scale;
    return a.withScale(scale) == b.withScale(scale);
  }
}

/// What a person made of a row with money: they said what it was for or deleted it, or said that it
/// was for units of an investment.
enum Settled { otherwise, withUnits }
