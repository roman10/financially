import 'package:ledger/ledger.dart';

import '../files/held.dart';
import '../files/not_in.dart';
import '../ledger/company.dart';
import '../ledger/kind.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/held.dart';
import '../overview/overview.dart' show newestMonth;
import '../reports/flows.dart';
import '../reports/report.dart';
import '../reports/report_words.dart';
import '../review/alike.dart';
import '../review/owners.dart';
import '../review/proposed.dart';
import '../review/review.dart' show whereToReview;
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../shared/words.dart';
import '../transactions/sides.dart';

/// Something in the way of a finished year, and where a person puts it right.
class YearIssue {
  const YearIssue(this.title, this.detail, this.opens, {required this.action});
  final String title, detail;
  final Place opens;

  /// What pressing it does, in a word or two.
  final String action;
}

/// One of the things that have to be right in a year, with what isn't yet.
class YearCheck {
  const YearCheck(this.title, this.issues, {required this.done});
  final String title;
  final List<YearIssue> issues;

  /// What is so if there are no [issues].
  final String done;
  bool get isDone => issues.isEmpty;
}

/// What an accountant has to hear from the person, because no bank file says it.
const notInBankFiles = [
  (
    'Unpaid invoices and bills',
    'What customers still owed the company on the last day, and what it still owed others.',
  ),
  (
    'Equipment',
    'Computers and other things that last for years. They count as a cost on the day they were paid '
        'for, without any depreciation.',
  ),
  ('Stock', 'What the company had bought to sell, and still had on the last day.'),
  ('Tax', 'What is owed for the year. Only what was already paid is a cost here.'),
];

/// Something that a year came to. [note] says why that can still change a lot, if it can.
typedef YearFigure = ({String name, String amount, String? note, Place? opens});

/// How much of the income and costs of [report] is in no category yet, in percent. Null if that is so
/// little that the profit is about right: a tenth at most, and less than the profit itself.
int? unsortedPart(Report report) {
  var all = Decimal.zero, unsorted = Decimal.zero;
  for (final row in [...report.cameIn, ...report.wentOut]) {
    final size = row.total.abs();
    all += size;
    if (row.isUnsorted) unsorted += size;
  }
  if (all.isZero) return null;
  // Not all of it, as long as anything is sorted.
  final hundred = Decimal.parse('100');
  var percent = 100;
  while (percent > 0 && all * Decimal.parse('$percent') > unsorted * hundred) {
    percent--;
  }
  final profit = report.keptOf(report.all).abs();
  return percent >= 10 || percent >= 1 && unsorted > profit ? percent : null;
}

/// What a profit is called, with [unsorted] from [unsortedPart].
String profitName(int? unsorted, {bool isLoss = false}) => switch (isLoss ? 'loss' : 'profit') {
  final name when unsorted != null => 'Provisional $name',
  final name => capital(name),
};
String unsortedNote(int percent) => percent == 100
    ? 'No income or cost is sorted yet'
    : '$percent% of income and costs isn’t sorted yet';

/// Whether a financial year of a business is ready for its accountant, and what it came to.
class YearEnd {
  const YearEnd({
    required this.year,
    required this.name,
    required this.whole,
    required this.covered,
    required this.isOver,
    required this.canGoEarlier,
    required this.canGoLater,
    required this.currency,
    required this.isCurrencyChosen,
    required this.checks,
    required this.figures,
    required this.transactions,
    required this.files,
    required this.locked,
    required this.elsewhere,
  });

  /// As a [FinancialYear] counts them, and as it is called: `2030` or `FY2030`.
  final int year;
  final String name;

  /// All of its months, and those that the ledger has something of so far.
  final MonthRange whole, covered;

  /// Whether its last day is in the past.
  final bool isOver;
  final bool canGoEarlier, canGoLater;

  /// What totals are in, and whether somebody chose that.
  final String currency;
  final bool isCurrencyChosen;
  final List<YearCheck> checks;

  /// What the year came to: its profit, its net assets and its cash.
  final List<YearFigure> figures;

  /// How many there are in the year, as [journalOf] counts them.
  final int transactions;

  /// How many files of banks are about it and can be given away with it, and how many of them only open with
  /// a password.
  final int files, locked;

  /// How many are about it, but only on another device so far.
  final int elsewhere;

  int get issues => checks.fold(0, (sum, check) => sum + check.issues.length);
  bool get isReady => issues == 0 && isOver;

  /// `1 April 2029 to 31 March 2030`
  String get days =>
      '${whole.first.first.long} ${whole.first.year} to ${whole.last.last.long} ${whole.last.year}';

