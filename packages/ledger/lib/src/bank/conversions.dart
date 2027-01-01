import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import 'bank_row.dart';
import 'results.dart';
import 'transfers.dart';

/// Which rows can be money that was changed from one currency to another: the one that it left by,
/// and the one that it came back by. Both can be in one account.
///
/// Two amounts in different currencies always differ, so only what the banks say tells whether they
/// belong together. Their texts aren't enough. After a top-up is changed, for example, the text for
/// what came of it can name the amount of the top-up.
class Conversions {
  /// [rows] are all there are, also those that are matched with something. [references] has the ids
  /// of the rows with each reference of a bank, those that a person deleted included.
  Conversions(Iterable<BankRow> rows, Map<String, Set<String>> references) {
    references.forEach((reference, ids) {
      // One of only words can be what a person wrote for any payment.
      if (!reference.contains(RegExp(r'\d'))) return;
      for (final id in ids) {
        (_references[id] ??= []).add(ids);
      }
    });
    for (final row in rows) {
      for (final AmountValue(:number, :currency) in row.foreign) {
        if (number.isZero || currency == row.currency) continue;
        (_rates[(row.currency, currency)] ??= []).add((row.day, (number / row.amount).abs()));
        (_rates[(currency, row.currency)] ??= []).add((row.day, (row.amount / number).abs()));
      }
    }
  }

  /// For each row with a reference, all rows that have it.
  final _references = <String, List<Set<String>>>{};

  /// What banks took one unit of a currency to be worth in another.
  final _rates = <(String, String), List<(Day, Decimal)>>{};

  /// The pairs of [rows] in different currencies that amounts, days and accounts allow.
  Iterable<(BankRow, BankRow)> among(Iterable<BankRow> rows) sync* {
    final received = <String, List<BankRow>>{};
    for (final row in rows) {
      if (!row.amount.isNegative) (received[row.day.iso] ??= []).add(row);
    }
    for (final a in rows) {
      if (!a.amount.isNegative || a.isOwed) continue;
      for (var n = -mostDaysOnTheWay; n <= mostDaysToOwnBank; n++) {
        for (final b in received[a.day.addDays(n).iso] ?? const <BankRow>[]) {
          if (a.currency == b.currency) continue;
          if (n <= mostDaysOnTheWay || a.account != b.account && isSlowPayout(a, b)) yield (a, b);
        }
      }
    }
  }

  /// Whether both the reference and the amount say that [a] became [b].
  bool isCertain(BankRow a, BankRow b) =>
      _shared(a, b).isNotEmpty && _isNamed(a, b) && !_isDenied(a, b);

  /// What in the banks' rows proves that [a] became [b], if nothing else fits either. Null if
  /// nothing does.
  MatchReason? proof(BankRow a, BankRow b) {
    if (_isDenied(a, b)) return null;
    if (_shared(a, b).isNotEmpty) {
      return _isNamed(a, b) || _areAlone(a, b) ? MatchReason.reference : null;
    }
    return _isNamed(a, b) && !_haveOthers(a, b) ? MatchReason.amount : null;
  }

  /// Whether to ask if [a] became [b] where there is no [proof].
  bool isLikely(BankRow a, BankRow b) {
    if (_isNamed(a, b)) return true;
    if (_shared(a, b).isNotEmpty) {
      return !_isElse(a, b) && !_isElse(b, a) && (_isAtRate(a, b) ?? true);
    }
    if (_haveOthers(a, b)) return false;
    // Nothing arrives before a service has sent it.
    if (a.isOwnMoney && b.day.compareTo(a.day) < 0) return false;
    if (a.foreign.isNotEmpty || b.foreign.isNotEmpty) {
      return _names(a, b, isSimilar) || _names(b, a, isSimilar);
    }
    final isTogether = a.account == b.account && a.day == b.day;
    return switch (_isAtRate(a, b)) {
      final fits? => fits && (isTogether || signOfTransfer(a, b) != null),
      // Of a payout that isn't matched, what arrived would count as income for a second time.
      null =>
        isTogether && _wordsIn(a.text) == _wordsIn(b.text) ||
            a.isOwnMoney && a.account != b.account && signOfTransfer(a, b) != null,
    };
  }

  /// Whether [b] is what a service paid out as [a], which a bank then changed into its own currency. The
  /// texts have to name one of the two for it, and a rate that a bank tells of has to fit closely.
  ///
  /// Neither the amount nor a reference proves it, so nothing else may fit either row.
  bool isPayout(BankRow a, BankRow b) =>
      a.isOwnMoney &&
      !b.isOwnMoney &&
      a.account != b.account &&
      a.day.compareTo(b.day) <= 0 &&
      !_isDenied(a, b) &&
      signOfTransfer(a, b) != null &&
      switch (_rate(a, b)) {
        final rate? => _isClose(a.amount.abs() * rate, b.amount),
        null => false,
      };

  /// Within 5%, which leaves room for what a service or a bank takes for the conversion, and for a rate
  /// of some days before.
  static bool _isClose(Decimal expected, Decimal amount) =>
      (amount - expected).abs() * Decimal.parse('20') <= expected;

