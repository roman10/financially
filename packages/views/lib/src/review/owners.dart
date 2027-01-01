import 'package:ledger/ledger.dart';

import '../ledger/kind.dart';
import '../ledger/now.dart';
import '../reports/flows.dart';
import '../shared/names.dart' show putInByOwner;
import '../shared/whose.dart';
import '../transactions/sides.dart' show isToReview;
import 'proposed.dart';

/// Large amounts that came into a business and that nobody has sorted yet, by the id of their entry, with
/// what each came to in the main currency. The largest first.
///
/// They count as income until somebody says what they were, and an owner who puts money in does that with
/// few large payments. A bank's text can't tell that from a sale, so this only ever leads to a question.
/// It isn't about what has a proposal already, or may be the other side of a transfer.
Map<String, Decimal> mayBeOwners(LedgerNow now) => _known[now] ??= () {
  if (!isOfCompany(now.ledger)) return const <String, Decimal>{};
  final flows = Flows.of(now, const Everyone());
  final years = <int, Decimal>{}, open = <String, Decimal>{};
  final byEntry = <String, int>{}, proposed = Proposed.of(now);
  final asked = {
    for (final question in now.ledger.questions)
      if (question case WhichEntry(:final about, :final candidates)) ...[
        about.entry.id,
        for (final other in candidates) other.entry.id,
      ],
  };
  final sides = {
    for (final Transfer(:from, :to) in now.ledger.transfers) ...[from, to],
  };
  for (final Flow(:booked, :category, :amount, :month, :isIncome) in flows.all) {
    if (!isIncome) continue;
    final year = now.financialYear.of(month), entry = booked.entry, id = entry.id;
    years[year] = (years[year] ?? Decimal.zero) + amount;
    if (id == null || !isToReview(category) || amount.sign <= 0) continue;
    if (asked.contains(id) || sides.contains(id) || proposed.isFor(entry)) continue;
    open[id] = (open[id] ?? Decimal.zero) + amount;
    byEntry[id] = year;
  }
  // What is known to be the owner's counts too, or else a small sale would be large once that is sorted.
  for (final month in flows.ownersMonths) {
    final year = now.financialYear.of(month), put = flows.ofOwner(putInByOwner, month);
    if (put.sign > 0) years[year] = (years[year] ?? Decimal.zero) + put;
  }
  final large =
      [
        for (final MapEntry(key: id, value: amount) in open.entries)
          if (amount * Decimal.parse('$_largePart') >= years[byEntry[id]]!) MapEntry(id, amount),
      ]..sort((a, b) {
        final bySize = b.value.compareTo(a.value);
        return bySize != 0 ? bySize : a.key.compareTo(b.key);
      });
  return Map.fromEntries(large);
}();
final _known = Expando<Map<String, Decimal>>();

/// One in this many of all that came in during its year is large.
const _largePart = 40;