  /// Whether it can be handed over, in a few words, and what that depends on.
  ({String title, String text}) get answer => (
    title: isReady
        ? '$name is ready for your accountant'
        : issues == 0
        ? 'All of $name so far is in order'
        : '${counted(issues, 'thing')} to put right in $name',
    text: isReady
        ? 'No bank file is missing, the balances add up, and everything is sorted.'
        : [
            if (!isOver) 'It ends on ${whole.last.last.full}, so more is still to come.',
            if (issues > 0)
              'You can save the files before that. They say what is still open.'
            else
              'Come back once the last bank files are in.',
          ].join(' '),
  );
}

/// The year that a [YearEndPlace] is about: [wanted] if the ledger has something of it. Null if it has
/// nothing at all.
({int year, int first, int last})? yearToEnd(LedgerNow now, int? wanted, {required Day today}) {
  final first = firstMonth(now), newest = newestMonth(now, today);
  if (first == null || newest == null) return null;
  final financial = now.financialYear;
  final oldest = financial.of(first), latest = financial.of(today.month);
  if (latest < oldest) return null;
  // In its last month a year is worth looking at already. One that nothing is in isn't.
  final isAlmostOver = financial.isLast(today.month);
  final over = isAlmostOver ? latest : latest - 1, known = financial.of(newest);
  final usual = (over < known ? over : known).clamp(oldest, latest);
  return (year: (wanted ?? usual).clamp(oldest, latest), first: oldest, last: latest);
}

/// The files of banks with something of [period] in them. A Beancount file isn't one.
List<HeldFile> filesIn(LedgerNow now, MonthRange period) =>
    [
      for (final file in HeldFiles.of(now).byId.values)
        if (!file.isBeancount)
          if (file.days ?? _daysOf(file.month) case (final first, final last))
            if (first.compareTo(period.last.last) <= 0 &&
                (_later(last, file.month?.first) ?? last).compareTo(period.first.first) >= 0)
              file,
    ]..sort((a, b) {
      final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      if (byTitle != 0) return byTitle;
      final byMonth = (a.month ?? '').compareTo(b.month ?? '');
      return byMonth != 0 ? byMonth : a.id.compareTo(b.id);
    });

/// Everything booked in [period], in the order of its days, with what is one transaction for a person
/// together: both sides of a transfer, or a trade and the bank's row for its money. Each side has a day of
/// its own, so if only one of them is in [period], it is by itself.
List<List<BookedTransaction>> journalOf(LedgerNow now, MonthRange period) {
  final sides = Sides.of(now), found = <List<BookedTransaction>>[];
  final waiting = <String, List<BookedTransaction>>{};
  for (final booked in now.ledger.book.transactions) {
    if (!period.has(booked.day)) continue;
    final id = booked.entry.id;
    if (waiting.remove(id) case final first?) {
      // On one day, what left comes before what arrived.
      first.insert(sides[id!]!.isFrom && first.single.day == booked.day ? 0 : 1, booked);
      continue;
    }
    final together = [booked];
    found.add(together);
    if (id == null) continue;
    if (sides[id]?.partner?.entry.id case final other?) waiting[other] = together;
  }
  return found;
}

(Day, Day)? _daysOf(Month? month) => month == null ? null : (month.first, month.last);

/// A bill has the day it was made, which can be after its last row.
Day? _later(Day a, Day? b) => b == null || a.compareTo(b) >= 0 ? a : b;

/// Null for a household, and for a business with nothing in its ledger.
class YearEndQuery extends LedgerQuery<YearEnd?> {
  const YearEndQuery({this.year, required this.today});
  final int? year;
  final Day today;
  @override
  Object? get given => (year, today);

