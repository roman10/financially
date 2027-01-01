import 'package:ledger/ledger.dart';

import 'days.dart';
import 'money.dart';
import 'places.dart';

/// What the files say about an account in one month.
enum Known {
  /// The rows lead from one balance of the bank to another.
  addsUp,

  /// They don't.
  gap,

  /// There are rows, or a file, but no balance to check them with.
  noBalance,

  /// No file is about it, and there should be one.
  noFile,

  /// Before the first file, or when there was nothing in the account any more.
  nothing,
}

/// Where the balances of an account don't fit.
class Mismatch {
  const Mismatch(this.gap, {required this.isOneBalance, this.isLoan = false, this.fileId});
  final BalanceGap gap;

  /// Whether the files only say what is owed. No row can be missing in them.
  final bool isLoan;

  /// Whether only the balance at the end of [gap] is off, and the ones around it fit each other.
  final bool isOneBalance;

  /// The file whose own rows don't lead to its balance. Null if none is, because a whole file is
  /// missing, for example.
  final String? fileId;

  /// Where to look for what is missing.
  Place get opens => fileId != null
      ? FilesPlace(fileId: fileId)
      : TransactionsPlace(
          filter: TransactionFilter(account: gap.account, period: gap.to.addDays(-1).month.only),
        );

  /// “S$42.00 that went out is missing between 3 Nov and 12 Nov”
  String describe(Day today) {
    final BalanceGap(:from, :to, :missing, :currency) = gap;
    final amount = Money(missing.abs(), currency).text, last = to.addDays(-1);
    if (isOneBalance) {
      return 'At the end of ${last.near(today)} the bank’s balance is $amount too '
          '${missing.isNegative ? 'low' : 'high'}, but the ones around it fit each other';
    }
    final when = from == null
        ? 'before ${to.near(today)}'
        : from == last
        ? 'on ${last.near(today)}'
        : 'between ${from.near(today)} and ${last.near(today)}';
    if (isLoan) {
      return missing.isNegative
          ? '$amount more is owed than payments and interest explain, $when'
          : '$amount less is owed than the payments explain, $when';
    }
    return '$amount that ${missing.isNegative ? 'went out' : 'came in'} is missing $when';
  }
}

/// What the files say about one account in one currency.
class AccountCover {
  AccountCover._(this.state, this.statements);
  final BankAccountState state;
  final List<CoveredBy> statements;
  final _months = <Month, Known>{};
  final mismatches = <Mismatch>[];

  /// Whether what it holds can't be known until somebody gives a balance.
  bool get needsBalance => !state.openingKnown && !state.onlyTrades;

  /// What no row has, although the bank's balances count it, and what is in it for sure or perhaps by
  /// the end of [month]: it can be anywhere between two balances. Every balance that the rows lead
  /// to is off by it from then on.
  List<Mismatch> missingBy(Month month) => [
    for (final mismatch in mismatches)
      if (!mismatch.isOneBalance && (mismatch.gap.from?.compareTo(month.last) ?? -1) <= 0) mismatch,
  ];

  bool covers(Month month) => _months.containsKey(month);
  Month? get first => _edge((a, b) => a.compareTo(b) < 0);
  Month? get last => _edge((a, b) => a.compareTo(b) > 0);
  Month? _edge(bool Function(Month, Month) isFurther) =>
      _months.isEmpty ? null : _months.keys.reduce((a, b) => isFurther(a, b) ? a : b);

  /// [isEmpty] is whether it holds nothing after its last file.
  Known inMonth(Month month, {required bool isEmpty}) {
    if (_months[month] case final known?) return known;
    final first = this.first, last = this.last;
    if (first == null || last == null || month.compareTo(first) < 0) return Known.nothing;
    // A list of trades ends with the last trade, so nothing says until when it goes.
    if (month.compareTo(last) > 0 && (isEmpty || state.onlyTrades)) return Known.nothing;
    return Known.noFile;
  }

