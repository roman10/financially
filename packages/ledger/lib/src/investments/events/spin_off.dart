import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'company_event.dart';
import 'lots.dart';
import 'merger.dart' show checkNewCode;

/// A company gave [now] units of [into] for every [before] of its own, which stay. Those are units of
/// a company that was a part of it, or rights to buy more shares.
///
/// [costPart] of what the old ones had cost is the cost of the new ones, from 0 to 1. They have been
/// there as long as the old ones.
class SpinOff extends CompanyEvent {
  SpinOff(
    this.commodity,
    this.day, {
    required this.into,
    required this.now,
    required this.before,
    required this.costPart,
  }) {
    checkNewCode(into, instead: commodity);
    if (now.sign <= 0 || before.sign <= 0) throw ArgumentError('Say how many came for how many.');
    if (costPart.isNegative || costPart.compareTo(Decimal.one) >= 0) {
      throw ArgumentError('The part of the cost has to be at least 0% and less than 100%.');
    }
  }

  static const kind = 'spin-off';

  static SpinOff fromFields(Fields f, AccountCodec _) => SpinOff(
    f['commodity'] as String,
    Day.parse(f['day'] as String),
    into: f['into'] as String,
    now: Decimal.parse(f['now'] as String),
    before: Decimal.parse(f['before'] as String),
    costPart: Decimal.parse(f['cost-part'] as String),
  );

  @override
  final String commodity;
  @override
  final Day day;
  final String into;
  final Decimal now, before, costPart;

  @override
  String get type => kind;
  @override
  String get called => 'spin-off';
  @override
  List<String> get about => [commodity, into];
  @override
  String get narration => '${now.trimmed} $into given for ${before.trimmed} $commodity';

  @override
  Fields toFields(AccountCodec _) => {
    'type': kind,
    'commodity': commodity,
    'day': day.iso,
    'into': into,
    'now': '$now',
    'before': '$before',
    'cost-part': '$costPart',
  };

  @override
  List<Posting> postings(List<Holding> before) {
    final given = (
      commodity: into,
      unitsFor: (Decimal units) => units * now / this.before,
      costPart: costPart,
    );
    final postings = costPart.isZero
        // Nothing about the old ones changes.
        ? exchanged(before, commodity, [given]).where((p) => p.currency == into).toList()
        : exchanged(before, commodity, [
            (
              commodity: commodity,
              unitsFor: (Decimal units) => units,
              costPart: Decimal.one - costPart,
            ),
            given,
          ]);
    return [...postings, ...restOf(postings)];
  }
}