  @override
  YearEnd? answer(LedgerNow now) {
    if (!isOfCompany(now.ledger)) return null;
    final found = yearToEnd(now, this.year, today: today);
    if (found == null) return null;
    final (:year, :first, :last) = found;
    final made = reportOfYear(now, year, today: today);
    if (made == null) return null;
    final (:report, accounts: _, :wealth, :at) = made;
    final whole = now.financialYear.months(year), period = report.period;
    final ledger = now.ledger, files = filesIn(now, period);
    final here = [
      for (final file in files)
        if (ledger.hasFile(file.id)) file,
    ];
    // The reports only go as far as most files do.
    final newest = newestMonth(now, today)!, latest = now.financialYear.of(newest);
    Place? shownIn(ReportKind kind) => newest.compareTo(period.last) < 0
        ? null
        : ReportsPlace(kind: kind, span: ReportSpan.year, back: latest - year);
    final kept = report.keptOf(report.all), unsorted = unsortedPart(report);
    return YearEnd(
      year: year,
      name: now.financialYear.nameOf(year),
      whole: whole,
      covered: period,
      isOver: whole.last.last.compareTo(today) < 0,
      canGoEarlier: year > first,
      canGoLater: year < last,
      currency: report.currency,
      isCurrencyChosen: chosenCurrency(ledger) != null,
      checks: checksOf(now, report, wealth, at, today: today),
      figures: [
        (
          name: profitName(unsorted, isLoss: kept.isNegative),
          amount: report.cash(kept.abs()),
          note: unsorted == null ? null : unsortedNote(unsorted),
          opens: shownIn(ReportKind.income),
        ),
        (
          name: report.worthName,
          amount: report.cash(report.all.to),
          note: null,
          opens: shownIn(ReportKind.assets),
        ),
        (
          name: 'Cash',
          amount: report.cash(report.cashIn(null).to),
          note: null,
          opens: shownIn(ReportKind.cash),
        ),
      ],
      transactions: journalOf(now, period).length,
      files: here.length,
      locked: here.where((file) => ledger.filePassword(file.id) != null).length,
      elsewhere: files.length - here.length,
    );
  }
}

/// Everything that has to be right about the year of [report], in the order to do it in: what more files
/// bring can change all that comes after it.
///
/// [wealth] and [at] are those of `reportOfYear`.
List<YearCheck> checksOf(
  LedgerNow now,
  Report report,
  Wealth wealth,
  int at, {
  required Day today,
}) => _Checks(now, report, wealth, at, today).all;

class _Checks {
  _Checks(this._now, this._report, this._wealth, this._at, this._today);
  final LedgerNow _now;
  final Report _report;
  final Wealth _wealth;

  /// The index of the last month in those of [_wealth].
  final int _at;
  final Day _today;
  MonthRange get _period => _report.period;

  List<YearCheck> get all => [
    YearCheck('Bank files', [
      ..._missing(),
      ..._elsewhere(),
      ?_notIn(),
      ?_unread(),
    ], done: _filesDone()),
    YearCheck('Balances', [
      ..._unknown(),
      ..._gaps(),
    ], done: 'No balance that a bank gives disagrees with the transactions.'),
    YearCheck('Sorting', [
      ?_unsorted(),
      ?_owners(),
      ?_proposed(),
      ?_matches(),
    ], done: 'Every transaction has a category or an account that it went to.'),
    YearCheck(
      'Rates and prices',
      _unpriced(),
      done: 'Everything could be counted in ${_report.currency}.',
    ),
  ];

  /// Says it if an account was only ever typed in, because then no file can be missing, but none proves it
  /// either.
  String _filesDone() {
    final withFiles = {for (final cover in _now.cover.accounts) cover.state.name};
    final byHand = {
      for (final Pile(:account, :isUnits) in _wealth.at(_at))
        if (!isUnits && !withFiles.contains(account))
          if (account != inTransit && account != cashAccount && account != loanFromOwner)
            _now.names.of(account),
    }.toList()..sort();
    return [
      if (withFiles.isNotEmpty) 'Every account with files has one for each month that is over.',
      if (byHand.isNotEmpty)
        '${listedUpTo(3, byHand)} ${byHand.length == 1 ? 'has' : 'have'} no bank file at all, so '
            'nothing proves what was typed in.'
      else if (withFiles.isEmpty)
        'No bank file is in.',
    ].join(' ');
  }

  /// What an account is called, with the currency if it has several.
  String _nameOf(AccountCover cover) {
    final BankAccountState(:name, :currency) = cover.state;
    final isOnly = _now.cover.accounts.where((one) => one.state.name == name).length == 1;
    return '${_now.names.of(name)}${isOnly ? '' : ' $currency'}';
  }

  /// Accounts without a file, also if nobody has imported anything of them for long. For a year it matters
  /// whether they were closed.
  Iterable<YearIssue> _missing() sync* {
    for (final cover in _now.cover.accounts) {
      final BankAccountState(:name, :currency) = cover.state;
      final months = [
        for (final month in _period.months)
          if (month.last.compareTo(_today) < 0)
            if (cover.inMonth(
                  month,
                  isEmpty: _wealth.isNothing((name, currency), _wealth.months.indexOf(month)),
                ) ==
                Known.noFile)
              month,
      ];
      if (months.isEmpty) continue;
      yield YearIssue(
        '${_nameOf(cover)} has no file for ${_listed(months)}',
        'Add it, so that nothing of the year is left out.',
        const FilesPlace(),
        action: 'Add files',
      );
    }
  }

