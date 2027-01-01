import '../book.dart';
import '../day.dart';
import '../decimal.dart';
import '../ids.dart';
import '../model.dart';
import 'bank_row.dart' show daysBetween;
import 'results.dart' show MatchQuestion;

// A statement can say what is owed for a loan, but not what came of each payment. What is owed then
// goes down by less than was paid, and the difference is the interest, to the cent. So the app works
// it out from two balances and the payments between them. It follows by itself if a payment is filed
// or another statement comes.

/// The id of the entry with the interest up to a balance at the start of [day].
String interestId(String accountId, String currency, Day day) =>
    IdMaker.of(['interest', accountId, currency, day.iso], day: day.addDays(-1));

/// The most interest there can be in a year, in percent. If more than that is missing, it is something
/// else, such as money that was borrowed in addition.
final mostInAYear = Decimal(BigInt.from(12));

/// In days. Interest is the money times percent times days, divided by this.
final hundredYears = Decimal(BigInt.from(36500));

/// The interest that explains [gap] if this much was owed, times the days it was owed for. Null if that
/// can't be all: if less is owed than expected, a payment is missing.
Decimal? interestIn(BalanceGap gap, {required Decimal owedDays}) {
  final BalanceGap(:from, :missing) = gap;
  if (from == null || !missing.isNegative) return null;
  return -missing * hundredYears <= owedDays * mostInAYear ? -missing : null;
}

/// For how many days money is owed.
Decimal daysOwed(Day from, Day to) => Decimal(BigInt.from(daysBetween(from, to)));

/// What was owed on [account] from the start of [from] until that of [to], times the days it was owed
/// for: [owed] all the time, and what was lent in addition since then. The interest that the app worked
/// out isn't lent, though it makes what is owed more too.
Decimal owedDaysIn(
  Book book, {
  required Decimal owed,
  required bool Function(String id) isInterest,
  required String account,
  required String currency,
  required Day from,
  required Day to,
}) {
  var sum = owed * daysOwed(from, to);
  for (final BookedTransaction(:day, :entry, :postings) in book.transactions) {
    if (day.compareTo(from) < 0 || day.compareTo(to) >= 0 || isInterest(entry.id!)) continue;
    for (final BookedPosting(account: of, currency: unit, :number) in postings) {
      if (of != account || unit != currency || !number.isNegative) continue;
      sum -= number * daysOwed(day, to);
    }
  }
  return sum;
}

/// Whether nobody has said yet if an entry of [account] in [gap] is about the same payment as another.
/// It can be there twice then, and [gap] can be because of that. [questions] are all that there are.
bool isAskedAbout(
  BalanceGap gap, {
  required Iterable<Entry> entries,
  required Iterable<MatchQuestion> questions,
}) {
  final asked = {
    for (final MatchQuestion(:about, :candidates) in questions) ...[about, ...candidates],
  };
  return asked.isNotEmpty &&
      entries.any(
        (entry) =>
            entry is Transaction &&
            asked.contains(entry.id) &&
            entry.day.compareTo(gap.from!) >= 0 &&
            entry.day.compareTo(gap.to) < 0 &&
            entry.postings.any((posting) => posting.account == gap.account),
      );
}

/// The transaction for the [interest] on the loan [accountId], up to a balance at the start of [day].
Transaction interestEntry(
  Decimal interest, {
  required String accountId,
  required String currency,
  required Day day,
  required String filedUnder,
}) => Transaction(
  Head(day.addDays(-1)),
  flag: '*',
  narration: 'Interest on the loan',
  postings: [
    Posting(filedUnder, number: interest, currency: currency),
    Posting(accountId, number: -interest, currency: currency),
  ],
);
