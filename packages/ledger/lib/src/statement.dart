import 'dart:typed_data';

import 'day.dart';
import 'decimal.dart';
import 'investments/events/split.dart';
import 'model.dart';

/// A bank's file once it has been read, before anything is saved.
class StatementFile {
  const StatementFile({
    required this.name,
    required this.bytes,
    required this.format,
    required this.statements,
    this.problems = const [],
    this.password,
  });

  /// What to call it: its place in the folder that was imported.
  final String name;
  final Uint8List bytes;

  /// The id of the format that read it.
  final String format;

  /// One for each account and currency in the file.
  final List<Statement> statements;

  /// Rows that couldn't be read, with the code [unreadRow] and their line, and anything else in the
  /// file a person should know of. A row is never dropped silently.
  final List<Problem> problems;

  /// What opens it, if it is locked. It is kept with the file, or nothing could show it later.
  final String? password;

  static const unreadRow = 'unreadable-row';

  /// The file has units from before a share split, and doesn't say how many there are since then.
  static const oldUnits = 'old-units';

  /// Codes of problems that stay for as long as the file is held, because it makes what an account
  /// shows wrong.
  static const lasting = {unreadRow, oldUnits};
}

/// What one file says about one account in one currency.
class Statement {
  const Statement({
    required this.account,
    required this.currency,
    required this.rows,
    this.stated = const [],
    this.holdings,
    this.splits = const [],
    this.undated,
    required this.proof,
    this.missing,
    this.opening,
    this.closing,
    this.isLoan = false,
  });

  final BankAccount account;
  final String currency;

  /// Oldest first.
  final List<StatementRow> rows;

  /// Balances the bank gives. Only those whose day is certain.
  final List<StatedBalance> stated;

  /// What it held in investments, if the file says so.
  final StatedHoldings? holdings;

  /// The share splits that it tells of.
  final List<StatedSplit> splits;

  /// A balance the bank gives without saying the day: what the account held at some moment after
  /// the last of [rows].
  final Decimal? undated;
  final Proof proof;

  /// With [Proof.doesNotAddUp], what would have to be added to the rows to reach the bank's
  /// balance.
  final Decimal? missing;

  /// What the account held before and after all [rows], as the bank says it, for showing how they add
  /// up. The day can be uncertain, so nothing is worked out from them. They aren't saved, so a
  /// statement that comes from the ledger has none.
  final Decimal? opening, closing;

  /// Whether this is a loan and the file only says what is owed, so that the ledger has to work out
  /// the interest.
  final bool isLoan;

  /// The same, as what the file says about [account].
  Statement of(BankAccount account) => Statement(
    account: account,
    currency: currency,
    rows: rows,
    stated: stated,
    holdings: holdings,
    splits: splits,
    undated: undated,
    proof: proof,
    missing: missing,
    opening: opening,
    closing: closing,
    isLoan: isLoan,
  );
}

/// Whether the rows in a file lead to the balance the bank gives in that file.
enum Proof {
  /// They do.
  addsUp,

  /// The bank gives a balance, but not enough to check the rows in this file alone.
  unproven,

  /// The bank gives no balance.
  noBalance,

  /// They don't.
  doesNotAddUp,
}

/// An account as the bank knows it.
class BankAccount {
  const BankAccount({
    required this.bank,
    required this.number,
    required this.ledgerAccount,
    this.label = '',
  });

  /// Shared by every format of one bank, so an account keeps its identity when a layout changes.
  final String bank;

  /// Letters and digits only. Empty if the file doesn't say.
  final String number;

  /// Where it belongs in the ledger, such as `Liabilities:UOB:Card`. The ledger adds the last
  /// four characters of [number].
  final String ledgerAccount;

  /// What a person calls it, if its files give no [number] and it isn't the only one of its kind.
  /// It tells the account apart for good, so it isn't the name on screen, which can change. Empty for
  /// the first one, which needs none.
  final String label;
}

/// One row of a file. It never changes after it's read.
class StatementRow {
  const StatementRow({
    required this.line,
    int? endLine,
    this.places = const [],
    required this.day,
    this.purchased,
    required this.amount,
    required this.text,
    this.reference,
    this.foreign,
    this.trade,
    this.isOwnMoney = false,
  }) : endLine = endLine ?? line;

