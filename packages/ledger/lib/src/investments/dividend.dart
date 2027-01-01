import '../bank/app_accounts.dart';
import '../booking/booked.dart';
import '../decimal.dart';
import '../model.dart';
import 'units.dart';
import 'unsaid_money.dart';

/// What an investment paid, in money or in more units of itself.
class Dividend {
  const Dividend(this.entry, this.amount, this.currency, {this.into});
  final Transaction entry;

  /// Before any tax on it that the transaction has apart. Negative if it was taken back.
  final Decimal amount;
  final String currency;

  /// The account that got it. Null if none of the person's own did.
  final String? into;
}

/// The dividends in [transaction], one for each currency, with the units that it is about.
List<(Dividend, Set<String> units)> dividendsIn(BookedTransaction transaction) {
  final entry = transaction.entry;
  if (entry is! Transaction) return const [];
  final sums = <String, Decimal>{};
  for (final BookedPosting(:account, :number, :currency, :lot) in transaction.postings) {
    if (lot != null || !_isDividend(account)) continue;
    // What comes from an income account is below zero there.
    sums[currency] = (sums[currency] ?? Decimal.zero) - number;
  }
  if (sums.isEmpty) return const [];
  final own = transaction.postings.where((p) => isOwnAccount(p.account));
  final into = own.firstOrNull?.account;
  final units = {
    for (final posting in own)
      if (posting.isUnits) posting.currency,
  };
  return [
    for (final MapEntry(key: currency, value: amount) in sums.entries)
      if (!amount.isZero) (Dividend(entry, amount, currency, into: into), units),
  ];
}

/// `Income:Dividends`, and the ways people write it for each investment, such as
/// `Income:Broker:KITE:Dividends`.
bool _isDividend(String account) =>
    account.startsWith('Income:') &&
    account.split(':').any((part) => _names.contains(part.toLowerCase()));

final _names = {'dividend', dividendIncome.split(':').last.toLowerCase()};

/// Finds the investment that paid a dividend, by what the transaction says.
class Payers {
  /// [names] has what people call an investment, by its code.
  Payers(Iterable<String> codes, Map<String, String> names)
    : _known = [
        for (final code in {...codes})
          (code: code, words: [_wordsOf(code), if (names[code] case final name?) _wordsOf(name)]),
      ];
  final List<({String code, List<String> words})> _known;

  /// Null if it doesn't say, or if it can be about several. A longer name counts before a shorter
  /// one that is in it, such as “Kite Fund Asia” and “Kite Fund”.
  String? of(Transaction entry) {
    final written = {
      for (final Posting(:account) in entry.postings)
        if (_isDividend(account)) ...account.split(':'),
    };
    final inAccount = _known.where((one) => written.contains(one.code));
    if (inAccount.length == 1) return inAccount.single.code;
    final text = _wordsOf([?entry.payee, ?entry.narration].join(' '));
    var most = 0;
    final found = <String>{};
    for (final (:code, :words) in _known) {
      for (final name in words) {
        if (name.length < most || !text.contains(name)) continue;
        if (name.length > most) found.clear();
        most = name.length;
        found.add(code);
      }
    }
    return found.length == 1 ? found.single : null;
  }

  /// In capitals, with one space around each word, so that only whole words are found.
  static String _wordsOf(String text) => ' ${text.toUpperCase().split(_gaps).join(' ').trim()} ';
  static final _gaps = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
}
