import '../day.dart';
import '../decimal.dart';
import '../investments/units.dart';
import '../model.dart';
import '../statement.dart';

/// Money that a bank's row moved, with its transaction. Accounts have the names they have in the
/// ledger.
class BankRow {
  BankRow({
    required this.id,
    required this.bank,
    required this.account,
    required this.currency,
    required this.amount,
    required this.day,
    Day? purchased,
    required this.text,
    this.foreign = const [],
    this.chosen = const {},
    this.isTrade = false,
    this.isOwnMoney = false,
    required this._read,
  }) : purchased = purchased ?? day;

  /// Of its transaction.
  final String id;

  /// Null if no bank file is about the account, which can be when the transaction came with a
  /// Beancount file.
  final BankAccount? bank;
  final String account, currency;
  final Decimal amount;

  /// The day the bank counts it from, and the day of the purchase as far as the bank tells.
  final Day day, purchased;

  /// The bank's.
  final String text;

  /// The amounts in other currencies that the bank says it was or became. Files can differ in that.
  final List<AmountValue> foreign;

  /// The fields of the transaction that a person chose.
  final Set<String> chosen;

  /// Whether units were bought or sold here with money of another account, which the file doesn't
  /// name. What they cost counts as money that arrived here, so that the row of the bank that paid
  /// can be the other side.
  final bool isTrade;

  /// As in [StatementRow.isOwnMoney].
  final bool isOwnMoney;
  final Transaction Function() _read;

  /// As it is without a match at first, and then with those found so far.
  late Transaction entry = _read();

  /// The entry of a person that it stands for, and the other side if it is a transfer.
  String? typed;
  BankRow? partner;

  /// Whether it is on a card or a loan. Money that goes out there is a purchase, or interest, and
  /// never on its way to a bank account.
  bool get isOwed => bank?.ledgerAccount.startsWith('Liabilities:') ?? false;

  /// The posting for the row itself. Null if a person has changed that, and then the row can't be
  /// matched.
  Posting? get _own => isTrade
      ? _paid == null
            ? null
            : Posting(account, number: amount, currency: currency)
      : _written;

  /// For a trade, the posting with the money.
  Posting? get _paid => entry.postings
      .where((p) => !p.isUnits && p.currency == currency && p.number == -amount)
      .firstOrNull;
  Posting? get _written => entry.postings
      .where((p) => p.account == account && p.currency == currency && p.number == amount)
      .firstOrNull;
  bool get isUsable => _own != null;
  Posting get own => _own!;
  Iterable<Posting> get others {
    if (isTrade) return [?_paid];
    final own = _written;
    return entry.postings.where((p) => !identical(p, own));
  }
}

/// Whether money that was [expected] may have come as [amount] instead, for example in another
/// currency, with a tip or after a fee.
bool isSimilar(Decimal expected, Decimal amount) =>
    amount.sign == expected.sign &&
    (amount - expected).abs() * Decimal.parse('10') <= expected.abs();

/// How many days are between two.
int daysBetween(Day a, Day b) => a.start.difference(b.start).inDays.abs();

/// A copy of a transaction with some parts replaced.
Transaction changed(
  Transaction t, {
  String? flag,
  Meta? meta,
  List<String>? links,
  List<Posting>? postings,
}) => Transaction(
  Head(
    t.day,
    id: t.id,
    meta: meta ?? t.head.meta,
    tags: t.head.tags,
    links: links ?? t.head.links,
    before: t.head.before,
    comment: t.head.comment,
    after: t.head.after,
  ),
  flag: flag ?? t.flag,
  payee: t.payee,
  narration: t.narration,
  postings: postings ?? t.postings,
);

/// What a posting with a price is worth in the currency of that. Null if it has none, or not all of
/// it is written.
Decimal? worthOf(Posting p) {
  final Posting(:number, :price) = p;
  if (number == null || price?.number == null || price!.currency == null) return null;
  final worth = price.total ? price.number!.abs() : (price.number! * number).abs();
  return number.isNegative ? -worth : worth;
}

/// A copy of a posting with another account, number, currency or price, or without its price. A null
/// keeps what there is.
Posting changedPosting(
  Posting p, {
  String? account,
  Decimal? number,
  String? currency,
  PriceSpec? price,
  bool hasPrice = true,
}) => Posting(
  account ?? p.account,
  number: number ?? p.number,
  currency: currency ?? p.currency,
  cost: p.cost,
  price: hasPrice ? price ?? p.price : null,
  flag: p.flag,
  meta: p.meta,
  before: p.before,
  comment: p.comment,
);

/// The postings of a transaction, with digits after the point for amounts in the currency of a
/// price.
///
/// Beancount works a price out for one unit, and so rounds it. It only allows for that if an amount
/// in that currency has such digits.
List<Posting> withDigits(List<Posting> postings) {
  final priced = {for (final p in postings) ?p.price?.currency};
  return [
    for (final p in postings)
      if (p.number case final number? when number.scale == 0 && priced.contains(p.currency))
        changedPosting(p, number: number.withScale(2))
      else
        p,
  ];
}