  /// Its lines in the file, counted from 1. In a PDF they count on through all pages, so they only
  /// give the order, and [places] says where it is.
  final int line, endLine;

  /// Every piece of a PDF that it was read from, in reading order. Empty for other files, and for a
  /// row that comes from the ledger, which has them in the row's evidence.
  final List<PagePlace> places;

  /// The day the bank counts it from. On a card, that is the posting date if the file has one.
  final Day day;

  /// The day of the purchase, if the file gives it and it differs from [day].
  final Day? purchased;

  /// The change to what the account holds: money in is positive, and a card purchase is negative.
  /// For a [trade], the money it cost (negative) or brought in, or null if the file doesn't say.
  final Decimal? amount;

  /// Everything the bank wrote about it, with runs of spaces made single.
  final String text;
  final String? reference;

  /// The amount in the currency of the purchase.
  final AmountValue? foreign;
  final Trade? trade;

  /// Whether the bank says that the money went to another account of the same person or business, or
  /// came from one, without saying which. A payment service does for what it pays out.
  final bool isOwnMoney;
}

/// Some text on a page of a PDF. [left], [top], [right] and [bottom] are parts of the width and height
/// of the page as it's shown, counted from its top left corner, so they hold at any zoom.
class PagePlace {
  const PagePlace({
    required this.page,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.text,
  });

  /// Counted from 1.
  final int page;
  final double left, top, right, bottom;

  /// What was read there. If something else is there later, the place is wrong.
  final String text;

  Map<String, Object?> toJson() => {
    'page': page,
    'box': [left, top, right, bottom],
    'text': text,
  };
}

/// Units of an investment that arrived in an account or left it.
class Trade {
  const Trade({
    required this.commodity,
    required this.quantity,
    this.price,
    this.isPaidHere = false,
    this.givenBy,
    this.name,
    this.heldIn,
  });

  /// Valid as a Beancount currency.
  final String commodity;

  /// What a person calls it, if the file says more than [commodity].
  final String? name;

  /// Negative if they left.
  final Decimal quantity;

  /// For one unit, in the currency of the statement.
  final Decimal? price;

  /// Whether the money for it left the same account, or came into it. Otherwise it is from another
  /// account, and the file doesn't say which.
  final bool isPaidHere;

  /// Null if they were bought or left, or if the file doesn't say.
  final GivenBy? givenBy;

  /// Where the units are, if the file says that another account has them than the one it is about. It
  /// is as in [BankAccount.ledgerAccount], so there can be several such accounts.
  final String? heldIn;
}

/// Who gave units that a person didn't pay for.
enum GivenBy {
  /// An employer, as a part of what somebody earns.
  employer,

  /// The investment itself, as a dividend.
  dividend,
}

/// A share split that a file tells of.
class StatedSplit {
  const StatedSplit(this.split, {this.isInRows = false});
  final Split split;

  /// Whether the rows from before it are already in the units that there are since. Most banks leave
  /// them as they were.
  final bool isInRows;
}

/// The investments that the bank says an account held at the end of [day].
class StatedHoldings {
  const StatedHoldings(this.day, this.all, {this.isComplete = true});
  final Day day;

  /// Each commodity once.
  final List<StatedHolding> all;

  /// Whether there was nothing else.
  final bool isComplete;
}

/// How much of a [commodity] an account held, and what all of it was [worth] in the currency of the
/// statement. That is zero if the bank doesn't know.
class StatedHolding {
  const StatedHolding({
    required this.commodity,
    required this.units,
    required this.worth,
    this.name,
    this.cost,
    this.ownCode,
  });

  /// As in [Trade], unless the bank only gives its [ownCode]. Then it is made of that.
  final String commodity;
  final String? name;
  final Decimal units, worth;

  /// What was paid for all of it, with every fee. Null if the bank doesn't say.
  final Decimal? cost;

  /// What only this bank calls it, such as in the text of a row that paid for it. Null if [commodity]
  /// is what others call it too.
  final String? ownCode;
}

/// What the bank says the account held at the start of [day], before any row of that day. Money
/// owed is negative.
class StatedBalance {
  const StatedBalance(this.day, this.amount);
  final Day day;
  final Decimal amount;
}
