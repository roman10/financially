import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'event.dart';
import 'lots.dart';

/// [units] went from one account to another, such as to another broker. They keep their cost and
/// their day, and those that came first go first.
class UnitsMoved extends InvestmentEvent {
  UnitsMoved(this.commodity, this.day, this.units, {required this.from, required this.to}) {
    if (units.sign <= 0) throw ArgumentError('Say how many units moved.');
    if (from == to) throw ArgumentError('Units can’t move from an account to itself.');
  }

  static const kind = 'move';

  static UnitsMoved fromFields(Fields f, AccountCodec accounts) => UnitsMoved(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    Decimal.parse(f['units'] as String),
    from: accounts.nameFor(f['from'] as String),
    to: accounts.nameFor(f['to'] as String),
  );

  @override
  final String commodity;
  @override
  final Day day;
  final Decimal units;

  /// Names of accounts.
  final String from, to;

  @override
  String get type => kind;
  @override
  String get narration => 'Moved to another account';

  @override
  Fields toFields(AccountCodec accounts) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'units': '$units',
    'from': accounts.idFor(from),
    'to': accounts.idFor(to),
  };

  @override
  List<Posting> postings(List<Holding> before) => [
    for (final (holding, part) in firstOf(
      before,
      commodity,
      units,
      account: from,
      day: day,
      what: 'that moved',
    )) ...[takenFrom(holding, part), putInto(to, commodity, holding.lot!, units: part)],
  ];
}
