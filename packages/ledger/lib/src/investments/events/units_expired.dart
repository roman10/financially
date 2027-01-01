import '../../bank/app_accounts.dart';
import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'event.dart';
import 'lots.dart';

/// [units] in [account] are gone and nothing came for them, such as rights that nobody used or
/// shares of a company that is no more. What they had cost is lost.
class UnitsExpired extends InvestmentEvent {
  UnitsExpired(this.commodity, this.day, this.units, {required this.account}) {
    if (units.sign <= 0) throw ArgumentError('Say how many are gone.');
  }

  static const kind = 'expired';

  static UnitsExpired fromFields(Fields f, AccountCodec accounts) => UnitsExpired(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    Decimal.parse(f['units'] as String),
    account: accounts.nameFor(f['account'] as String),
  );

  @override
  final String commodity;
  @override
  final Day day;
  final Decimal units;
  final String account;

  @override
  String get type => kind;
  @override
  String get narration => '${units.trimmed} $commodity gone, worth nothing';

  @override
  Fields toFields(AccountCodec accounts) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'units': '$units',
    'account': accounts.idFor(account),
  };

  @override
  List<Posting> postings(List<Holding> before) {
    final gone = firstOf(
      before,
      commodity,
      units,
      account: account,
      day: day,
      what: 'that are gone',
    );
    final postings = [
      for (final (holding, part) in gone) takenFrom(holding, part, price: Decimal.zero),
    ];
    return [...postings, ...restOf(postings, account: capitalGains)];
  }
}
