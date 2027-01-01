/// Where the other side of a row goes until a person or a match says what it is.
const expensesToReview = 'Expenses:To-Review', incomeToReview = 'Income:To-Review';

/// Which of these has the money of a trade, if a file doesn't say what account it left or came to. The
/// largest amount there is that money, as a fee can be there too. What was gained or lost by a sale
/// never is.
String moneyToReview({required bool isSale}) => isSale ? expensesToReview : incomeToReview;

/// Where what an account held before its first row comes from.
const openingBalances = 'Equity:Opening-Balances';

/// What is left over because a cost can't be divided exactly, such as after a share split. Far less
/// than a cent.
const rounding = 'Equity:Rounding';

/// Money on its way from one bank account to another.
///
/// A transfer has a row at each bank, and it stays two transactions, also once the rows are paired.
/// Both then have this account as their other side, and both have the same link.
///
/// Why not make one transaction of them? It could have only one day, and the rows often have two.
/// Each bank's balance is only right on the day of its own row, so one of the two would fail its
/// check on every day in between. It would also have to be taken apart when one import is undone,
/// when the other side turns out to be another row, or when a person had already written something
/// about either. As two, each keeps its id, its day, the file that shows it and what people did to
/// it, and only its other side changes.
///
/// Nothing is lost on the way either: what has left one bank and not arrived at the other is here,
/// so it counts on every day. The account is empty again when both sides have arrived.
///
/// Money that is changed into another currency is the same: one row pays in one currency, and one
/// gets the other. What is on its way is then what arrived, and the side that paid has what it paid
/// as the price: `37.00 USD @@ 50.00 SGD`. So each transaction balances by itself, the account is
/// empty again in every currency, and the rate is known.
const inTransit = 'Assets:In-Transit';

/// The person's own accounts that no file here is about: this one while nobody has said which it is, and
/// those under it with the name of the bank, such as `Assets:Elsewhere:Wise`.
///
/// Money that went there is neither spent nor on its way, and nobody knows how much of it is left, so
/// what is in these accounts is no balance. Once a file has the row for the other side, the two are a
/// transfer like any other.
const elsewhere = 'Assets:Elsewhere';
bool isElsewhere(String account) => account == elsewhere || account.startsWith('$elsewhere:');

/// The account of a person's own at the bank with this [name], which no file here is about. Null if a
/// name can't be made of it, such as for `?`.
String? elsewhereAt(String name) {
  final words = [
    for (final word in _letters.allMatches(name.replaceAll(RegExp("['’]"), ''))) word[0]!,
  ];
  if (words.isEmpty) return null;
  return '$elsewhere:${[for (final word in words) word[0].toUpperCase() + word.substring(1)].join('-')}';
}

final _letters = RegExp(r'[\p{L}\p{Nd}]+', unicode: true);

/// The accounts that the app opens by itself.
const appAccounts = [openingBalances, expensesToReview, incomeToReview, inTransit, elsewhere];

/// Where the interest on a loan goes until a person files it under something else.
const loanInterest = 'Expenses:Loan-Interest';

/// Where what was gained or lost by selling investments goes, before fees, and what a trade cost in
/// addition.
const capitalGains = 'Income:Capital-Gains', tradeFees = 'Expenses:Fees';

/// Where units of an investment come from that nobody paid for. What an employer gives is apart from
/// a salary, because no money comes with it.
const vestedShares = 'Income:Vested-Shares', dividendIncome = 'Income:Dividends';
