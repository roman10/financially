import '../change_store.dart';
import '../day.dart';
import '../model.dart';
import '../statement.dart';

/// What came of importing bank files.
class StatementImport {
  const StatementImport({required this.batch, required this.files, required this.problems});

  /// Null when nothing had to be saved.
  final Batch? batch;

  /// In the order given.
  final List<FileImport> files;

  /// Problems between files, such as two that give different balances for one day. Those of a
  /// single file are in [FileImport.problems].
  final List<Problem> problems;
}

class FileImport {
  const FileImport({
    required this.id,
    required this.name,
    required this.added,
    required this.alreadyThere,
    required this.problems,
  });

  /// The same for the same bytes, whatever the file is called.
  final String id;
  final String name;

  /// Rows no earlier file showed, and rows one did.
  final int added, alreadyThere;

  /// What the reader of the file found, and rows that no transaction could be made from.
  final List<Problem> problems;
}

/// What is known of one bank account in one currency.
class BankAccountState {
  const BankAccountState({
    required this.account,
    required this.name,
    required this.currency,
    required this.first,
    required this.last,
    required this.rows,
    required this.onlyTrades,
    required this.openingKnown,
    required this.hasOldUnits,
    this.isLoan = false,
  });
  final BankAccount account;

  /// What it is called in the ledger now.
  final String name;
  final String currency;

  /// The days of its earliest and latest row. Null if no file has a row for it.
  final Day? first, last;

  /// Different rows, however many files show them.
  final int rows;

  /// Whether it has only shown trades, so that it holds units and no money. [currency] is then what
  /// they were priced in, and there is no balance to give.
  final bool onlyTrades;

  /// Whether there is a balance to work out from what it held before the first row. If not, its
  /// balance only counts the rows, until [Ledger.setBalance] gives one.
  final bool openingKnown;

  /// Whether some of its trades are in units from before a share split, so that the units it holds
  /// are wrong.
  final bool hasOldUnits;

  /// Whether it is a loan of which the files only say what is owed. It never gets rows, so the app
  /// works out the interest.
  final bool isLoan;
}

/// A transfer between two bank accounts, or money that was changed from one currency to another,
/// which can be in one account. It stays two transactions, as [inTransit] explains, so show them as
/// one.
class Transfer {
  const Transfer({required this.from, required this.to, required this.reason, this.named});

  /// The ids of the transaction that money leaves by, and of the one it arrives by.
  final String from, to;
  final MatchReason reason;

  /// Where the bank's text has the number of the other account. Null unless that is the [reason].
  final NamedNumber? named;
}

/// The number of one account in the bank's text for a row of another.
typedef NamedNumber = ({
  /// Of the transaction with that text.
  String entryId,

  /// What it says, in capitals and without hyphens: all of the number or the end of it, and there can
  /// be more before it.
  String word,

  /// All of the number that was meant, in capitals.
  String number,
});

/// A transaction that a person entered, and the bank's row for the same money. The row counts and
/// has taken over what the person wrote. The other is kept but isn't in [Ledger.entries].
class TypedMatch {
  const TypedMatch({required this.typed, required this.row, required this.reason});

  /// The ids of both. [Ledger.entry] finds either.
  final String typed, row;
  final MatchReason reason;
}

/// Why two entries were matched.
enum MatchReason {
  /// A person said that they are the same.
  said,

  /// A person wrote the transaction, or where its money went, and only this row fits that.
  written,

  /// The bank's text for one names the number of the other's account.
  number,

  /// The bank's text for one names where the other's account is, such as its bank.
  place,

  /// They are in different currencies, and the bank gives both the same reference.
  reference,

  /// They are in different currencies, and the bank's row for one names the amount of the other.
  amount,
}

/// Something that only a person can tell. Answer it with [Ledger.sayTheSame] for one of the
/// [candidates], or with [Ledger.sayNotTheSame] for all of them.
///
/// No entry is what two questions are about, and none is a candidate in one and what another is
/// about.
class MatchQuestion {
  const MatchQuestion(this.kind, {required this.about, required this.candidates});
  final MatchKind kind;

  /// The id of an entry, and those of the entries that may go with it, by day.
  final String about;
  final List<String> candidates;
}

enum MatchKind {
  /// Which one is the other side of a transfer?
  transfer,

  /// Which one is the same purchase or payment, entered by a person and shown by the bank? Either
  /// can be what the question is about.
  typed,
}
