import 'package:importer/importer.dart' show Labels;

import '../agents/deeds.dart' show AgentDeedKind;
import '../files/table_file.dart';
import 'days.dart';
import 'period.dart';
import 'whose.dart';

/// A screen and what it shows. Screens open one another with these, and a number can carry the one
/// that shows what it is made of.
sealed class Place {
  const Place();
}

final class OverviewPlace extends Place {
  const OverviewPlace({
    this.month,
    this.period = const LastYears(1),
    this.isTable = false,
    this.whose = const Everyone(),
  });

  /// The month it is about. Null is the last one that most accounts have files for.
  final Month? month;

  /// The months that the chart and the table of the net worth have.
  final Period period;

  /// Whether the net worth of each month is in a table instead of a chart.
  final bool isTable;
  final Whose whose;

  /// The same about somebody else.
  OverviewPlace of(Whose whose) =>
      OverviewPlace(month: month, period: period, isTable: isTable, whose: whose);
}

/// What came in, what went out and what there is, over several months.
final class ReportsPlace extends Place {
  const ReportsPlace({
    this.kind = ReportKind.cash,
    this.span = ReportSpan.twelve,
    this.back = 0,
    this.whose = const Everyone(),
    this.isCompared = false,
    this.month,
    this.cell,
    this.entryId,
  });
  final ReportKind kind;
  final ReportSpan span;

  /// How many spans before the newest one it is about.
  final int back;
  final Whose whose;

  /// Whether the year before is beside it.
  final bool isCompared;

  /// The month that is chosen in the chart. Null is all of them.
  final Month? month;

  /// The amount that is open, to show what it is made of.
  final ReportCell? cell;

  /// Which of the transactions in [cell] is chosen. Null is the first one.
  final String? entryId;
}

enum ReportKind {
  cash('Cash flow'),
  income('Income'),
  assets('Net worth');

  const ReportKind(this.title);
  final String title;
}

enum ReportSpan {
  three('3 months'),
  year('Year'),
  twelve('12 months');

  const ReportSpan(this.title);
  final String title;
}

/// What a line of a report is about. [key] is a category, or the name of a kind of account.
typedef ReportLine = ({ReportLineKind kind, String key});

enum ReportLineKind { cameIn, cpf, wentOut, holds }

/// One line in one month, or in all months of the report if [month] is null.
typedef ReportCell = ({ReportLine line, Month? month});

/// What a financial year of a business still needs, and the files about it for an accountant.
final class YearEndPlace extends Place {
  const YearEndPlace({this.year});

  /// As a `FinancialYear` counts them. Null is the last one that is over, or almost.
  final int? year;
}

/// Every account and what it is worth.
final class AccountsPlace extends Place {
  const AccountsPlace({this.account, this.whose = const Everyone(), this.month});

  /// The one that is open. On a phone it has a page of its own, and on the Mac null is the first one.
  final String? account;
  final Whose whose;

  /// The month it is about. Null is the last one that most accounts have files for.
  final Month? month;
}

/// Every account with the people it belongs to, to say whose each is.
final class OwnersPlace extends Place {
  const OwnersPlace();
}

final class ReviewPlace extends Place {
  const ReviewPlace({this.month, this.entryId}) : isEverywhere = false;

  /// The questions of all months at once.
  const ReviewPlace.everywhere({this.entryId}) : month = null, isEverywhere = true;
  final bool isEverywhere;

  /// The month being worked on. Null is the newest one with questions.
  final Month? month;

  /// The question about this entry. Null is the first one.
  final String? entryId;
}

final class TransactionsPlace extends Place {
  const TransactionsPlace({
    this.filter = const TransactionFilter(),
    this.entryId,
    this.isAdding = false,
    this.line = '',
  });
  final TransactionFilter filter;

  /// The transaction that is chosen.
  final String? entryId;

  /// Whether the line for a new entry is open.
  final bool isAdding;

  /// What is in that line when it opens. Only phones fill it in.
  final String line;
}

final class FilesPlace extends Place {
  const FilesPlace({
    this.fileId,
    this.line,
    this.toLabel,
    this.guessed,
    this.isReread = false,
    this.isNotIn = false,
    this.isToShare = false,
  }) : isImport = false;

  /// The import that runs, or what came of the last one. Only a phone has a page for that.
  const FilesPlace.import()
    : fileId = null,
      line = null,
      toLabel = null,
      guessed = null,
      isReread = false,
      isNotIn = false,
      isToShare = false,
      isImport = true;
  final String? fileId;

  /// The row of the file that is chosen, by its first line there.
  final int? line;

  /// A file that no format fits, whose columns are being labelled. It isn't in the ledger: nothing
  /// about it is saved before the person keeps the format.
  final TableFile? toLabel;

  /// What the app had made of it, if that is where the person begins.
  final Labels? guessed;

  /// Whether it shows what is different in the files that the app read again by itself. The list of
  /// files is there if nothing is.
  final bool isReread;

  /// Whether it shows what isn't in the ledger yet of what the app was given. The list of files is there
  /// if nothing is missing.
  final bool isNotIn;

  /// Whether it shows the format that read the file, for giving that to others.
  final bool isToShare;
  final bool isImport;
}

final class PricesPlace extends Place {
  const PricesPlace({this.code});

  /// What is open there, such as `BEDOK-FLAT`.
  final String? code;
}

/// What was gained with shares, funds and the like.
final class InvestmentsPlace extends Place {
  const InvestmentsPlace({this.code});

  /// The one that is open.
  final String? code;
}

/// The phones that share the ledger.
final class DevicesPlace extends Place {
  const DevicesPlace();
}

/// The AI apps that may ask about the ledger, and the record of what each did.
final class AgentsPlace extends Place {
  const AgentsPlace({this.agentId, this.deed, this.of, this.kind, this.count = more});

  /// The agent that is chosen, to say what it may do. Null is the first one.
  final String? agentId;

  /// The line of the record that is chosen instead, by its number.
  final int? deed;

  /// What the record is filtered by: the id of an agent, and what was done. Null is all.
  final String? of;
  final AgentDeedKind? kind;

  /// How many lines of it to show at most, and how many [more] at a time.
  final int count;
  static const more = 100;
}

/// Which transactions to show. Those that fit everything given.
final class TransactionFilter {
  const TransactionFilter({
    this.account,
    this.category,
    this.period,
    this.payeeOf,
    this.isUnsorted = false,
    this.search = '',
    this.whose = const Everyone(),
    this.isAsInReport = false,
  });

  /// An account of the person's own, or a category, with everything under it. The category
  /// `Expenses` is all spending.
  final String? account, category;

  /// Null is any day.
  final MonthRange? period;

  /// Only what was with the same payee as the transaction with this id.
  final String? payeeOf;

  /// Only what nobody has said the purpose of.
  final bool isUnsorted;
  final String search;

  /// Only what somebody paid or got, with their part of what they share.
  final Whose whose;

  /// Whether what isn't sorted counts under the [category] that is surely proposed for it, as it
  /// does in a report and on the first screen.
  final bool isAsInReport;

  bool get isEmpty => this == const TransactionFilter();

  Object get _given =>
      (account, category, period, payeeOf, isUnsorted, search, whose, isAsInReport);
  @override
  bool operator ==(Object other) => other is TransactionFilter && other._given == _given;
  @override
  int get hashCode => _given.hashCode;
}
