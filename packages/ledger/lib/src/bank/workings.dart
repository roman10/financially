import '../accounts.dart';
import '../beancount/scanner.dart' show Scanner;
import '../book.dart';
import '../change_store.dart';
import '../changes/json.dart';
import '../day.dart';
import '../decimal.dart';
import '../ids.dart';
import '../investments/events/event.dart';
import '../investments/events/said.dart';
import '../investments/units.dart';
import '../model.dart';
import '../statement.dart';
import 'app_accounts.dart';
import 'bank_row.dart';
import 'decisions.dart';
import 'derivation.dart' show currentDerivation;
import 'held.dart';
import 'loan_interest.dart';
import 'happenings.dart';
import 'made_entries.dart';
import 'matches.dart';
import 'places.dart';
import 'results.dart';
import 'stated_units.dart';
import 'trade_money.dart';
import 'transfers.dart';
import 'versions.dart';

/// The id of the entry that opens an account, for an account id that the app itself uses.
String openId(String account) => IdMaker.of(['open', account]);
String _padId(String account) => IdMaker.of(['pad', account]);

/// The id of the transaction for the money of an event with the id [eventId].
String moneyId(String eventId) => IdMaker.of(['event-money', eventId]);

/// The ledger entries that follow from bank files: transactions, balance checks, prices, opens and
/// opening balances.
///
/// They depend on which files and other entries there are and not on the order they came in, so
/// devices that hold the same agree. Accounts in [entries] are named by id.
///
/// Devices with different versions of the app don't, so see [currentDerivation] before changing what
/// comes out of this.
class Workings {
  /// [_ledger] has every entry that doesn't follow from the files alone, and [_saved] the fields of
  /// every entry, deleted ones included.
  ///
  /// What a person did to the entry [_reset] no longer counts.
  Workings(
    this._bank,
    this._names,
    this._ledger,
    this._saved,
    this._decisions,
    this._said, {
    this._reset,
  }) : _happenings = happenings(
         _said,
         _bank.splits,
         _ledger,
         isLeftOut: (id) => id != _reset && _isLeftOut(_saved[id]),
       ) {
    _findAccounts();
    _findBalances();
    _addRows();
    _addPrices();
    _addNames();
    _bank.disagreements.forEach(_reportDisagreement);
  }

  final BankFiles _bank;
  final Accounts _names;
  final List<Entry> _ledger;
  final Map<String, Fields> _saved;
  final Decisions _decisions;
  final String? _reset;
  final SaidEvents _said;

  /// What happened to investments, by the ids of the transactions for it.
  final Map<String, InvestmentEvent> _happenings;

  /// Whether a person deleted a transaction, or gave it other lots. Then theirs counts, if any.
  static bool _isLeftOut(Fields? saved) =>
      saved != null && const {'deleted', 'postings'}.any(chosenIn(saved).contains);

  /// Whether the entry with this id is for something that happened to an investment.
  bool isEvent(String id) => _happenings.containsKey(id);

  /// Whether a file tells of what the entry with this id is about, also if a person changed its lots, so
  /// that theirs counts.
  bool isStatedSplit(String id) => _bank.splits.untold.any((split) => split.id == id);

  /// Why nothing came of the event with this [id]. Null if something did.
  CannotHappen? whyNot(String id) => _impossible[id];
  final _impossible = <String, CannotHappen>{};

  /// What can't have happened to investments.
  List<LeftOutEvent> get leftOut => [
    for (final MapEntry(key: id, value: event) in _happenings.entries)
      if (_impossible[id] case final why?) (id: id, event: event, why: why.message),
  ];
  late final _money = TradeMoney(_bank, _settled);
  late final _stated = StatedUnits(
    _bank,
    accountOf: _accountOf,
    moneyOf: _moneyOf,
    isOpen: (row) => _settled(row) == null && !_joined.contains(row.entryId),
  );

  /// The entries that a person said are the same as another.
  late final _joined = {
    for (final (a, b, _) in _decisions.same) ...[a, b],
  };

  /// The id of the account that gets the units of a trade, or that they leave.
  String _accountOf(HeldRow trade) => _places.accountOf(trade);

  /// What a trade cost or brought in. Null if no file says.
  Decimal? _moneyOf(HeldRow held) => switch (held.trade!) {
    _ when held.row.amount != null => held.row.amount,
    _ when _money.of(held) != null => _money.of(held),
    Trade(:final price?, :final quantity) => -(quantity * price),
    _ => null,
  };

  late final _places = Places(
    _bank,
    _names,
    [
      for (final entry in _ledger)
        if (entry.id != _reset) entry,
    ],
    _saved,
    _happenings.values,
  );

  /// Transactions, balance checks, prices and names of investments, as the files alone would have
  /// them.
  final entries = <String, Entry>{};

  /// The files that the prices in [entries] are from, by the id of the entry.
  final priceFiles = <String, String>{};

  /// The units in [entries] that no trade brought, but that a file lists: the ids of the rows that paid
  /// for them, by the id of the entry.
  final statedUnits = <String, List<String>>{};
  late final unitsPaidBy = {
    for (final MapEntry(key: units, value: rows) in statedUnits.entries)
      for (final row in rows) row: units,
  };

  /// With the files each is about.
  final problems = <(Problem, Set<String> fileIds)>[];

  /// The bank accounts in the files, by id, which is also the id of their ledger account.
  final _accounts = <String, BankAccount>{};
  final _tallies = <(String accountId, String currency), _Tally>{};

  List<BankAccountState> get states =>
      [
        for (final MapEntry(key: (accountId, currency), value: tally) in _tallies.entries)
          BankAccountState(
            account: _accounts[accountId]!,
            name: _nameOf(accountId),
            currency: currency,
            first: tally.first,
            last: tally.last,
            rows: tally.rows,
            onlyTrades: tally.rows > 0 && tally.rows == tally.trades,
            openingKnown: tally.balances.isNotEmpty,
            hasOldUnits: tally.hasOldUnits,
            isLoan: tally.isLoan,
          ),
      ]..sort((a, b) {
        final byName = a.name.compareTo(b.name);
        return byName != 0 ? byName : a.currency.compareTo(b.currency);
      });

  /// The id of the bank account with this name in the ledger.
  String? accountNamed(String name) =>
      _accounts.keys.where((id) => _nameOf(id) == name).firstOrNull;

  /// [problems], those in the files themselves, files whose rows don't add up, and investments that
  /// the bank says there are more or fewer of than in [book], which is of the ledger as it is now.
  List<Problem> allProblems(Book book) => [
    for (final problem in _bank.problems)
      if (problem.code != StatementFile.oldUnits || _bank.splits.hasOldUnits(problem.fileId!))
        problem,
    for (final HeldStatement(:fileId, :fileName, statement: Statement(:missing, :currency))
        in _notAddingUp(book.gaps))
      Problem(
        BookProblem.fileDoesNotAddUp,
        'The rows in this file miss the bank’s balance'
        '${missing == null ? '' : ' by $missing $currency'}, so compare them with what the bank '
        'shows.',
        source: fileName,
        fileId: fileId,
      ),
    for (final (problem, _) in problems) problem,
    ..._unitsWrong(book),
  ];

