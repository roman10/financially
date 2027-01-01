import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'company_event.dart';
import 'lots.dart';

/// There are [now] units for every [before] that somebody had. Everything from before [day] is in the
/// old units, and everything from that day on in the new ones.
class Split extends CompanyEvent {
  Split(this.commodity, this.day, {required this.now, required this.before}) {
    if (now.sign <= 0 || before.sign <= 0) throw ArgumentError('A split is between two numbers.');
  }

  static const kind = 'split';

  static Split fromFields(Fields f, AccountCodec _) => Split(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    now: Decimal.parse(f['now'] as String),
    before: Decimal.parse(f['before'] as String),
  );

  @override
  final String commodity;
  @override
  final Day day;
  final Decimal now, before;

  @override
  String get type => kind;
  @override
  String get called => 'split';
  @override
  String get narration => 'Share split, ${now.trimmed} for ${before.trimmed}';

  @override
  Fields toFields(AccountCodec _) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'now': '$now',
    'before': '$before',
  };

  /// Exact, as units can be rounded.
  @override
  Meta get details => {newUnits: NumberValue(now), oldUnits: NumberValue(before)};
  static const newUnits = 'new-units', oldUnits = 'old-units';

  /// As many as [units] from before it are since then.
  Decimal unitsSince(Decimal units) => units * now / before;

  /// As many as [units] from after it were before.
  Decimal unitsUntil(Decimal units) => units * before / now;

  /// Whether both have as many new units for an old one.
  @override
  bool isLike(Split other) => now * other.before == other.now * before;

  @override
  List<Posting> postings(List<Holding> before) {
    final postings = exchanged(before, commodity, [
      (commodity: commodity, unitsFor: unitsSince, costPart: Decimal.one),
    ]);
    return [...postings, ...restOf(postings)];
  }
}