  /// `March and April 2030`, `January to June 2030`, `5 months`
  String _listed(List<Month> months) {
    final isInARow = months.last - months.first == months.length - 1;
    if (isInARow && months.length > 2) return MonthRange(months.first, months.last).near(_today);
    return months.length > 3
        ? counted(months.length, 'month')
        : listed([for (final month in months) month.near(_today)]);
  }

  /// Accounts that money went to, and that no file is about.
  Iterable<YearIssue> _elsewhere() sync* {
    final accounts = {
      for (final key in _wealth.keys)
        if (isElsewhere(key.$1) && _wealth.isEver(key, to: _at + 1)) key.$1,
    };
    for (final account in accounts) {
      final name = _now.names.of(account);
      yield YearIssue(
        'No file of $name is in',
        'Money went there or came from there, and nobody knows what it holds.',
        AccountsPlace(account: account),
        action: 'See account',
      );
    }
  }

  YearIssue? _notIn() {
    final waiting = notIn(_now), count = countOfFiles(waiting);
    if (count == 0) return null;
    return YearIssue(
      '${counted(count, 'file isn’t', 'files aren’t')} in yet',
      'You gave ${count == 1 ? 'it' : 'them'} to Pursefolk, but nothing of '
          '${count == 1 ? 'it' : 'them'} is counted.',
      const FilesPlace(isNotIn: true),
      action: 'See which',
    );
  }

  YearIssue? _unread() {
    final files = [
      for (final file in filesIn(_now, _period))
        if (file.state == FileState.unread) file,
    ];
    if (files.isEmpty) return null;
    final lines = files.fold(0, (sum, file) => sum + file.unreadLines);
    return YearIssue(
      '${counted(lines, 'line')} couldn’t be read',
      'In ${listedUpTo(3, [for (final file in files) file.fileName])}, so something may be missing.',
      FilesPlace(fileId: files.first.id),
      action: 'Open file',
    );
  }

  Iterable<YearIssue> _unknown() sync* {
    for (final cover in _now.cover.accounts) {
      final first = cover.state.first;
      if (!cover.needsBalance || (first?.compareTo(_period.last.last) ?? 0) > 0) continue;
      yield YearIssue(
        'What ${_nameOf(cover)} holds isn’t known',
        'Its files give no balance. Give one, or it isn’t in the balance sheet.',
        AccountsPlace(account: cover.state.name),
        action: 'Give one',
      );
    }
  }

  Iterable<YearIssue> _gaps() sync* {
    final start = _period.first.first, end = _period.last.last;
    for (final cover in _now.cover.accounts) {
      for (final mismatch in cover.mismatches) {
        final BalanceGap(:from, :to) = mismatch.gap;
        final last = to.addDays(-1);
        // What is missing can be from any day between the two balances.
        final isOfYear = last.compareTo(start) >= 0 && (from == null || from.compareTo(end) <= 0);
        if (mismatch.isOneBalance || !isOfYear) continue;
        yield YearIssue(
          '${_nameOf(cover)} doesn’t add up',
          '${mismatch.describe(_today)}.',
          mismatch.opens,
          action: 'Look',
        );
      }
    }
  }

  late final _sides = [
    for (final side in Sides.of(_now).all)
      if (side.isUnsorted && _period.has(side.entry.day)) side,
  ];
  late final _isSure = Proposed.of(_now);
  bool _isProposed(Side side) => side.purposes.every(
    (put) => !isToReview(put.account) || _isSure.categoryFor(side.entry, put.account) != null,
  );

  /// The months of the year with questions, and where to answer them.
  late final _asked = {
    for (final MapEntry(key: month, value: toAsk) in monthsToAsk(_now).entries)
      if (_period.has(month.first)) month: toAsk,
  };

  /// All at once if there are many months, or else the only one that has questions.
  Place get _review => switch (_asked.keys.toList()) {
    [final only] => ReviewPlace(month: only),
    final months => whereToReview(months),
  };