  /// The file to look at for a month: the one that has the most of it, of those that show what
  /// [inMonth] says. If none has any of it, the next one, which starts with the balance that the
  /// month led to. Null if there is a gap that isn't within one file.
  String? fileOf(Month month) {
    final known = _months[month];
    ({String file, int days, bool isTelling})? best;
    for (final CoveredBy(:fileId, :from, :to, :addsUp, :isProven) in statements) {
      final first = from.compareTo(month.first) < 0 ? month.first : from;
      final last = to.compareTo(month.last) > 0 ? month.last : to;
      final days = last.start.difference(first.start).inDays + 1;
      if (days <= 0) continue;
      final isTelling = switch (known) {
        Known.gap => !addsUp,
        Known.addsUp => isProven,
        _ => !isProven,
      };
      if (best == null ||
          isTelling && !best.isTelling ||
          isTelling == best.isTelling && days > best.days) {
        best = (file: fileId, days: days, isTelling: isTelling);
      }
    }
    if (known == Known.gap) return best != null && best.isTelling ? best.file : null;
    if (best != null) return best.file;
    CoveredBy? next;
    for (final file in statements) {
      if (file.from.compareTo(month.last) <= 0) continue;
      if (next == null || file.from.compareTo(next.from) < 0) next = file;
    }
    return next?.fileId;
  }

  /// The file that goes on the longest.
  String? get newestFile => statements.isEmpty
      ? null
      : statements.reduce((a, b) => b.to.compareTo(a.to) > 0 ? b : a).fileId;

  void _read(List<Day> balances, Map<Day, Mismatch> wrong, Set<Month> withRows) {
    final lastRow = state.last;
    for (final (i, to) in balances.indexed) {
      final from = i == 0 ? null : balances[i - 1], isWrong = wrong.containsKey(to);
      // What it held before is worked out from the first balance, so that proves nothing.
      if (from == null && !isWrong) continue;
      // Something can be missing anywhere between the two, so every month in there is in doubt, but
      // one without a row hasn't got its file. What adds up is for the month that it ends in, as
      // with a bill, and for whole months before that.
      final last = to.addDays(-1).month;
      // Rows of the same month after the last balance aren't checked by anything yet.
      final isOpen =
          to == balances.last &&
          lastRow != null &&
          to.compareTo(lastRow) <= 0 &&
          lastRow.month == last;
      var month = from == null
          ? last
          : isWrong || from == from.month.first
          ? from.month
          : from.month + 1;
      for (; month.compareTo(last) <= 0; month += 1) {
        if (!isWrong) {
          if (!isOpen || month != last) _months[month] ??= Known.addsUp;
        } else if (withRows.contains(month) || statements.any((s) => s.isAbout(month))) {
          _months[month] = Known.gap;
        }
      }
      if (!isWrong && !isOpen) _months[last] ??= Known.addsUp;
    }
    for (final CoveredBy(:from, :to) in statements) {
      for (var month = from.month; month.compareTo(to.month) <= 0; month += 1) {
        // The balances in one file can prove it, also if the account has no others.
        _months[month] ??= statements.every((file) => !file.isAbout(month) || file.isProven)
            ? Known.addsUp
            : Known.noBalance;
      }
    }
  }
}

/// What the bank files say about each account, month by month.
class Cover {
  const Cover._(this.accounts);

  factory Cover.of(Ledger ledger) {
    final statements = _Statements.of(ledger);
    final balances = <(String, String), Set<Day>>{};
    for (final Balance(:account, :currency, :day) in ledger.entries.whereType<Balance>()) {
      (balances[(account, currency)] ??= {}).add(day);
    }
    final gaps = <(String, String), List<BalanceGap>>{};
    for (final gap in ledger.book.gaps) {
      (gaps[(gap.account, gap.currency)] ??= []).add(gap);
    }
    final rows = <(String, String), Set<Month>>{};
    for (final BookedTransaction(:day, :postings) in ledger.book.transactions) {
      for (final BookedPosting(:account, :currency) in postings) {
        (rows[(account, currency)] ??= {}).add(day.month);
      }
    }
    return Cover._([
      for (final state in ledger.bankAccounts)
        _cover(
          AccountCover._(state, statements.about(state)),
          (balances[(state.name, state.currency)] ?? const <Day>{}).toList()..sort(),
          gaps[(state.name, state.currency)] ?? const [],
          rows[(state.name, state.currency)] ?? const {},
        ),
    ]);
  }

  /// One for each account and currency, in the order of `Ledger.bankAccounts`.
  final List<AccountCover> accounts;

