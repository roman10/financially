import '../../bank/app_accounts.dart';
import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'event.dart';
import 'lots.dart';
import 'merger.dart' show checkNewCode;

/// [units] of a right to buy were used in [account], and [got] units of [into] came for them and for
/// what was [paid]. Those cost what was paid and what the rights had cost.
class RightsUsed extends InvestmentEvent {
  RightsUsed(
    this.commodity,
    this.day,
    this.units, {
    required this.account,
    required this.into,
    required this.got,
    required this.paid,
    required this.from,
  }) {
    checkNewCode(into, instead: commodity);
    if (units.sign <= 0) throw ArgumentError('Say how many were used.');
    if (got.sign <= 0) throw ArgumentError('Say how many $into came for them.');
    if (paid.number.sign <= 0) throw ArgumentError('Say how much was paid, above zero.');
  }

  static const kind = 'rights-used';

  static RightsUsed fromFields(Fields f, AccountCodec accounts) => RightsUsed(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    Decimal.parse(f['units'] as String),
    account: accounts.nameFor(f['account'] as String),
    into: f['into'] as String,
    got: Decimal.parse(f['got'] as String),
    paid: AmountValue(Decimal.parse(f['paid'] as String), f['currency'] as String),
    from: accounts.nameFor(f['from'] as String),
  );

  @override
  final String commodity;
  @override
  final Day day;
  final Decimal units, got;
  final String into;
  final AmountValue paid;

  /// Where the units are, and the account that paid.
  final String account, from;

  @override
  String get type => kind;
  @override
  String get narration => '${got.trimmed} $into bought with ${units.trimmed} $commodity';

  @override
  EventMoney get money => EventMoney(from, -paid.number, paid.currency, 'Paid for $into');

  @override
  Fields toFields(AccountCodec accounts) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'units': '$units',
    'account': accounts.idFor(account),
    'into': into,
    'got': '$got',
    'paid': '${paid.number}',
    'currency': paid.currency,
    'from': accounts.idFor(from),
  };

  @override
  List<Posting> postings(List<Holding> before) {
    final AmountValue(:number, :currency) = paid;
    final used = firstOf(
      before,
      commodity,
      units,
      account: account,
      day: day,
      what: 'that were used',
    );
    checkCurrency([for (final (holding, _) in used) holding], currency);
    final cost = used.fold(number, (sum, one) => sum + one.$2 * one.$1.lot!.cost);
    final postings = [
      for (final (holding, part) in used) takenFrom(holding, part),
      putInto(account, into, Lot(costOfOne(cost, got), currency, day), units: got),
      Posting(inTransit, number: -number, currency: currency),
    ];
    return [...postings, ...restOf(postings)];
  }
}