  /// Where an account holds other units than a file says, once for as long as it is off by the same.
  List<Problem> _unitsWrong(Book book) {
    final said = [
      for (final from in _bank.statements)
        if (from.statement.holdings case final holdings?) (from, holdings),
    ];
    if (said.isEmpty) return const [];
    said.sort((a, b) {
      final byDay = a.$2.day.compareTo(b.$2.day);
      return byDay != 0 ? byDay : a.$1.fileName.compareTo(b.$1.fileName);
    });
    final held = <String, Map<String, Decimal>>{}, off = <(String, String), Decimal>{};
    final wrong = <Problem>[];
    var next = 0;
    final transactions = book.transactions;
    // Whether the last trades before a list explain why it has [more], because banks list units when a
    // trade is settled.
    bool isUnsettled(String account, String commodity, Decimal more, Day day) {
      var traded = Decimal.zero;
      for (var i = next - 1; i >= 0; i--) {
        if (daysBetween(transactions[i].day, day) > mostDaysToSettle) return false;
        for (final posting in transactions[i].postings) {
          if (posting.account == account && posting.currency == commodity) traded += posting.number;
        }
        if (traded == -more) return true;
      }
      return false;
    }

    for (final (from, StatedHoldings(:day, :all, :isComplete)) in said) {
      for (; next < transactions.length && transactions[next].day.compareTo(day) <= 0; next++) {
        for (final BookedPosting(:account, :currency, :number) in transactions[next].postings) {
          final units = held[account] ??= {};
          units[currency] = (units[currency] ?? Decimal.zero) + number;
        }
      }
      final name = _nameOf(from.accountId), here = held[name] ?? const <String, Decimal>{};
      final stated = {
        for (final holding in all) ?_stated.commodityOf(from, holding): holding.units,
      };
      // Some of what the ledger has can be what isn't clear in the list.
      final hasAll = isComplete && stated.length == all.length;
      final missing = <String>[], tooMuch = <String>[];
      for (final commodity in {
        ...stated.keys,
        if (hasAll) ..._investments.keys.where(here.containsKey),
      }) {
        final more = (stated[commodity] ?? Decimal.zero) - (here[commodity] ?? Decimal.zero);
        final key = (from.accountId, commodity), before = off[key] ?? Decimal.zero;
        if (more != before && !more.isZero && isUnsettled(name, commodity, more, day)) continue;
        off[key] = more;
        if (more == before || more.isZero) continue;
        final units = '${more.abs().trimmed} ${_investments[commodity]?.name ?? commodity}';
        (more.isNegative ? tooMuch : missing).add(units);
      }
      if (missing.isEmpty && tooMuch.isEmpty) continue;
      final difference = [
        if (missing.isNotEmpty) '${missing.join(', ')} more',
        if (tooMuch.isNotEmpty) '${tooMuch.join(', ')} less',
      ];
      wrong.add(
        Problem(
          BookProblem.unitsWrong,
          'By this file, $name held ${difference.join(' and ')} at the end of ${day.iso} than the '
          'ledger has. Import the files with those trades, or add what is missing yourself.',
          source: from.fileName,
          fileId: from.fileId,
        ),
      );
    }
    return wrong;
  }

  Set<String> filesNotAddingUp(List<BalanceGap> gaps) => {
    for (final held in _notAddingUp(gaps)) held.fileId,
  };

  Iterable<HeldStatement> _notAddingUp(List<BalanceGap> gaps) => _bank.statements.where(
    (held) => held.statement.proof == Proof.doesNotAddUp && !_fitsItsNeighbours(held, gaps),
  );

  Set<String> statementsThatFit(List<BalanceGap> gaps) => {
    for (final held in _bank.statements)
      if (_fitsItsNeighbours(held, gaps)) held.id,
  };

  /// Whether the balances before and after the rows of [held], which other files or a person gave,
  /// fit everything in between. Then no row is missing, and what is odd is a balance in the file.
  bool _fitsItsNeighbours(HeldStatement held, List<BalanceGap> gaps) {
    final HeldStatement(:accountId, statement: Statement(:currency, :rows)) = held;
    if (rows.isEmpty) return false;
    final first = rows.first.day, last = rows.last.day, days = _tally(held).balances.keys;
    return days.any((day) => day.compareTo(first) <= 0) &&
        days.any((day) => day.compareTo(last) > 0) &&
        !gaps.any(
          (gap) =>
              (gap.account, gap.currency) == (_nameOf(accountId), currency) &&
              (gap.from == null || gap.from!.compareTo(last) <= 0) &&
              gap.to.compareTo(first) > 0,
        );
  }

  String _nameOf(String accountId) => _names.nameFor(accountId);

  _Tally _tally(HeldStatement from) => _tallies[(from.accountId, from.statement.currency)]!;

  // -------------------------------------------------------------------------
  // Accounts

  void _findAccounts() {
    for (final HeldStatement(:accountId, :fileId, :statement) in _bank.statements) {
      final tally = _tallies[(accountId, statement.currency)] ??= _Tally();
      if (_bank.splits.hasOldUnits(fileId) && statement.rows.any((row) => row.trade != null)) {
        tally.hasOldUnits = true;
      }
      if (statement.isLoan) tally.isOwed = true;
      _accounts[accountId] = _names.bankAccounts[accountId]!;
    }
  }

  // -------------------------------------------------------------------------
  // Balances

  void _findBalances() {
    final said = <(String, String, Day), List<(Decimal, HeldStatement)>>{};
    for (final from in _bank.statements) {
      for (final StatedBalance(:day, :amount) in from.statement.stated) {
        (said[(from.accountId, from.statement.currency, day)] ??= []).add((amount, from));
      }
    }
    final typed = {
      for (final MapEntry(:key, :value) in _bank.typed.entries)
        if (_accounts.containsKey(key.$1)) key: value,
    };
    for (final key in {...said.keys, ...typed.keys}) {
      final (accountId, currency, day) = key;
      final byFile = _ranked(said[key] ?? []);
      (_tallies[(accountId, currency)] ??= _Tally()).balances[day] = typed[key] ?? byFile.first.$1;
      // A person who gives a balance has settled it.
      if (typed[key] == null) _checkAgreement(accountId, currency, day, byFile);
    }
    _placeUndated();
    _tallies.forEach((key, tally) {
      final (accountId, currency) = key;
      tally.balances.forEach((day, amount) {
        // A bank's balance is exact. Without the tolerance, 10.25 would also pass for 10.24.
        entries[balanceId(accountId, currency, day)] = Balance(
          Head(day),
          accountId,
          amount,
          currency,
          tolerance: Decimal.zero,
        );
      });
    });
  }

  /// Uses the balances that a bank gives without a day.
  ///
  /// Such a balance is from right after the newest row of its file, unless more rows came before the
  /// download. Each one leads back to an opening balance. If at least three from different days lead
  /// back to the same one, that isn't chance, so those are from where they seem. When there are two
  /// such groups, rows are missing between them. This is only for accounts with no other balance.
  ///
  /// In every account, one that can't be reached from any other shows that rows are missing.
  void _placeUndated() {
    final undated = <(String, String), List<HeldStatement>>{};
    for (final from in _bank.statements) {
      final Statement(:currency, undated: balance, :rows) = from.statement;
      if (balance == null || rows.isEmpty) continue;
      (undated[(from.accountId, currency)] ??= []).add(from);
    }
    if (undated.isEmpty) return;

    final moved = <(String, String), Map<Day, Decimal>>{};
    for (final HeldRow(:from, :row) in _withMoney) {
      final byDay = moved[(from.accountId, from.statement.currency)] ??= {};
      byDay[row.day] = (byDay[row.day] ?? Decimal.zero) + (row.amount ?? Decimal.zero);
    }
    undated.forEach((key, statements) {
      final byDay = moved[key]!, before = <Day, Decimal>{}, balances = _tallies[key]!.balances;
      var sum = Decimal.zero;
      for (final day in byDay.keys.toList()..sort()) {
        before[day] = sum;
        sum += byDay[day]!;
      }
      final byOpening = <Decimal, List<HeldStatement>>{};
      for (final from in statements) {
        final Statement(:rows, undated: balance) = from.statement;
        final day = rows.last.day;
        (byOpening[balance! - before[day]! - _sumOn(day, rows)] ??= []).add(from);
      }
      if (balances.isEmpty) _placeAgreeing(byOpening, before, balances);
      if (balances.isNotEmpty) _checkUndated(key, byOpening, byDay, before);
    });
  }

  /// The rows that count for what an account holds in money.
  Iterable<HeldRow> get _withMoney => _bank.rows.where((row) => !_money.isInOtherRows(row));

  static Decimal _sumOn(Day day, List<StatementRow> rows) => rows
      .where((row) => row.day == day)
      .fold(Decimal.zero, (sum, row) => sum + (row.amount ?? Decimal.zero));

  /// Adds to [balances] those that lead back to the same opening balance as enough others. [before]
  /// has what the rows before each day add up to.
  static void _placeAgreeing(
    Map<Decimal, List<HeldStatement>> byOpening,
    Map<Day, Decimal> before,
    Map<Day, Decimal> balances,
  ) {
    // The larger groups last, so that they win if two are about one day.
    final groups =
        [
          for (final MapEntry(key: opening, value: files) in byOpening.entries)
            (opening, {for (final from in files) from.statement.rows.last.day}),
        ]..sort((a, b) {
          final byDays = a.$2.length.compareTo(b.$2.length);
          return byDays != 0 ? byDays : a.$1.compareTo(b.$1);
        });
    for (final (opening, days) in groups) {
      if (days.length < 3) continue;
      for (final day in days) {
        balances[day] = opening + before[day]!;
      }
    }
  }

