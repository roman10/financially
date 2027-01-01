import '../bank/app_accounts.dart';
import '../booking/booked.dart';
import '../model.dart';
import 'units.dart';

/// Whether an account holds what a person has or owes.
bool isOwnAccount(String account) =>
    account.startsWith('Assets:') || account.startsWith('Liabilities:');

extension UnsaidMoney on BookedTransaction {
  /// The money of a trade, if a file didn't say which account it left or came to. See
  /// [moneyToReview].
  BookedPosting? get unsaidMoney {
    if (!isTrade || postings.any((p) => !p.isUnits && isOwnAccount(p.account))) return null;
    final units = postings.where((p) => p.isUnits && isOwnAccount(p.account));
    final account = moneyToReview(isSale: units.any((p) => p.number.isNegative));
    return postings
        .where((p) => p.account == account)
        .fold<BookedPosting?>(
          null,
          (most, p) => most == null || p.number.abs() > most.number.abs() ? p : most,
        );
  }
}

extension GivenUnits on Transaction {
  /// The posting that says as what income units came that nobody paid for. It can still be to review:
  /// then nobody knows whether somebody paid.
  ///
  /// Null if units left, if an account of the person's own paid, or if several postings say it.
  Posting? get givenAs {
    if (!isTrade) return null;
    Posting? found;
    for (final posting in postings) {
      final Posting(:account, :number, :isUnits) = posting;
      if (isUnits ? number?.isNegative ?? true : isOwnAccount(account)) return null;
      if (!account.startsWith('Income:')) continue;
      if (found != null) return null;
      found = posting;
    }
    return found;
  }
}