  YearIssue? _unsorted() {
    final count = _sides.where((side) => !_isProposed(side)).length;
    if (count == 0) return null;
    final sums = [
      for (final (rows, name) in [(_report.cameIn, 'income'), (_report.wentOut, 'costs')])
        for (final row in rows)
          if (row.isUnsorted && !row.total.withScale(0).isZero)
            '${_report.cash(row.total)} of $name',
    ];
    return YearIssue(
      '${counted(count, 'transaction isn’t', 'transactions aren’t')} sorted yet',
      sums.isEmpty
          ? 'Say what ${count == 1 ? 'it was' : 'they were'} for.'
          : '${listed(sums)} ${sums.length == 1 ? 'is' : 'are'} in no category, so the profit can '
                'still change.',
      _asked.isEmpty
          ? TransactionsPlace(filter: TransactionFilter(isUnsorted: true, period: _period))
          : _review,
      action: _asked.isEmpty ? 'See them' : 'Review',
    );
  }

  /// Large payments in that may not be income. They are among the unsorted ones too, but the profit is
  /// wrong by all of each if an owner put it in.
  YearIssue? _owners() {
    final large = mayBeOwners(_now), found = <(Day, String, Decimal)>[];
    for (final side in _sides) {
      final id = side.entry.id, amount = large[id];
      if (amount != null) found.add((side.entry.day, id!, amount));
    }
    if (found.isEmpty) return null;
    found.sort((a, b) => b.$3.compareTo(a.$3));
    final sum = found.fold(Decimal.zero, (sum, one) => sum + one.$3), isOne = found.length == 1;
    final (day, id, _) = found.first;
    return YearIssue(
      '${counted(found.length, 'large payment')} may be the owner’s money',
      '${_report.cash(sum)} counts as income until you say what ${isOne ? 'it' : 'each'} was. What an '
          'owner puts in or lends isn’t income.',
      ReviewPlace(month: day.month, entryId: id),
      action: 'Review',
    );
  }

  YearIssue? _proposed() {
    final count = _sides.where(_isProposed).length;
    if (count == 0) return null;
    return YearIssue(
      '${counted(count, 'category is', 'categories are')} only proposed',
      'The same as you filed before. ${count == 1 ? 'It counts' : 'They count'} already, but '
          'nobody has accepted ${count == 1 ? 'it' : 'them'}.',
      _asked.isEmpty ? const ReviewPlace.everywhere() : _review,
      action: 'Review',
    );
  }

  YearIssue? _matches() {
    final count = _asked.values.fold(0, (sum, toAsk) => sum + toAsk.which.length);
    if (count == 0) return null;
    return YearIssue(
      '${counted(count, 'payment')} may match another',
      'Say which, or money can count twice.',
      _review,
      action: 'Review',
    );
  }

  /// More days than this between a rate and the day it is used for, and it isn't that day's any more. Over
  /// weekends and holidays there is none.
  static const _mostDays = 7;

  /// Currencies that the balance sheet counts at the rate of another day.
  Iterable<YearIssue> _oldRates() sync* {
    final end = _period.last.last, day = end.compareTo(_today) > 0 ? _today : end;
    final rates = <String, Day>{
      for (final Pile(:amount, :isUnits, :quote) in _wealth.at(_at))
        if (!isUnits)
          if ([...?quote?.steps.map((step) => step.day)]..sort() case [final first, ...])
            amount.currency: first,
    };
    for (final currency in rates.keys.toList()..sort()) {
      final of = rates[currency]!;
      if (day.start.difference(of.start).inDays.abs() <= _mostDays) continue;
      yield YearIssue(
        '$currency is counted at the rate of ${of.near(_today)}',
        'None is known for ${day.near(_today)}, so the balance sheet can be off.',
        const PricesPlace(),
        action: 'See rates',
      );
    }
  }

  List<YearIssue> _unpriced() {
    final flows = Flows.of(_now, const Everyone());
    final units = <String, String>{},
        currencies = <String>{for (final month in _period.months) ...flows.withoutRate(month).keys};
    for (final Pile(:amount, :isUnits, :worth) in _wealth.at(_at)) {
      if (worth != null) continue;
      if (isUnits) {
        units[amount.currency] = amount.text;
      } else {
        currencies.add(amount.currency);
      }
    }
    return [
      ..._oldRates(),
      for (final currency in currencies.toList()..sort())
        if (!units.containsKey(currency))
          YearIssue(
            '$currency has no exchange rate',
            'What was held, earned or paid in it isn’t counted.',
            const PricesPlace(),
            action: 'See rates',
          ),
      for (final MapEntry(key: code, value: text) in units.entries)
        YearIssue(
          '$text isn’t counted',
          'Nobody has said what it is worth.',
          PricesPlace(code: code),
          action: 'Set value',
        ),
    ];
  }
}