  /// Reports files whose balance can't be reached from any that has a day, at the end of the file or
  /// at any moment after it. Those that are off by the same amount are reported once.
  void _checkUndated(
    (String accountId, String currency) key,
    Map<Decimal, List<HeldStatement>> byOpening,
    Map<Day, Decimal> byDay,
    Map<Day, Decimal> before,
  ) {
    final (accountId, currency) = key;
    final balances = _tallies[key]!.balances;
    Decimal beforeDay(Day day) {
      if (before[day] case final sum?) return sum;
      return byDay.entries
          .where((e) => e.key.compareTo(day) < 0)
          .fold(Decimal.zero, (sum, e) => sum + e.value);
    }

    final openings = {
      for (final MapEntry(key: day, value: amount) in balances.entries) amount - beforeDay(day),
    };
    if (byOpening.keys.every(openings.contains)) return;

    final amounts = <Day, List<Decimal>>{};
    for (final HeldRow(:from, :row) in _withMoney) {
      if ((from.accountId, from.statement.currency) != key) continue;
      if (row.amount case final amount?) (amounts[row.day] ??= []).add(amount);
    }
    // The last day at whose end the rows add up to an amount.
    final ends = {for (final day in before.keys) before[day]! + byDay[day]!: day};
    bool fits(HeldStatement from) {
      final Statement(:rows, undated: balance) = from.statement;
      final last = rows.last.day, sums = [for (final opening in openings) balance! - opening];
      return sums.any((sum) => ends[sum] != null && ends[sum]!.compareTo(last) >= 0) ||
          before.keys
              .where((day) => day.compareTo(last) > 0)
              .any((day) => sums.any((sum) => _isPartOf(sum - before[day]!, amounts[day] ?? [])));
    }

    byOpening.forEach((opening, files) {
      if (openings.contains(opening)) return;
      final off = files.where((from) => !fits(from)).toList()
        ..sort((a, b) {
          final byLast = a.statement.rows.last.day.compareTo(b.statement.rows.last.day);
          return byLast != 0 ? byLast : a.fileName.compareTo(b.fileName);
        });
      if (off.isEmpty) return;
      final HeldStatement(:fileId, :fileName, :statement) = off.first;
      final last = statement.rows.last.day;
      final earlier = balances.keys.where((day) => day.compareTo(last) <= 0).toList()..sort();
      final from = earlier.lastOrNull ?? (balances.keys.toList()..sort()).first;
      final held = balances[from]! - beforeDay(from) + before[last]! + _sumOn(last, statement.rows);
      final missing = statement.undated! - held;
      problems.add((
        Problem(
          BookProblem.balancesDisagree,
          '$fileName says ${_nameOf(accountId)} held ${statement.undated} $currency when it was '
          'downloaded, but the rows here lead to $held $currency. Rows '
          '${earlier.isEmpty ? '' : 'from ${from.iso} or later '}are missing: '
          '${missing.abs()} $currency going ${missing.isNegative ? 'out' : 'in'}.',
          fileId: fileId,
        ),
        {for (final from in off) from.fileId},
      ));
    });
  }

  /// Whether some of [amounts] add up to [sum]. They are the rows of one day, which banks list in
  /// different orders. With many of them, some nearly always do, so that says nothing.
  static bool _isPartOf(Decimal sum, List<Decimal> amounts) {
    if (amounts.length > 12) return false;
    var sums = {Decimal.zero};
    for (final amount in amounts) {
      sums = {...sums, for (final other in sums) other + amount};
    }
    return sums.contains(sum);
  }

  /// The different amounts that files give for one balance, the one to use first: one from a file
  /// whose rows add up, then the one that more files give, then the lower.
  static List<(Decimal, List<HeldStatement>)> _ranked(List<(Decimal, HeldStatement)> said) {
    final byAmount = <Decimal, List<HeldStatement>>{};
    // As written with the most digits, so that the order of the files makes no difference.
    said.sort((a, b) => b.$1.scale.compareTo(a.$1.scale));
    for (final (amount, from) in said) {
      (byAmount[amount] ??= []).add(from);
    }
    int proven(List<HeldStatement> files) =>
        files.any((from) => from.statement.proof == Proof.addsUp) ? 1 : 0;
    return [for (final MapEntry(:key, :value) in byAmount.entries) (key, value)]..sort((a, b) {
      final byProof = proven(b.$2).compareTo(proven(a.$2));
      if (byProof != 0) return byProof;
      final byCount = b.$2.length.compareTo(a.$2.length);
      return byCount != 0 ? byCount : a.$1.compareTo(b.$1);
    });
  }

  void _checkAgreement(
    String accountId,
    String currency,
    Day day,
    List<(Decimal, List<HeldStatement>)> byFile,
  ) {
    HeldStatement first(List<HeldStatement> files) =>
        (files.toList()..sort((a, b) => a.fileName.compareTo(b.fileName))).first;
    final (used, usedFiles) = byFile.first;
    for (final (amount, files) in byFile.skip(1)) {
      final other = first(files);
      problems.add((
        Problem(
          BookProblem.balancesDisagree,
          '${first(usedFiles).fileName} says ${_nameOf(accountId)} held $used $currency at the start of '
          '${day.iso} but ${other.fileName} says $amount $currency. The first is used until you give '
          'the right one.',
          fileId: other.fileId,
        ),
        {for (final (_, files) in byFile) ...files.map((from) => from.fileId)},
      ));
    }
  }

  // -------------------------------------------------------------------------
  // Rows

  void _addRows() {
    final trades = <HeldRow>[];
    for (final row in _bank.rows) {
      if (!_money.isInOtherRows(row)) _tally(row.from).count(row.row);
      if (row.row.trade != null) {
        trades.add(row);
      } else if (row.tradeId == null) {
        _addMoney(row);
      }
    }
    // A person can have added units to a row with money.
    final ids = {for (final row in trades) row.entryId, ..._happenings.keys};
    final units = <(String, String, String), Decimal>{};
    // Without what a person deleted or changed, because that is what an event finds in the ledger.
    final left = <(String, String, String), Decimal>{};
    if (_stated.lists.isNotEmpty) ids.addAll(_stated.ids);
    // What was paid for the units, and when some were last bought or sold.
    final paid = <(String, String, String), Decimal>{}, traded = <(String, String), Day>{};
    void note(Day day, List<Posting> postings) {
      _countPaid(postings, units, paid);
      for (final Posting(:account, :currency, :isUnits) in postings) {
        if (isUnits && currency != null) traded[(account, currency)] = day;
      }
    }

    // In the order in which they are booked. Units that came in some other way, such as with a
    // Beancount file, can be sold too.
    final steps = <(Day, String id, void Function())>[
      for (final row in trades)
        (
          row.row.day,
          row.entryId,
          () {
            _addTrade(row, units);
            note(row.row.day, _postingsOf(row.entryId));
            _count(_postingsNow(row.entryId), left);
          },
        ),
      for (final entry in _ledger)
        if (entry is Transaction && !ids.contains(entry.id))
          (
            entry.day,
            entry.id!,
            () {
              _count(entry.postings, units);
              note(entry.day, entry.postings);
              _count(entry.postings, left);
            },
          ),
      for (final MapEntry(key: id, value: event) in _happenings.entries)
        (event.day, id, () => _addEvent(id, event, left, units)),
    ];
    steps.sort((a, b) {
      final byDay = a.$1.compareTo(b.$1);
      return byDay != 0 ? byDay : a.$2.compareTo(b.$2);
    });
    var next = 0;
    for (final list in _stated.lists) {
      final day = list.statement.holdings!.day;
      // It has what was there at the end of its day.
      for (; next < steps.length && steps[next].$1.compareTo(day) <= 0; next++) {
        steps[next].$3();
      }
      _addStated(list, units: units, left: left, paid: paid, traded: traded);
    }
    for (final (_, _, happen) in steps.skip(next)) {
      happen();
    }
    for (final (from, names) in _stated.unclear.values) {
      problems.add((
        Problem(
          BookProblem.unitsWrong,
          'This file has ${names.join(', ')} in ${_nameOf(from.accountId)}, and it isn’t clear which '
          'investments in the ledger these are, if any. So they are left out here. The files with the '
          'trades and with what was paid for them make it clear.',
          source: from.fileName,
          fileId: from.fileId,
        ),
        {from.fileId},
      ));
    }
    // If a person gave its transaction other lots, the money still moved.
    _said.counting.forEach((id, event) {
      final isDeleted = chosenIn(_saved[id] ?? const {}).contains('deleted') && id != _reset;
      if (!isDeleted && !_impossible.containsKey(id)) _addMoneyOf(id, event);
    });
  }

