import '../day.dart';
import '../decimal.dart';
import '../investments/units.dart';
import '../model.dart';
import 'bank_row.dart';

/// How many days can be between what a person entered and the bank's row, on either side. Cards
/// take a few days, and people don't enter everything at once.
const mostDaysFromTyped = 5;

/// What an entry says a bank account paid or got, so that a row of the bank should show it too.
///
/// A person can write that in an entry of their own, or by giving a row of one bank another bank
/// account as its other side.
class Expected {
  const Expected(this.entryId, this.account, this.currency, this.amount, this.day);
  final String entryId, account, currency;
  final Decimal amount;
  final Day day;

  bool isNear(BankRow row) =>
      daysBetween(day, row.day) <= mostDaysFromTyped ||
      daysBetween(day, row.purchased) <= mostDaysFromTyped;

  /// The days for which [isNear] is true.
  Iterable<Day> get daysNear => [
    for (var n = -mostDaysFromTyped; n <= mostDaysFromTyped; n++) day.addDays(n),
  ];
}

/// What [entry] says each of [bankAccounts] paid or got.
///
/// Units of an investment aren't money, and an account with two postings in one currency could stand
/// for one row or for two, so those are left alone. Two currencies are always two rows.
List<Expected> expectedIn(Transaction entry, Set<String> bankAccounts) => [
  for (final p in entry.postings)
    if (bankAccounts.contains(p.account) && !p.isUnits)
      if (entry.postings.where((other) => _isAlike(p, other)).length == 1)
        if (_amountOf(p, entry) case (final number, final currency) when !number.isZero)
          Expected(entry.id!, p.account, currency, number, entry.day),
];

/// Whether two postings are in one account and may be in one currency.
bool _isAlike(Posting a, Posting b) =>
    a.account == b.account &&
    (a.currency == null || b.currency == null || a.currency == b.currency);

/// The amount of a posting, also if it was left out because the others give it.
(Decimal, String)? _amountOf(Posting posting, Transaction entry) {
  final Posting(:number, :currency) = posting;
  if (number != null && currency != null) return (number, currency);
  final others = [
    for (final p in entry.postings)
      if (!identical(p, posting)) p,
  ];
  if (number != null || others.isEmpty) return null;
  final named = others.first.currency;
  if (named == null || currency != null && currency != named) return null;
  var sum = Decimal.zero;
  for (final Posting(:number, :currency, :cost, :price) in others) {
    if (number == null || currency != named || cost != null || price != null) return null;
    sum += number;
  }
  return (-sum, named);
}

/// The transaction of [row] once it stands for what a person wrote in [typed].
///
/// The day and the amount stay the bank's, because its balance depends on both. If the amount is
/// another one, what differs goes to the largest other posting, or to the price of one in another
/// currency. Null if none can take it.
Transaction? takeFrom(Transaction typed, BankRow row) {
  final postings = _withAmount(typed, row);
  if (postings == null) return null;
  final BankRow(:entry, :chosen) = row;
  final head = entry.head, theirs = typed.head;
  // What a person changed in the row itself counts first, for example after the match.
  T pick<T>(String field, T typed, T own) => chosen.contains(field) ? own : typed;
  final isSettled = chosen.contains('postings');
  return Transaction(
    Head(
      entry.day,
      id: entry.id,
      meta: pick('meta', {
        ...head.meta,
        if (typed.day != entry.day) 'purchased': DayValue(typed.day),
        ...theirs.meta,
      }, head.meta),
      tags: pick('tags', theirs.tags, head.tags),
      links: pick('links', theirs.links, head.links),
      before: pick('before', theirs.before, head.before),
      comment: pick('comment', theirs.comment, head.comment),
      after: pick('after', theirs.after, head.after),
    ),
    flag: pick('flag', typed.flag, entry.flag),
    payee: pick('payee', typed.payee, entry.payee),
    // The bank's text says more than nothing.
    narration: pick(
      'narration',
      (typed.narration ?? '').isEmpty ? entry.narration : typed.narration,
      entry.narration,
    ),
    postings: isSettled ? entry.postings : withDigits(postings),
  );
}

List<Posting>? _withAmount(Transaction typed, BankRow row) {
  final postings = [...typed.postings];
  final own = postings.indexWhere(
    (p) => p.account == row.account && (p.currency ?? row.currency) == row.currency,
  );
  if (own < 0) return null;
  final amount = _amountOf(postings[own], typed);
  if (amount == null || amount.$2 != row.currency) return null;
  final rest = amount.$1 - row.amount, posting = postings[own];
  postings[own] = changedPosting(posting, number: row.amount, currency: row.currency);
  if (rest.isZero) return postings;

  // What it was worth in another currency stays.
  if (posting.price != null) {
    final worth = worthOf(posting);
    if (worth == null) return null;
    postings[own] = changedPosting(postings[own], price: _priceOf(worth, posting));
    return postings;
  }
  // One without an amount takes what is left anyway.
  if (postings.any((p) => p.number == null)) return postings;
  int? largest;
  for (final (i, Posting(:number, :currency, :cost, :price)) in postings.indexed) {
    if (i == own || currency != row.currency || cost != null || price != null) continue;
    if (largest == null || number!.abs() > postings[largest].number!.abs()) largest = i;
  }
  if (largest == null) {
    final priced = postings.where((p) => p.price?.currency == row.currency);
    if (priced.length != 1 || priced.single.cost != null) return null;
    final p = priced.single, worth = worthOf(p);
    if (worth == null || (worth + rest).sign != worth.sign) return null;
    return [
      for (final other in postings)
        identical(other, p) ? changedPosting(p, price: _priceOf(worth + rest, p)) : other,
    ];
  }
  final taking = postings[largest];
  postings[largest] = changedPosting(taking, number: taking.number! + rest);
  return postings;
}

PriceSpec _priceOf(Decimal worth, Posting p) =>
    PriceSpec(number: worth.abs(), currency: p.price!.currency, total: true);
