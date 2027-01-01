import '../../bank/app_accounts.dart';
import '../../beancount/scanner.dart' show Scanner;
import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'company_event.dart';
import 'event.dart';
import 'lots.dart';

/// Money that came with new units, and the worth of one of those. That says which part of the old
/// units the money was for.
class MergerCash {
  const MergerCash(this.amount, {required this.to, required this.newPrice});

  /// For everything that a person had.
  final AmountValue amount;

  /// The account that got it.
  final String to;

  /// Of one new unit, in the currency of [amount].
  final Decimal newPrice;
}

/// A company became a part of another. There are [now] units of [into] for every [before], and
/// perhaps [cash]. The new ones keep the cost and the day of the old ones. What was paid in money is
/// a sale of that part.
class Merger extends CompanyEvent {
  Merger(
    this.commodity,
    this.day, {
    required this.into,
    required this.now,
    required this.before,
    this.cash,
  }) {
    checkNewCode(into, instead: commodity);
    if (now.sign <= 0 || before.sign <= 0) throw ArgumentError('Say how many came for how many.');
    if (cash case MergerCash(:final amount, :final newPrice)) {
      if (amount.number.sign <= 0) throw ArgumentError('Say how much money came, above zero.');
      if (newPrice.sign <= 0) throw ArgumentError('Say what one $into was worth, above zero.');
    }
  }

  static const kind = 'merger';

  static Merger fromFields(Fields f, AccountCodec accounts) => Merger(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    into: f['into'] as String,
    now: Decimal.parse(f['now'] as String),
    before: Decimal.parse(f['before'] as String),
    cash: switch (f) {
      {
        'cash': final String cash,
        'currency': final String currency,
        'to': final String to,
        'price': final String price,
      } =>
        MergerCash(
          AmountValue(Decimal.parse(cash), currency),
          to: accounts.nameFor(to),
          newPrice: Decimal.parse(price),
        ),
      _ => null,
    },
  );

  @override
  final String commodity;
  @override
  final Day day;
  final String into;
  final Decimal now, before;
  final MergerCash? cash;

  @override
  String get type => kind;
  @override
  String get called => 'merger';
  @override
  List<String> get about => [commodity, into];
  @override
  String get narration => 'Merger, ${now.trimmed} $into for ${before.trimmed} $commodity';

  @override
  EventMoney? get money => switch (cash) {
    MergerCash(:final amount, :final to) => EventMoney(
      to,
      amount.number,
      amount.currency,
      'Money from the merger of $commodity',
    ),
    null => null,
  };

  @override
  Fields toFields(AccountCodec accounts) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'into': into,
    'now': '$now',
    'before': '$before',
    'cash': cash == null ? null : '${cash!.amount.number}',
    'currency': cash?.amount.currency,
    'to': cash == null ? null : accounts.idFor(cash!.to),
    'price': cash == null ? null : '${cash!.newPrice}',
  };

  Decimal _unitsSince(Decimal units) => units * now / before;

  @override
  List<Posting> postings(List<Holding> before) {
    var kept = Decimal.one;
    if (cash case MergerCash(:final amount, :final newPrice)) {
      final held = before.where((one) => one.currency == commodity && one.lot != null);
      checkCurrency(held, amount.currency);
      final units = held.fold(Decimal.zero, (sum, one) => sum + one.number);
      final worth = _unitsSince(units) * newPrice;
      if (units.sign > 0) kept = worth / (worth + amount.number);
    }
    final postings = exchanged(before, commodity, [
      (commodity: into, unitsFor: _unitsSince, costPart: kept),
    ]);
    if (cash == null || postings.isEmpty) return [...postings, ...restOf(postings)];
    final AmountValue(:number, :currency) = cash!.amount;
    postings.add(Posting(inTransit, number: number, currency: currency));
    return [...postings, ...restOf(postings, account: capitalGains)];
  }
}

/// Throws an [ArgumentError] unless [code] can be that of something else than [instead].
void checkNewCode(String code, {required String instead}) {
  if (!Scanner.isCurrency(code)) {
    throw ArgumentError('“$code” can’t be a code. Write it in capitals, like ACME.');
  }
  if (code == instead) throw ArgumentError('Say which other investment came, not $instead itself.');
}