  /// Adds the units that a bank lists in an account and that aren't there. The bank's rows with the
  /// money for them, if there are any, then say what it was for.
  void _addStated(
    HeldStatement list, {
    required Map<(String, String, String), Decimal> units,
    required Map<(String, String, String), Decimal> left,
    required Map<(String, String, String), Decimal> paid,
    required Map<(String, String), Day> traded,
  }) {
    final HeldStatement(:accountId, statement: Statement(:currency, :holdings!)) = list;
    final name = _nameOf(accountId), day = holdings.day;
    final here = <String, Decimal>{}, cost = <String, Decimal>{};
    units.forEach((key, number) {
      final (account, commodity, _) = key;
      if (account == name) here[commodity] = (here[commodity] ?? Decimal.zero) + number;
    });
    paid.forEach((key, number) {
      if (key.$1 == name && key.$3 == currency) cost[key.$2] = number;
    });
    String idOf(String commodity) => StatedUnits.idOf(accountId, commodity, day);
    final arrivals = _stated.arrivals(
      list,
      units: here,
      paid: cost,
      traded: (commodity) => traded[(name, commodity)],
      isRefused: (commodity) =>
          idOf(commodity) != _reset &&
          chosenIn(_saved[idOf(commodity)] ?? const {}).contains('deleted'),
    );
    cost.forEach((commodity, number) => paid[(name, commodity, currency)] = number);
    for (final StatedArrival(:commodity, units: number, cost: price, :paidBy, :isFirst)
        in arrivals) {
      final id = idOf(commodity), isFree = price.isZero;
      for (final row in paidBy) {
        final amount = row.row.amount!;
        entries[row.entryId] = _entry(row, [
          Posting(accountId, number: amount, currency: currency),
          Posting(inTransit, number: -amount, currency: currency),
        ]);
      }
      // It moved with the money, unless something else happened to the investment since then.
      final paidOn = paidBy.lastOrNull?.row.day;
      final isClear =
          paidOn != null &&
          !_happenings.values.any(
            (event) =>
                event.commodity == commodity &&
                event.day.compareTo(paidOn) >= 0 &&
                event.day.compareTo(day) <= 0,
          );
      final what = '${number.trimmed} ${_investments[commodity]?.name ?? commodity}';
      entries[id] = Transaction(
        Head(isClear ? paidOn : day),
        flag: isFree || isFirst || paidBy.isNotEmpty ? '*' : '!',
        narration: isFirst && paidBy.isEmpty ? '$what from before' : '$what arrived',
        postings: [
          Posting(
            accountId,
            number: number,
            currency: commodity,
            cost: isFree
                ? CostSpec(perUnit: price, currency: currency)
                : CostSpec(total: price, currency: currency),
          ),
          if (!isFree)
            if (paidBy.isNotEmpty)
              Posting(inTransit, number: -price, currency: currency)
            else if (isFirst)
              Posting(openingBalances, number: -price, currency: currency)
            else
              _toReview(-price, currency),
        ],
      );
      statedUnits[id] = [for (final row in paidBy) row.entryId];
      _count(_postingsOf(id), units);
      _count(_postingsNow(id), left);
    }
  }

  /// What a transaction has as the files alone would have it, with the names of its accounts.
  List<Posting> _postingsOf(String id) => switch (entries[id]) {
    Transaction(:final postings) => [
      for (final posting in postings) changedPosting(posting, account: _nameOf(posting.account)),
    ],
    _ => const [],
  };

  /// Counts what was paid for units, with the fees, after [units] has them. What some that left had
  /// cost is taken as the average.
  void _countPaid(
    List<Posting> postings,
    Map<(String, String, String), Decimal> units,
    Map<(String, String, String), Decimal> paid,
  ) {
    final arrived = postings.where((p) => p.isUnits && !(p.number?.isNegative ?? true));
    final fees = arrived.length != 1
        ? Decimal.zero
        : postings
              .where((p) => _names.idFor(p.account) == tradeFees)
              .fold(Decimal.zero, (sum, p) => sum + (p.number ?? Decimal.zero));
    for (final Posting(:account, :number, :currency, :cost, :price) in postings) {
      if (number == null || currency == null || cost == null) continue;
      final Decimal more;
      if (number.isNegative) {
        more = Decimal.zero;
      } else {
        more = (cost.total ?? Decimal.zero) + (cost.perUnit ?? Decimal.zero) * number + fees;
      }
      final of = cost.currency ?? price?.currency;
      for (final key in {
        if (of != null)
          (account, currency, of)
        else
          ...paid.keys.where((key) => key.$1 == account && key.$2 == currency),
      }) {
        final before = (units[key] ?? Decimal.zero) - number;
        paid[key] = StatedUnits.paidAfter(before, paid[key] ?? Decimal.zero, number, more);
      }
    }
  }

  /// What the transaction for a trade has in the ledger, which a person can have deleted or changed.
  List<Posting> _postingsNow(String id) {
    final fields = id == _reset ? const <String, Object?>{} : _saved[id] ?? const {};
    final chosen = chosenIn(fields);
    if (chosen.contains('deleted')) return const [];
    if (chosen.contains('postings')) {
      if (Entry.fromFields('transaction', id, fields, _names) case Transaction(:final postings)) {
        return postings;
      }
    }
    return _postingsOf(id);
  }

  static void _count(List<Posting> postings, Map<(String, String, String), Decimal> units) {
    for (final Posting(:account, :number, :currency, :cost, :price) in postings) {
      if (number == null || currency == null || cost == null) continue;
      var of = cost.currency ?? price?.currency;
      if (of == null) {
        // Units that left without saying more are of what was there.
        final there = units.entries.where(
          (one) => one.key.$1 == account && one.key.$2 == currency && !one.value.isZero,
        );
        of = there.length == 1 ? there.single.key.$3 : '';
      }
      final key = (account, currency, of);
      units[key] = (units[key] ?? Decimal.zero) + number;
    }
  }

  /// Counts the units of an event in [left], which has what is there for it, and in [units].
  /// [_happen] makes the transaction, which needs their lots.
  void _addEvent(
    String id,
    InvestmentEvent event,
    Map<(String, String, String), Decimal> left,
    Map<(String, String, String), Decimal> units,
  ) {
    try {
      final postings = event.postings([
        for (final MapEntry(key: (account, commodity, currency), value: number) in left.entries)
          if (!number.isZero)
            Holding(account, number, commodity, Lot(Decimal.zero, currency, event.day)),
      ]);
      if (postings.isEmpty) {
        _impossible[id] = CannotHappen(
          'The ledger has no ${event.commodity} from before ${event.day.iso}.',
        );
      }
      _count(postings, left);
      _count(postings, units);
    } on CannotHappen catch (why) {
      _impossible[id] = why;
      problems.add((Problem('event-impossible', '$why It was left out.'), const {}));
    }
  }

  /// Its transaction for the money is like one that a person enters, so a bank's row can stand for it.
  void _addMoneyOf(String eventId, InvestmentEvent event) {
    if (event.money case EventMoney(
      :final account,
      :final number,
      :final currency,
      :final narration,
    )) {
      entries[moneyId(eventId)] = Transaction(
        Head(event.day),
        narration: narration,
        postings: [
          Posting(_names.idFor(account), number: number, currency: currency),
          Posting(inTransit, number: -number, currency: currency),
        ],
      );
    }
  }

  void _addMoney(HeldRow held) {
    final amount = held.row.amount;
    if (amount == null) {
      return _report(held, 'row-unclear', 'This row has no amount, so add it yourself.');
    }
    if (!amount.isZero) entries[held.entryId] = _moneyEntry(held, amount);
  }

  static Transaction _moneyEntry(HeldRow held, Decimal amount) {
    final HeldStatement(:accountId, statement: Statement(:currency)) = held.from;
    return _entry(held, [
      Posting(accountId, number: amount, currency: currency),
      if (held.row.isOwnMoney)
        Posting(elsewhere, number: -amount, currency: currency)
      else
        _toReview(-amount, currency),
    ]);
  }

  /// What a person made of a row with money. Null if it is still to review.
  Settled? _settled(HeldRow held) {
    var fields = withoutMatch(_saved[held.entryId] ?? const {});
    // One that came with a Beancount file can differ from the row.
    if (fields.isNotEmpty && !isMade(fields)) {
      fields = mergeMade(fields, _moneyEntry(held, held.row.amount!), _renamed);
    }
    final chosen = chosenIn(fields);
    if (chosen.contains('deleted')) return Settled.otherwise;
    if (!chosen.contains('postings')) return null;
    final entry = Entry.fromFields('transaction', held.entryId, fields, _names) as Transaction;
    if (entry.isTrade) return Settled.withUnits;
    final own = _nameOf(held.from.accountId);
    return entry.postings.every((p) => p.account == own || open.contains(p.account))
        ? null
        : Settled.otherwise;
  }