  /// Whether no other row has a reference that two rows share. A fee for a conversion can have it
  /// too, also where no file shows the row for the money itself. Then the amounts don't fit.
  bool _areAlone(BankRow a, BankRow b) =>
      _shared(a, b).any((ids) => ids.length == 2) && (_isAtRate(a, b) ?? true);

  /// Whether two rows of one bank have different references. It gives both rows of a conversion the
  /// same one.
  bool _haveOthers(BankRow a, BankRow b) =>
      a.bank!.bank == b.bank!.bank &&
      _references.containsKey(a.id) &&
      _references.containsKey(b.id) &&
      _shared(a, b).isEmpty;

  /// The rows with each reference that both have.
  Iterable<Set<String>> _shared(BankRow a, BankRow b) =>
      (_references[a.id] ?? const []).where((ids) => ids.contains(b.id));

  static bool _isNamed(BankRow a, BankRow b) => _names(a, b, _isEqual) || _names(b, a, _isEqual);

  /// Whether one of two rows names other money than the other.
  static bool _isDenied(BankRow a, BankRow b) =>
      a.foreign.isNotEmpty && !_names(a, b, _isEqual) ||
      b.foreign.isNotEmpty && !_names(b, a, _isEqual);

  /// Whether [row] only names money in other currencies than that of [other].
  static bool _isElse(BankRow row, BankRow other) =>
      row.foreign.isNotEmpty && row.foreign.every((named) => named.currency != other.currency);

  static bool _isEqual(Decimal a, Decimal b) => a == b;

  /// Whether [row] names the amount of [other]. What a card names is a purchase or a refund.
  static bool _names(BankRow row, BankRow other, bool Function(Decimal, Decimal) fits) =>
      !row.isOwed &&
      row.foreign.any(
        (named) => named.currency == other.currency && fits(named.number.abs(), other.amount.abs()),
      );

  /// Whether [b] is about what [a] was worth. Null if no bank tells of a rate.
  bool? _isAtRate(BankRow a, BankRow b) => switch (_rate(a, b)) {
    final rate? => isSimilar(a.amount.abs() * rate, b.amount),
    null => null,
  };

  /// What one unit of the currency of [a] was worth in that of [b], on the nearest day that a bank
  /// tells of. Null if none does.
  Decimal? _rate(BankRow a, BankRow b) => _nearest.putIfAbsent((a.currency, b.currency, a.day), () {
    final known = [
      for (final (day, rate) in _rates[(a.currency, b.currency)] ?? const <(Day, Decimal)>[])
        (daysBetween(day, a.day), rate),
    ];
    if (known.isEmpty) return null;
    // The lower of two that are as near, so that the order of the files makes no difference.
    return known.reduce((x, y) => y.$1 < x.$1 || y.$1 == x.$1 && y.$2 < x.$2 ? y : x).$2;
  });
  final _nearest = <(String, String, Day), Decimal?>{};

  static final _word = RegExp(r'[^\p{L}]+', unicode: true);
  static String _wordsIn(String text) => text.toUpperCase().replaceAll(_word, ' ').trim();
}

/// What stands in [row] for the money of [other], which is in another currency: what a person says
/// went to its account or came from there, or else what is in one of [open].
Iterable<Posting> convertedIn(BankRow row, BankRow other, Set<String> open) {
  Iterable<Posting> find(bool Function(String account) isIn) => row.others.where(
    (p) =>
        p.currency == row.currency &&
        p.number?.sign == -row.amount.sign &&
        p.cost == null &&
        p.price == null &&
        isIn(p.account),
  );
  final there = find((account) => account == other.account);
  return there.isNotEmpty ? there : find(open.contains);
}

/// The transactions of [a] and [b] as the two sides of a conversion.
///
/// What is on its way is what arrived in the end, in its own currency, so that nothing is left of
/// it. The side that paid has what was paid for it as the price.
(Transaction, Transaction) asConversion(
  BankRow a,
  BankRow b, {
  required String inTransit,
  required Set<String> open,
}) {
  Decimal amountOf(BankRow row, Iterable<Posting> part) => part.isEmpty
      ? row.own.number!.abs()
      : part.fold(Decimal.zero, (sum, p) => sum + p.number!).abs();
  final paid = convertedIn(a, b, open).toList(), got = convertedIn(b, a, open).toList();
  final arrived = amountOf(b, got);
  Transaction side(BankRow row, BankRow other, List<Posting> part, Posting onItsWay) => asLinked(
    row,
    other,
    // A person who says that it was a conversion says so of all of it.
    part.isEmpty
        ? [row.own, onItsWay]
        : [
            for (final p in row.entry.postings)
              if (identical(p, part.first)) onItsWay else if (!part.contains(p)) p,
          ],
    inTransit: inTransit,
    open: open,
  );
  final price = PriceSpec(number: amountOf(a, paid), currency: a.currency, total: true);
  return (
    side(a, b, paid, Posting(inTransit, number: arrived, currency: b.currency, price: price)),
    side(b, a, got, Posting(inTransit, number: -arrived, currency: b.currency)),
  );
}

/// A posting in transit once its money isn't there any more, but in [account]. What was to become
/// another currency never did.
Posting outOfTransit(Posting p, String Function(Decimal? number) account) => switch (worthOf(p)) {
  final paid? => Posting(account(paid), number: paid, currency: p.price!.currency),
  null => changedPosting(p, account: account(p.number)),
};