  /// The last month that most accounts in use have something for. Null without any bank file.
  /// With [among], only accounts that it is true for count.
  Month? newestAt(Day today, {bool Function(String account)? among}) {
    final accounts = among == null
        ? this.accounts
        : [
            for (final cover in this.accounts)
              if (among(cover.state.name)) cover,
          ];
    final months = {for (final account in accounts) ...account._months.keys}.toList()
      ..sort((a, b) => b.compareTo(a));
    for (final month in months) {
      if (month.compareTo(today.month) > 0) continue;
      bool isIn(AccountCover account, int back) => account.covers(month + -back);
      final inUse = accounts.where((a) => isIn(a, 0) || isIn(a, 1) || isIn(a, 2)).length;
      if (accounts.where((a) => isIn(a, 0)).length * 2 > inUse) return month;
    }
    return months.firstOrNull;
  }

  static AccountCover _cover(
    AccountCover cover,
    List<Day> balances,
    List<BalanceGap> gaps,
    Set<Month> withRows,
  ) {
    for (var i = 0; i < gaps.length; i++) {
      final gap = gaps[i], next = i + 1 < gaps.length ? gaps[i + 1] : null;
      final isOne = next != null && next.from == gap.to && (gap.missing + next.missing).isZero;
      cover.mismatches.add(
        Mismatch(
          gap,
          isOneBalance: isOne,
          isLoan: cover.state.isLoan,
          fileId: cover.statements
              .where((file) => !file.addsUp && file.stated.contains(gap.to))
              .firstOrNull
              ?.fileId,
        ),
      );
      if (isOne) i++;
    }
    return cover
      .._read(balances, {for (final wrong in cover.mismatches) wrong.gap.to: wrong}, withRows);
  }
}

/// Which days one file is about, for one account in one currency.
class CoveredBy {
  const CoveredBy(
    this.fileId,
    this.from,
    this.to,
    this.stated, {
    required this.addsUp,
    required this.isProven,
  });
  final String fileId;

  /// The first and last day it is about.
  final Day from, to;

  /// The days at whose start it gives a balance.
  final Set<Day> stated;

  /// False if its rows don't lead to its own balance. It can also have none to tell.
  final bool addsUp;

  /// Whether its rows lead from one balance to another, of its own or of the files around it.
  final bool isProven;

  bool isAbout(Month month) => from.month.compareTo(month) <= 0 && to.month.compareTo(month) >= 0;
}

/// Those of every account.
class _Statements {
  factory _Statements.of(Ledger ledger) {
    final ids = <_Written, String>{}, all = <(String, String), List<CoveredBy>>{};
    final fits = ledger.statementsThatFit;
    for (final Item(:id, :fields) in ledger.changes.all('statement')) {
      final account = fields['account']! as String, currency = fields['currency']! as String;
      ids[(fields['bank'], fields['number'], fields['ledgerAccount'], fields['label'] ?? '')] =
          account;
      final stated = {
        for (final balance in (fields['stated'] ?? const []) as List<Object?>)
          Day.parse((balance! as Map)['day'] as String),
      };
      final rows = [
        for (final field in ['first', 'last'])
          if (fields[field] case final String day) Day.parse(day),
      ];
      // A balance is for the start of its day, so it says how the day before ended. Only the first
      // one can be from before the rows.
      final days = [
        ...rows,
        for (final (i, day) in (stated.toList()..sort()).indexed)
          i == 0 && (rows.isEmpty ? stated.length > 1 : day.compareTo(rows.first) <= 0)
              ? day
              : day.addDays(-1),
      ]..sort();
      if (days.isEmpty) continue;
      (all[(account, currency)] ??= []).add(
        CoveredBy(
          fields['file']! as String,
          days.first,
          days.last,
          stated,
          addsUp: fields['proof'] != Proof.doesNotAddUp.name,
          isProven: fields['proof'] == Proof.addsUp.name || fits.contains(id),
        ),
      );
    }
    return _Statements._(ids, all);
  }
  const _Statements._(this._ids, this._all);

  /// Files can write the number of one account in several ways.
  final Map<_Written, String> _ids;
  final Map<(String id, String currency), List<CoveredBy>> _all;

  List<CoveredBy> about(BankAccountState state) {
    final BankAccount(:bank, :number, :ledgerAccount, :label) = state.account;
    return _all[(_ids[(bank, number, ledgerAccount, label)], state.currency)] ?? const [];
  }
}

typedef _Written = (Object? bank, Object? number, Object? ledgerAccount, Object? label);
