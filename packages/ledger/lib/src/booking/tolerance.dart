import '../decimal.dart';
import '../model.dart';
import 'booked.dart';
import 'rules.dart';

/// How far each currency in one transaction may be from adding up to zero.
///
/// Follows the digits written: 10.25 allows 0.005. Whole numbers allow nothing.
class Tolerances {
  Tolerances._(this._rules) : _byCurrency = {..._rules.defaultTolerances};

  /// For filling in amounts, from the postings as written. Currencies that were left out don't
  /// count, even where they can be worked out.
  factory Tolerances.written(Iterable<Posting> postings, Rules rules) {
    final tolerances = Tolerances._(rules);
    for (final Posting(:number, :currency, :cost, :price) in postings) {
      if (number == null || currency == null) continue;
      final allowed = tolerances._addAmount(number, currency);
      if (allowed == null || !rules.toleranceFromCost) continue;
      if (cost case CostSpec(currency: final costCurrency?)) {
        // As in Beancount, a currency without a number allows the most.
        final each = _writtenCost(cost);
        tolerances._addWorth(each == null ? _mostPerPosting : allowed * each, costCurrency);
      }
      if (price case PriceSpec(number: final written?, currency: final priceCurrency?)) {
        final each = !price.total
            ? written.abs()
            : number.isZero
            ? Decimal.zero
            : written.abs() / number.abs();
        tolerances._addWorth(allowed * each, priceCurrency);
      }
    }
    return tolerances.._finish();
  }

  /// For checking that a transaction balances. Leave out amounts that were filled in.
  factory Tolerances.booked(Iterable<BookedPosting> postings, Rules rules) {
    final tolerances = Tolerances._(rules);
    for (final BookedPosting(:number, :currency, :lot, :price, :priceCurrency) in postings) {
      final allowed = tolerances._addAmount(number, currency);
      if (allowed == null || !rules.toleranceFromCost) continue;
      if (lot != null) tolerances._addWorth(allowed * lot.cost, lot.currency);
      if (price != null) tolerances._addWorth(allowed * price, priceCurrency!);
    }
    return tolerances.._finish();
  }

  final Rules _rules;
  final Map<String, Decimal> _byCurrency;
  final _worth = <String, Decimal>{};

  static final _mostPerPosting = Decimal.parse('0.5');
  static final _mostStepDigits = BigInt.from(9999);

  Decimal operator [](String currency) => _byCurrency[currency] ?? _byCurrency['*'] ?? Decimal.zero;

  /// Beancount takes the smaller number of `{10 # 5 USD}`, and so zero for `{{50 USD}}`.
  static Decimal? _writtenCost(CostSpec cost) {
    final CostSpec(:perUnit, :total) = cost;
    if (total == null) return perUnit;
    final each = perUnit ?? Decimal.zero;
    return each < total ? each : total;
  }

  Decimal? _addAmount(Decimal number, String currency) {
    if (number.scale == 0) return null;
    final allowed = Decimal(BigInt.one, number.scale) * _rules.toleranceMultiplier;
    _widen(currency, allowed);
    return allowed;
  }

  /// Counts what a rounded amount is worth in the currency it is weighed in. Zero still counts: it
  /// replaces the default for `*`.
  void _addWorth(Decimal worth, String currency) {
    _worth[currency] =
        (_worth[currency] ?? Decimal.zero) + (worth < _mostPerPosting ? worth : _mostPerPosting);
  }

  void _finish() => _worth.forEach(_widen);

  void _widen(String currency, Decimal allowed) {
    final known = _byCurrency[currency];
    if (known == null || allowed > known) _byCurrency[currency] = allowed;
  }

  /// Rounds a filled-in amount to the last digit that matters: with a tolerance of 0.005, to
  /// 0.01. Every digit is kept if there is no tolerance, or if it has too many digits itself.
  Decimal round(Decimal number, String currency) {
    final step = this[currency] * Decimal.parse('2');
    if (step.isZero) return number;
    final ten = BigInt.from(10);
    var digits = step.unscaled, scale = step.scale;
    while (digits.remainder(ten) == BigInt.zero) {
      digits ~/= ten;
      scale--;
    }
    if (digits.abs() > _mostStepDigits) return number;
    if (scale >= 0) return number.withScale(scale);
    // A tolerance of 5 or more rounds to tens, hundreds and so on.
    final unit = Decimal(ten.pow(-scale));
    return (number / unit).withScale(0) * unit;
  }
}