  /// [units] is what each account holds so far, by its name, commodity and the currency of its
  /// cost.
  void _addTrade(HeldRow held, Map<(String, String, String), Decimal> units) {
    final HeldRow(:from, :row) = held;
    final trade = held.trade!;
    final Trade(:commodity, :quantity, :price, :givenBy, :name) = trade;
    final currency = from.statement.currency, whyApart = _money.whyApart[held];
    if (_money.alreadyThere.contains(held)) {
      return _report(held, 'trade-money-apart', '$whyApart So this trade was left out.');
    }
    if (whyApart != null) {
      _report(
        held,
        'trade-money-apart',
        '$whyApart The units are in the ledger, and what they cost is still to review.',
      );
    }
    final isPaidHere = trade.isPaidHere && whyApart == null;
    final worth = price == null ? null : quantity * price;
    final money = row.amount ?? _money.of(held) ?? (worth == null ? null : -worth);
    final isSale = quantity.isNegative, traded = '${quantity.abs().trimmed} ${name ?? commodity}';
    if (quantity.isZero && (money == null || money.isZero)) return;
    // The money moved, whatever is unclear about the units.
    void unclear(String code, String message) {
      _report(held, code, message);
      if (isPaidHere && money != null && !money.isZero) {
        entries[held.entryId] = _moneyEntry(held, money);
      }
    }

    if (money == null) {
      final what = isSale ? 'what $traded were sold for' : 'what $traded cost';
      return _report(held, 'trade-unclear', 'The file doesn’t say $what, so add this yourself.');
    }
    if (quantity.isZero || money.sign == quantity.sign || (price?.isNegative ?? false)) {
      return unclear(
        'trade-unclear',
        'The money and units of this trade in $commodity don’t fit together, so check it and add '
            'it yourself.',
      );
    }
    final heldIn = _places.accountOf(held), key = (_nameOf(heldIn), commodity, currency);
    final after = (units[key] ?? Decimal.zero) + quantity;
    if (after.isNegative) {
      return unclear(
        'sale-without-purchase',
        'This sale of $traded is more than came in before it, so import older files or add the '
            'purchase yourself.',
      );
    }
    units[key] = after;

    // Fees, or what is lost or won by rounding the price. Less than the last digit of the money is
    // neither.
    var rest = worth == null ? Decimal.zero : -worth - money;
    if (money.scale > 0) rest = rest.withScale(money.scale);
    entries[held.entryId] = _entry(held, [
      Posting(
        heldIn,
        number: quantity,
        currency: commodity,
        cost: isSale
            ? CostSpec(currency: currency)
            : price == null
            ? CostSpec(total: -money, currency: currency)
            : CostSpec(perUnit: price, currency: currency),
        price: isSale && price != null ? PriceSpec(number: price, currency: currency) : null,
      ),
      if (!money.isZero)
        isPaidHere
            ? Posting(from.accountId, number: money, currency: currency)
            : switch (givenBy) {
                GivenBy.employer => Posting(vestedShares, number: money, currency: currency),
                GivenBy.dividend => Posting(dividendIncome, number: money, currency: currency),
                null => _toReview(money, currency),
              },
      if (!rest.isZero)
        rest.isNegative && !_isRounding(rest, trade)
            ? _toReview(rest, currency)
            : Posting(tradeFees, number: rest, currency: currency),
      // Worked out from the lots that are sold.
      if (isSale) const Posting(capitalGains),
    ]);
  }

  /// Whether [rest] can be there because the file has only so many digits of the price and the units.
  static bool _isRounding(Decimal rest, Trade trade) {
    Decimal lastDigit(Decimal number) => Decimal(BigInt.one, number.scale);
    final Trade(:quantity, :price) = trade;
    return price != null &&
        rest.abs().compareTo(quantity.abs() * lastDigit(price) + price * lastDigit(quantity)) <= 0;
  }

  // -------------------------------------------------------------------------
  // Investments

  /// Each investment in the files, with the first day it is in one and its latest name.
  late final _investments = _findInvestments();

  Map<String, ({Day first, String? name})> _findInvestments() {
    final seen =
        <(Day, String commodity, String name)>[
          for (final HeldRow(:row) in _bank.rows)
            if (row.trade case Trade(:final commodity, :final name))
              (row.day, commodity, name ?? ''),
          for (final from in _bank.statements)
            if (from.statement.holdings case StatedHoldings(:final day, :final all))
              for (final holding in all)
                // Something of the bank's own that never had any units says nothing here.
                if (holding.ownCode == null || !holding.units.isZero)
                  if (_stated.commodityOf(from, holding) case final commodity?)
                    (day, commodity, holding.name ?? ''),
        ]..sort((a, b) {
          final byDay = a.$1.compareTo(b.$1);
          return byDay != 0 ? byDay : a.$3.compareTo(b.$3);
        });
    final found = <String, ({Day first, String? name})>{};
    for (final (day, commodity, name) in seen) {
      final before = found[commodity];
      found[commodity] = (first: before?.first ?? day, name: name.isEmpty ? before?.name : name);
    }
    return found;
  }

  /// Names those investments whose code in the ledger says little.
  void _addNames() {
    final named = {
      for (final entry in _ledger)
        if (entry is Commodity && entry.id != commodityId(entry.currency)) entry.currency,
    };
    _investments.forEach((commodity, known) {
      final id = commodityId(commodity), name = known.name;
      if (name == null || named.contains(commodity)) return;
      entries[id] = Commodity(
        Head(known.first, meta: {nameOfCommodity: TextValue(name)}),
        commodity,
      );
    });
  }

  /// What the bank says investments were worth gives their prices. If it differs between accounts,
  /// the one with the most units has the most exact.
  void _addPrices() {
    final best = <String, (Decimal units, Price, HeldStatement)>{};
    for (final from in _bank.statements) {
      final Statement(:currency, :holdings) = from.statement;
      if (holdings == null) continue;
      for (final holding in holdings.all) {
        final StatedHolding(:units, :worth) = holding;
        final commodity = _stated.commodityOf(from, holding);
        if (commodity == null || units.sign <= 0 || worth.sign <= 0) continue;
        final id = priceId(commodity, currency, holdings.day);
        final price = Price(Head(holdings.day), commodity, _perUnit(worth, units), currency);
        final other = best[id];
        final isBetter = switch (other == null ? 1 : units.compareTo(other.$1)) {
          // Not by the order of the files, so that all devices agree.
          0 when price.number == other!.$2.number => from.id.compareTo(other.$3.id) < 0,
          0 => price.number < other!.$2.number,
          final more => more > 0,
        };
        if (isBetter) best[id] = (units, price, from);
      }
    }
    best.forEach((id, found) {
      final (_, price, from) = found;
      entries[id] = price;
      priceFiles[id] = from.fileId;
    });
  }

  /// The shortest price at which [units] are [worth] what the bank says.
  static Decimal _perUnit(Decimal worth, Decimal units) {
    final exact = worth / units;
    for (var scale = 2; scale < exact.scale; scale++) {
      final price = exact.withScale(scale);
      if ((price * units).withScale(worth.scale) == worth) return price;
    }
    return exact;
  }

  void _reportDisagreement(Disagreement between) {
    final Disagreement(:used, :other, :trades, :isPrice) = between;
    final Trade(:commodity, :quantity) = used.trade!;
    Decimal said(HeldRow held) => (isPrice ? held.trade!.price : held.row.amount)!;
    problems.add((
      Problem(
        BookProblem.tradesDisagree,
        '${used.from.fileName} and ${other.from.fileName} give different '
        '${isPrice ? 'prices' : 'amounts'} for ${trades == 1 ? 'a trade' : '$trades trades'}: '
        '${said(used)} and ${said(other)} ${used.from.statement.currency} for '
        '${quantity.abs().trimmed} $commodity on ${used.row.day.iso}'
        '${trades == 1 ? '' : ', for example'}. What the first file says is used. One of them is '
        'wrong, so undo its import, and import the other files in it again.',
        fileId: other.from.fileId,
      ),
      {used.from.fileId, other.from.fileId},
    ));
  }

  static Posting _toReview(Decimal number, String currency) => Posting(
    number.isNegative ? incomeToReview : expensesToReview,
    number: number,
    currency: currency,
  );

  static Transaction _entry(HeldRow held, List<Posting> postings) {
    final StatementRow(:day, :purchased, :reference, :foreign, :text) = held.row;
    return Transaction(
      Head(
        day,
        meta: {
          if (purchased != null) 'purchased': DayValue(purchased),
          if (reference != null) 'reference': TextValue(reference),
          if (foreign != null)
            'foreign': Scanner.isCurrency(foreign.currency)
                ? foreign
                : TextValue('${foreign.number} ${foreign.currency}'),
        },
      ),
      flag: postings.any((p) => p.account == expensesToReview || p.account == incomeToReview)
          ? '!'
          : '*',
      narration: text,
      postings: postings,
    );
  }

