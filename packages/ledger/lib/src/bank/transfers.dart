import '../decimal.dart';
import '../ids.dart';
import '../model.dart';
import 'bank_row.dart';
import 'results.dart';

/// How many days can be between the two rows if nobody said that they belong together. In real
/// files nearly all are on the same day and none are more than two apart.
const mostDaysOnTheWay = 3;

/// The same for what a service pays out to a bank, which can take several working days. Then the text of
/// one of the rows has to say where the money went.
const mostDaysToOwnBank = 7;

/// How many days it can take until a payout that a bank refused is back at the service.
const mostDaysToReturn = 14;

/// How many days it can take a bank to show a payment on a card. That is longer than other transfers
/// take, so only a payment with the whole number of the card in its text is asked about.
const mostDaysToCard = 14;

const _linkStart = 'transfer-';

/// The link that both sides of a transfer have.
String transferLink(String a, String b) =>
    '$_linkStart${IdMaker.of([
      'transfer',
      ...[a, b]..sort(),
    ])}';
bool isTransferLink(String link) =>
    link.startsWith(_linkStart) && IdMaker.isId(link.substring(_linkStart.length));

/// Whether money can go from [a] to [b] as far as amounts, days and accounts tell.
bool canBeTransfer(BankRow a, BankRow b) =>
    a.amount.isNegative &&
    a.amount == -b.amount &&
    a.currency == b.currency &&
    a.account != b.account &&
    !(a.isTrade && b.isTrade) &&
    !a.isOwed &&
    (daysBetween(a.day, b.day) <= mostDaysOnTheWay || isSlowPayout(a, b));

/// Whether [b] can be what a service paid out or got as [a], though it took longer than other transfers.
bool isSlowPayout(BankRow a, BankRow b) =>
    (a.isOwnMoney || b.isOwnMoney) &&
    a.day.compareTo(b.day) < 0 &&
    daysBetween(a.day, b.day) <= mostDaysToOwnBank &&
    signOfTransfer(a, b) != null;

/// What in the bank's text for either row says that the money went between their accounts. Null if
/// nothing does: then two unrelated payments of one amount look just the same.
///
/// It uses only what files say of the accounts, so it needs no list of words that banks use.
MatchReason? signOfTransfer(BankRow a, BankRow b) {
  if (namedNumber(a, b) != null) return MatchReason.number;
  return _namesPlace(a, b) || _namesPlace(b, a) ? MatchReason.place : null;
}

/// Where the text of one row has the number of the other's account. Null if neither has.
NamedNumber? namedNumber(BankRow a, BankRow b) => _numberIn(a, b) ?? _numberIn(b, a);

/// The word in the text that is the other account's number, or the end of it, as in `XXXX1234`.
NamedNumber? _numberIn(BankRow row, BankRow other) {
  final number = other.bank!.number.toUpperCase();
  if (number.length < 4) return null;
  for (final word in _wordsOf(row).unbroken) {
    final end = word.replaceFirst(_mask, '');
    if (end.length >= 4 && number.endsWith(end) || end.endsWith(number)) {
      return (entryId: row.id, word: end, number: number);
    }
  }
  return null;
}

/// Whether a bank's [text] has the whole [number] of an account. A short one can be there by chance.
bool namesWhole(String number, {required String text}) =>
    number.length >= 6 && _words(text.replaceAll('-', '')).contains(number.toUpperCase());

/// Whether the text has every word of where the other account is in the ledger, apart from those
/// that say nothing because the row's own account has them too.
bool _namesPlace(BankRow row, BankRow other) {
  final (:text, unbroken: _, place: own) = _wordsOf(row);
  final place = _wordsOf(other).place.difference(own);
  return place.isNotEmpty && place.every((name) => text.any((word) => word.startsWith(name)));
}

/// The words of a row, which is compared with many others.
typedef _Words = ({
  Set<String> text,

  /// Of the text without hyphens, which can be in a number.
  Set<String> unbroken,

  /// Of where its account is, without the first part, which is `Assets` or `Liabilities`.
  Set<String> place,
});
final _known = Expando<_Words>();
_Words _wordsOf(BankRow row) => _known[row] ??= (
  text: _words(row.text),
  unbroken: _words(row.text.replaceAll('-', '')),
  place: {for (final part in row.bank!.ledgerAccount.split(':').skip(1)) ..._words(part)},
);

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true), _mask = RegExp('^X+');
Set<String> _words(String text) => {for (final m in _word.allMatches(text.toUpperCase())) m[0]!};

/// The posting of [row] that says where its money went or came from, if that fits [other]. It is in
/// the other account, or in one of [open], which are those for what nobody has settled. One with
/// the same amount fits best, but banks can take a fee on the way.
Posting? sideFor(BankRow row, BankRow other, Set<String> open) {
  Posting? find(bool Function(Decimal number) fits) {
    final found = row.others.where(
      (p) => p.number != null && fits(p.number!) && p.currency == other.currency,
    );
    return found.where((p) => p.account == other.account).firstOrNull ??
        found.where((p) => open.contains(p.account)).firstOrNull;
  }

  return find((number) => number == other.amount) ??
      find((number) => isSimilar(number, other.amount));
}

/// The transaction of [row] as one side of a transfer with [other]. [side] is the posting that
/// stands for the other side. If there is none, [onItsWay] tells how much that is, and the account
/// that [toReview] gives has the rest, such as a fee.
Transaction asSideOf(
  BankRow row,
  BankRow other, {
  required Posting? side,
  required Decimal onItsWay,
  required String inTransit,
  required Set<String> open,
  required String Function(Decimal number) toReview,
}) {
  final BankRow(:entry, :own) = row;
  // With as many digits as the row itself has, however a person wrote it.
  final all = -own.number!, left = all - onItsWay, number = left.isZero ? all : onItsWay;
  final postings = side == null
      ? [
          // It can have what a person wrote that it was worth in the currency of the other.
          changedPosting(own, hasPrice: false),
          Posting(inTransit, number: number, currency: row.currency),
          if (!left.isZero) Posting(toReview(left), number: left, currency: row.currency),
        ]
      : [
          for (final p in entry.postings)
            identical(p, side) ? changedPosting(p, account: inTransit, number: number) : p,
        ];
  return asLinked(row, other, postings, inTransit: inTransit, open: open);
}

/// The transaction of [row] with its [postings] as one side of a transfer with [other].
Transaction asLinked(
  BankRow row,
  BankRow other,
  List<Posting> postings, {
  required String inTransit,
  required Set<String> open,
}) {
  final BankRow(:entry, :chosen, :typed) = row;
  final isSettled = postings.every((p) => p.account == inTransit || !open.contains(p.account));
  return changed(
    entry,
    flag: !isSettled
        ? '!'
        : typed == null && !chosen.contains('flag')
        ? '*'
        : null,
    links: [...entry.head.links, transferLink(row.id, other.id)],
    postings: withDigits(postings),
  );
}