  void _report(HeldRow held, String code, String message) => problems.add((
    Problem(
      code,
      message,
      source: held.from.fileName,
      line: held.row.line,
      fileId: held.from.fileId,
    ),
    {held.from.fileId},
  ));

  // -------------------------------------------------------------------------
  // Matches

  /// Which rows are transfers or stand for what a person entered.
  late final matches = Matches(
    rows: _bankRows(),
    typed: _typed,
    imported: _imported,
    links: _links,
    references: _references,
    decisions: _decisions,
    open: open,
    inTransit: _nameOf(inTransit),
    toReview: (number) => _nameOf(_toReview(number, '').account),
  );

  /// The names of the accounts for what nobody has settled.
  late final toSettle = {
    for (final id in [expensesToReview, incomeToReview, inTransit]) _nameOf(id),
  };

  /// The same, with those that no file is about: a row there still waits for the one of the other bank.
  late final open = {
    ...toSettle,
    _nameOf(elsewhere),
    for (final fields in _saved.values)
      // What a person chose for one that is a side of a transfer now is only among their choices.
      for (final postings in [
        fields['postings'],
        (fields[editOf('postings')] as List<Object?>?)?.firstOrNull,
      ])
        if (postings is List<Object?>)
          for (final posting in postings.cast<Fields>())
            if (posting['account'] case final String id when isElsewhere(id)) _nameOf(id),
  };

  /// What transfers an entry is part of according to a Beancount file, by its id.
  final _links = <String, Set<String>>{};

  /// The fields of every entry that the files lead to, or once led to, as they are without any
  /// match.
  late final Map<String, Fields> _alone = _merged();

  late final _pads = {for (final id in _names.bankAccounts.keys) _padId(id)};
  late final _openings = {
    for (final id in [...appAccounts, ..._names.bankAccounts.keys]) openId(id),
    ..._pads,
  };

  Map<String, Fields> _merged() {
    final edits = <String, Fields>{};
    _bank.moved.forEach((from, to) {
      final moving = editsIn(_saved[from] ?? const {});
      if (moving.isEmpty || editsIn(_saved[to] ?? const {}).isNotEmpty) return;
      edits[from] = const {};
      edits[to] = moving;
    });
    final resetMoney = _reset == null ? null : moneyId(_reset);
    Fields merge(String id, Entry? entry) {
      var now = withoutMatch(_saved[id] ?? const {});
      if (edits[id] case final moved?) now = {...withoutEdits(now), ...moved};
      // An event that is said again brings its money again, also if that was deleted with it.
      if (id == resetMoney) now = withoutEdits(now);
      final (fields, links) = withoutTransfer(now);
      if (links.isNotEmpty) _links[id] = links;
      return mergeMade(fields, entry, _renamed);
    }

    // What a person did to a row with money goes on in the transaction for its trade.
    final inTrades = <String>{};
    _money.inTrades.forEach((trade, rows) {
      for (final HeldRow(:entryId) in rows) {
        inTrades.add(entryId);
        final moving = {...edits[entryId] ?? editsIn(_saved[entryId] ?? const {})}
          ..remove(editOf('postings'));
        final own = edits[trade.entryId] ?? editsIn(_saved[trade.entryId] ?? const {});
        if (moving.isNotEmpty && own.isEmpty) edits[trade.entryId] = moving;
      }
    });
    return {
      for (final MapEntry(key: id, value: entry) in entries.entries) id: merge(id, entry),
      for (final MapEntry(key: id, value: fields) in _saved.entries)
        if (inTrades.contains(id))
          // Also if it came with a Beancount file. Nothing of it is left to keep.
          id: mergeMade({...withoutEdits(withoutMatch(fields)), ...asMade}, null, _renamed)
        else if (isMade(fields) && !entries.containsKey(id))
          if (!_openings.contains(id) && !_interestDays.containsKey(id) && !isEvent(id))
            id: isInterest(fields) ? asGone(fields) : merge(id, null),
    };
  }

  /// The rows with money, those that only a person's changes keep here included. By id, so that the
  /// order of the files makes no difference.
  Map<String, BankRow> _bankRows() {
    for (final HeldRow(:entryId, :row) in _bank.statements.expand((from) => from.rows)) {
      if (_alone[entryId]?.containsKey(editOf('meta')) ?? false) continue;
      _note(entryId, reference: row.reference, foreign: row.foreign);
    }
    final held = {
      for (final row in _bank.rows)
        if (row.row.trade == null && row.tradeId == null) row.entryId: row,
    };
    final trades = {
      for (final row in _bank.rows)
        if (row.trade case Trade(isPaidHere: false)) row.entryId: row,
    };
    final accounts = {
      for (final MapEntry(key: id, value: bank) in _names.bankAccounts.entries) _nameOf(id): bank,
    };
    final ids = [
      for (final MapEntry(key: id, value: fields) in _alone.entries)
        if (fields['type'] == 'transaction' && !isDeleted(fields)) id,
    ]..sort();
    return {
      for (final id in ids)
        // What paid for units is settled.
        if (!_stated.paying.contains(id))
          id: ?switch (trades[id]) {
            final trade? => _tradeRow(id, trade),
            null => _bankRow(id, _alone[id]!, held[id], accounts),
          },
    };
  }

  /// The amounts in other currencies that any of the files gives a row, by the id of its
  /// transaction, and the ids of those with each reference.
  ///
  /// Of rows that are alike, a Beancount export can give each the id that another has here. So what
  /// it says of one counts, and not what the files say.
  final _foreign = <String, List<AmountValue>>{}, _references = <String, Set<String>>{};

  void _note(String id, {String? reference, AmountValue? foreign}) {
    if (reference != null) (_references[reference] ??= {}).add(id);
    if (foreign != null) (_foreign[id] ??= []).add(foreign);
  }

  void _noteMeta(String id, Meta meta) => _note(
    id,
    reference: switch (meta['reference']) {
      TextValue(:final text) => text,
      _ => null,
    },
    foreign: switch (meta['foreign']) {
      final AmountValue amount => amount,
      _ => null,
    },
  );

  /// Null if the file says who paid, or if nobody did.
  BankRow? _tradeRow(String id, HeldRow held) {
    if (entries[id] case Transaction(:final postings)) {
      final account = moneyToReview(isSale: held.trade!.quantity.isNegative);
      final money = postings
          .where((p) => p.account == account)
          .fold<Posting?>(
            null,
            (most, p) => most == null || p.number!.abs() > most.number!.abs() ? p : most,
          );
      if (money == null) return null;
      final HeldRow(:from, row: StatementRow(:day, :purchased, :text), :trade) = held;
      final fields = _alone[id]!;
      return BankRow(
        id: id,
        bank: _accounts[from.accountId]!,
        account: _nameOf(from.accountId),
        currency: from.statement.currency,
        amount: -money.number!,
        day: day,
        purchased: purchased,
        text: [text, ?trade!.name].join(' '),
        chosen: chosenIn(fields),
        isTrade: true,
        read: () => Entry.fromFields('transaction', id, fields, _names) as Transaction,
      );
    }
    return null;
  }

  BankRow? _bankRow(String id, Fields fields, HeldRow? held, Map<String, BankAccount> accounts) {
    Transaction read() => Entry.fromFields('transaction', id, fields, _names) as Transaction;
    final chosen = chosenIn(fields);
    if (chosen.contains('postings')) {
      final others = read().postings.where((p) => !accounts.containsKey(p.account));
      if (others.isNotEmpty && others.every((p) => open.contains(p.account))) {
        chosen.remove('postings');
      }
    }
    if (held != null) {
      if (chosen.contains('meta')) _noteMeta(id, read().head.meta);
      final HeldRow(:from, row: StatementRow(:day, :purchased, :amount, :text)) = held;
      return BankRow(
        id: id,
        bank: _accounts[from.accountId]!,
        account: _nameOf(from.accountId),
        currency: from.statement.currency,
        amount: amount!,
        day: day,
        purchased: purchased,
        text: text,
        foreign: _foreign[id] ?? const [],
        chosen: chosen,
        isOwnMoney: held.row.isOwnMoney,
        read: read,
      );
    }
    // A trade, or a row that no file shows any more.
    if (entries.containsKey(id)) return null;
    final entry = read();
    final own = entry.postings.where((p) => accounts.containsKey(p.account)).firstOrNull;
    if (own case Posting(:final account, :final number?, :final currency?, cost: null)) {
      _noteMeta(id, entry.head.meta);
      return BankRow(
        id: id,
        bank: accounts[account],
        account: account,
        currency: currency,
        amount: number,
        day: entry.day,
        text: entry.narration ?? '',
        foreign: _foreign[id] ?? const [],
        chosen: chosen,
        read: () => entry,
      );
    }
    return null;
  }

  /// What people entered. The transactions of an older export aren't among it: their ids say that
  /// they are rows, which this ledger may have a file for later.
  late final _typed = {
    for (final entry in _ledger)
      if (entry is Transaction && !_alone.containsKey(entry.id) && !isEvent(entry.id!))
        if (!IdMaker.isOfContents(entry.id!)) entry.id!: entry,
    for (final id in _said.all.keys.map(moneyId))
      if (_alone[id] case final fields? when entries.containsKey(id) && !isDeleted(fields))
        id: Entry.fromFields('transaction', id, fields, _names) as Transaction,
  };

  /// The sides of transfers that came with a Beancount file and that no bank file shows.
  late final _imported = {
    for (final entry in _ledger)
      if (entry is Transaction && !_alone.containsKey(entry.id))
        if (entry.head.links.where(isTransferLink).toSet() case final links when links.isNotEmpty)
          entry.id!: ?_importedSide(entry, links),
  };

  BankRow? _importedSide(Transaction entry, Set<String> links) {
    final transit = _nameOf(inTransit);
    final side = entry.postings.where((p) => p.account == transit).firstOrNull;
    final own = entry.postings.where((p) => p.account != transit).firstOrNull;
    if (side?.number == null || own?.number == null || own?.currency == null) return null;
    _links[entry.id!] = links;
    return BankRow(
      id: entry.id!,
      bank: null,
      account: own!.account,
      currency: own.currency!,
      amount: own.number!,
      day: entry.day,
      text: entry.narration ?? '',
      read: () => entry,
    );
  }

  // -------------------------------------------------------------------------
  // Changes

  /// What has to be saved so that the ledger matches the files, apart from the files themselves.
  /// [settings] are the ledger's.
  List<Change> changesTo(Iterable<Setting> settings) {
    final hidden = {for (final TypedMatch(:typed) in matches.typed) typed};
    final wanted = {..._alone};
    if (_saved[_reset] case final fields?) {
      wanted[_reset!] = mergeMade(withoutEdits(fields), entries[_reset], _renamed);
    }
    for (final BankRow(:id, :entry, :typed, :partner) in matches.matched) {
      final alone = matches.linkedOnly.contains(id)
          ? withLink(_alone[id]!, transferLink(id, partner!.id))
          : _alone[id]!;
      final fields = {'type': entry.kind, ...entry.toFields(_names)};
      wanted[id] = asMatched(
        alone,
        fields,
        isInFile: entries.containsKey(id),
        typed: typed,
        partner: partner?.id,
      );
    }

    final interest = {
      for (final MapEntry(key: id, value: (:account, currency: _, day: _)) in _interestDays.entries)
        id: ?_interestUnder(id, account),
    };
    final others = [
      for (final entry in _ledger)
        if (!wanted.containsKey(entry.id) && !_openings.contains(entry.id) && !isEvent(entry.id!))
          if (!hidden.contains(entry.id) && !interest.containsKey(entry.id)) entry,
      for (final MapEntry(key: id, value: fields) in wanted.entries)
        if (!isDeleted(fields) && fields['type'] != null && !hidden.contains(id))
          Entry.fromFields(fields['type']! as String, id, fields, _names),
    ];
    _happen(others, wanted, settings);
    _addInterest(others, wanted, interest, settings);
    final inUse = {
      for (final entry in others)
        if (entry is Transaction)
          for (final p in entry.postings)
            if (_names.idFor(p.account) case final id
                when opensAccounts(wanted[entry.id] ?? _saved[entry.id]!) || _isOpenedHere(id))
              id,
    };
    final openings = {..._openings, for (final id in inUse) openId(id)};
    others.removeWhere((entry) => openings.contains(entry.id));
    final opened = _openAll(others, inUse, settings);
    for (final id in openings) {
      final now = _saved[id] ?? const {};
      // An open that only came with a Beancount file goes when its import does. A pad is always the
      // app's, also if an undo has left only part of it.
      final isOurs = isMade(now) || now.isNotEmpty && _pads.contains(id);
      if (opened[id] != null || isOurs) wanted[id] = mergeMade(now, opened[id], _renamed);
    }
    return [
      ..._decisions.changes,
      for (final MapEntry(key: id, value: fields) in wanted.entries)
        if (!_isGone(_saved[id] ?? const {}, fields))
          if (changesBetween(_saved[id] ?? const {}, fields) case final patch?)
            Change('entry', id, patch),
    ];
  }

  /// Adds the transactions for what happened to investments, each with the lots that there are before
  /// it. [others] are all other entries in the ledger.
  void _happen(List<Entry> others, Map<String, Fields> wanted, Iterable<Setting> settings) {
    if (_happenings.isEmpty) return;
    final about = {for (final event in _happenings.values) event.commodity};
    // Only these say which lots there are, and booking them all again for each event takes time.
    final traded = [
      for (final entry in others)
        if (entry is Transaction)
          if (entry.postings.any(
            (p) => p.isUnits && (p.currency == null || about.contains(p.currency)),
          ))
            entry,
    ];
    final opens = [...others.whereType<Open>()], opened = {for (final open in opens) open.account};
    // As [_openAll] does.
    for (final name in {
      for (final entry in traded)
        for (final p in entry.postings) p.account,
    }) {
      if (!opened.contains(name)) opens.add(Open(Head(Day(1, 1, 1)), name, booking: 'FIFO'));
    }
    final events = _happenings.entries.toList()
      ..sort((a, b) {
        final byDay = a.value.day.compareTo(b.value.day);
        return byDay != 0 ? byDay : a.key.compareTo(b.key);
      });
    for (final MapEntry(key: id, value: event) in events) {
      final saved = _saved[id] ?? const <String, Object?>{};
      final now = id == _reset ? withoutEdits(saved) : saved;
      final entry = _transactionFor(id, event, [...opens, ...traded], settings);
      if (entry == null && now.isEmpty) continue;
      // One that can't have happened isn't there, also if a person changed something about it.
      final fields = wanted[id] = entry == null && !isImported(now)
          ? asGone(now)
          : mergeMade(now, entry, _renamed);
      if (isDeleted(fields)) continue;
      final made = Entry.fromFields('transaction', id, fields, _names);
      others.add(made);
      traded.add(made as Transaction);
    }
  }

  Transaction? _transactionFor(
    String id,
    InvestmentEvent event,
    List<Entry> before,
    Iterable<Setting> settings,
  ) {
    if (_impossible.containsKey(id)) return null;
    final head = Head(
      event.day,
      meta: {eventDetail: TextValue(event.type), ...event.details},
      id: id,
    );
    final marker = Transaction(head);
    final book = Book.of([
      for (final entry in before)
        if (Entry.compare(entry, marker) < 0) entry,
    ], settings: settings);
    try {
      final postings = event.postings(book.holdings());
      if (postings.isEmpty) return null;
      return Transaction(
        head,
        narration: event.narration,
        postings: [
          for (final posting in postings)
            changedPosting(
              posting,
              // The app's own accounts go by their id there, whatever a person calls them.
              account: const {inTransit, capitalGains, rounding}.contains(posting.account)
                  ? posting.account
                  : _names.idFor(posting.account),
            ),
        ],
      );
    } on CannotHappen catch (why) {
      // Some of the units have no lot that can be told.
      _impossible[id] = why;
      return null;
    }
  }

  /// Whether the app opened an account. It then stays open for as long as anything uses it, because an
  /// import leaves out an open that is just like the app's.
  bool _isOpenedHere(String account) {
    final now = _saved[openId(account)] ?? const {};
    return isMade(now) && !isDeleted(now);
  }

  /// The days at whose start there is a balance of a loan, by the id of the entry with the interest up
  /// to it. Only of loans of which no file has any rows.
  late final _interestDays = {
    for (final MapEntry(key: (account, currency), value: tally) in _tallies.entries)
      if (tally.isLoan)
        for (final day in {
          ...tally.balances.keys,
          for (final entry in _ledger)
            if (entry is Balance && entry.currency == currency && entry.account == _nameOf(account))
              entry.day,
        })
          interestId(account, currency, day): (account: account, currency: currency, day: day),
  };

  /// The account that the interest in the entry with this [id] is filed under, by its id. Null if a
  /// person deleted the entry or split it. Then it stays as they want it.
  String? _interestUnder(String id, String loan) {
    final fields = _saved[id] ?? const {};
    if (chosenIn(fields).contains('deleted')) return null;
    final postings = _filedAs(fields);
    if (postings == null) return loanInterest;
    final others = [
      for (final posting in postings.cast<Fields>())
        if (posting['account'] case final String account when _nameOf(account) != _nameOf(loan))
          account,
    ];
    return postings.length == 2 ? others.singleOrNull : null;
  }

  /// The postings that a person chose for the interest on a loan, or that came with a Beancount file.
  static List<Object?>? _filedAs(Fields fields) => switch (fields[editOf('postings')]) {
    [final List<Object?> postings] => postings,
    _ => isInterest(fields) ? null : fields['postings'] as List<Object?>?,
  };

  /// Adds the interest that explains why more is owed for a loan than [others] lead to, and takes away
  /// what no longer does. [filedUnder] has the entries that the app keeps, with the account of each.
  void _addInterest(
    List<Entry> others,
    Map<String, Fields> wanted,
    Map<String, String> filedUnder,
    Iterable<Setting> settings,
  ) {
    if (filedUnder.isEmpty) return;
    final owed = {
      for (final entry in others)
        if (entry case Balance(:final account, :final currency, :final day, :final number))
          (account, currency, day): -number,
    };
    final book = Book.of(others, settings: settings);
    final gaps = {for (final gap in book.gaps) (gap.account, gap.currency, gap.to): gap};
    // The interest would hide a payment that is there twice.
    bool isClear(BalanceGap gap) =>
        !isAskedAbout(gap, entries: others, questions: matches.questions);
    filedUnder.forEach((id, under) {
      final (:account, :currency, :day) = _interestDays[id]!;
      final name = _nameOf(account), now = _saved[id] ?? const {};
      final interest = switch (gaps[(name, currency, day)]) {
        final gap? when gap.from != null && isClear(gap) => interestIn(
          gap,
          owedDays: owedDaysIn(
            book,
            owed: owed[(name, currency, gap.from!)]!,
            isInterest: filedUnder.containsKey,
            account: name,
            currency: currency,
            from: gap.from!,
            to: day,
          ),
        ),
        _ => null,
      };
      if (interest == null) {
        if (now.isNotEmpty) wanted[id] = asGone(now);
        return;
      }
      final entry = interestEntry(
        interest,
        accountId: account,
        currency: currency,
        day: day,
        filedUnder: under,
      );
      // What a person chose has the amount of that time. Only the account in it counts, but it stays
      // as they wrote it, so that they can take it back.
      final chosen = under == loanInterest ? now[editOf('postings')] : [_filedAs(now)];
      final fields = wanted[id] = {
        ...mergeMade(
          {
            ...now,
            if (now.isNotEmpty) 'postings': entry.toFields(const PlainAccounts())['postings'],
          }..remove(editOf('postings')),
          entry,
          _renamed,
        ),
        editOf('postings'): ?chosen,
        ...interestMark,
      };
      others.add(Entry.fromFields('transaction', id, fields, _names));
    });
  }

  /// As [Places.areByOwnersOf].
  bool placesUnitsByOwnersOf(String account) => _places.areByOwnersOf(account);

  /// Whether an entry was deleted and stays so. The rest of it is left as it was then, because an
  /// undo brings it back that way, and a redo only deletes what hasn't changed since.
  static bool _isGone(Fields now, Fields wanted) =>
      isDeleted(now) && isDeleted(wanted) && sameJson(editsIn(now), editsIn(wanted));

  /// An entry from a Beancount file names its accounts, and some are bank accounts here.
  Fields _renamed(Fields own) => {
    'type': own['type'],
    ...Entry.fromFields(own['type']! as String, null, own, _names).toFields(_names),
  };

  /// Opens every bank account on the day before anything happens in it, and gives it the money it had
  /// before its first row or balance, which can be long after units that its files don't show. Also
  /// opens those [inUse] that nobody has opened. [others] are all other entries in the ledger, whoever
  /// made them.
  Map<String, Entry> _openAll(List<Entry> others, Set<String> inUse, Iterable<Setting> settings) {
    final firstUse = <String, Day>{}, opened = <String, Day>{}, withLots = <String>{};
    final firstMoney = <String, Day>{}, firstBalance = <String, Day>{};
    void use(String account, Day day, {bool isMoney = false}) {
      firstUse[account] = _earliest([day, ?firstUse[account]]);
      if (isMoney) firstMoney[account] = _earliest([day, ?firstMoney[account]]);
    }

    for (final entry in others) {
      switch (entry) {
        case Open(:final account, :final day):
          opened[account] = day;
        case Transaction(:final postings):
          for (final posting in postings) {
            use(posting.account, entry.day, isMoney: !posting.isUnits);
            if (posting.isUnits) withLots.add(posting.account);
          }
        case Balance(:final account, :final day):
          use(account, day, isMoney: true);
          firstBalance[account] = _earliest([day, ?firstBalance[account]]);
        case Note(:final account) || Document(:final account):
          use(account, entry.day);
        case Pad(:final account, :final from):
          use(account, entry.day);
          use(from, entry.day);
        default:
          break;
      }
    }
    for (final MapEntry(key: (id, _), value: tally) in _tallies.entries) {
      if (tally.first case final day?) use(_nameOf(id), day, isMoney: true);
    }

    final opens = <String, Open>{};
    void open(String id, Day day, {String? booking}) {
      if (!opened.containsKey(_nameOf(id))) opens[id] = Open(Head(day), id, booking: booking);
    }

    final starts = {
      for (final id in _names.bankAccounts.keys)
        if (firstUse[_nameOf(id)] case final day?) id: _dayBefore(day),
    };
    starts.forEach((id, day) {
      open(id, day, booking: withLots.contains(_nameOf(id)) ? 'FIFO' : null);
    });
    for (final id in {if (starts.isNotEmpty) ...appAccounts, ...inUse}) {
      final day = firstUse[_nameOf(id)];
      if (starts.containsKey(id)) continue;
      if ((id == inTransit || id == elsewhere) && day == null) continue;
      open(
        id,
        _earliest([...starts.values, if (day != null) _dayBefore(day)]),
        booking: withLots.contains(_nameOf(id)) ? 'FIFO' : null,
      );
    }
    if (opens.isEmpty && starts.isEmpty) return const {};

    final book = Book.of([
      ...others,
      for (final Open(:head, :account, :booking) in opens.values)
        Open(head, _nameOf(account), booking: booking),
    ], settings: settings);
    // Beancount checks a balance before it pads, so the pad has to be on an earlier day. But if a
    // person opened it on the day of its first money, it can't hold anything the day before.
    Day padded(String id) {
      final name = _nameOf(id), first = firstMoney[name] ?? firstUse[name]!;
      final isEarlier = (firstBalance[name]?.compareTo(first) ?? 0) > 0;
      return opened[name] == first && isEarlier ? first : _dayBefore(first);
    }

    final unexplained = {
      for (final gap in book.gaps)
        if (gap.from == null) gap.account,
    };
    return {
      for (final MapEntry(key: id, value: entry) in opens.entries) openId(id): entry,
      for (final id in starts.keys)
        if (unexplained.contains(_nameOf(id)))
          _padId(id): Pad(Head(padded(id)), id, from: openingBalances),
    };
  }
}

/// The metadata of a [Commodity] that has its name.
const nameOfCommodity = 'name';

/// The id of the entry that names an investment.
String commodityId(String commodity) => IdMaker.of(['commodity', commodity]);

/// The id of the entry that checks a balance.
String balanceId(String accountId, String currency, Day day) =>
    IdMaker.of(['balance', accountId, currency, day.iso], day: day);

/// The id of the entry with what a bank says that one unit was worth.
String priceId(String commodity, String currency, Day day) =>
    IdMaker.of(['price', commodity, currency, day.iso], day: day);

Day _dayBefore(Day day) => day == Day(1, 1, 1) ? day : day.addDays(-1);

/// What the files say about one bank account in one currency.
class _Tally {
  Day? first, last;
  int rows = 0, trades = 0;
  bool hasOldUnits = false;

  /// Whether a file says what is owed for it as a loan.
  bool isOwed = false;

  /// Whether that is all that the files say. With rows, the interest is one of them.
  bool get isLoan => isOwed && rows == 0;

  /// What it held at the start of a day.
  final balances = <Day, Decimal>{};

  void count(StatementRow row) {
    final day = row.day;
    rows++;
    if (row.trade case Trade(isPaidHere: false)) trades++;
    first = first == null ? day : _earliest([first!, day]);
    if (last == null || day.compareTo(last!) > 0) last = day;
  }
}

Day _earliest(Iterable<Day> days) => days.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
