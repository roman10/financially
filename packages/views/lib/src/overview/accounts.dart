import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/opens.dart';
import '../shared/places.dart';
import '../shared/cover.dart';
import '../shared/whose.dart';
import '../shared/words.dart';
import 'held.dart';

/// What the files say about an account in one month, and what shows that.
class MonthCell {
  const MonthCell(this.known, this.opens);
  final Known known;

  /// Null if there is nothing to show.
  final Place? opens;
}

/// One account, with all that is in it.
class AccountRow {
  const AccountRow({
    required this.account,
    required this.name,
    required this.belongsTo,
    required this.trouble,
    required this.missing,
    required this.note,
    required this.worth,
    required this.change,
    required this.cells,
    required this.opens,
  });

  /// The one in the ledger, which nobody sees.
  final String account;
  final String name;

  /// Whose it is, such as “Adrian, Mei”. If the screen is about one person, the part they have, such
  /// as “half”. Empty if nobody has said, or if all of it is that person's.
  final String belongsTo;

  /// What is wrong with [worth], such as “no file since August”. Empty if nothing is, as far as is
  /// known.
  final String trouble;

  /// What the bank's balances count and no row has, such as “−S$42.00 missing”. Mostly empty.
  final String missing;

  /// Everything that a person has to look at: [trouble] and [missing].
  String get problem => [trouble, missing].where((text) => text.isNotEmpty).join(', ');

  /// What else to know about [worth], such as “US$38,400.00, as of 3 Nov”. Often empty.
  final String note;

  /// In the main currency, without what can't be counted: [problem] and [note] say what that is. Null
  /// if nothing can.
  final Money? worth;

  /// How much more that is than a month before. Null if either isn't known.
  final Money? change;

  /// One for each month. Empty if no bank file is about the account.
  final List<MonthCell> cells;

  /// The account, still about the same person and month.
  final AccountsPlace opens;
}

/// The accounts of one kind, such as “Cards”.
class AccountGroup {
  const AccountGroup({
    required this.name,
    required this.isOwed,
    required this.worth,
    required this.change,
    required this.rows,
  });
  final String name;

  /// Whether what is in it is owed.
  final bool isOwed;
  final Money worth;

  /// How much more that is than a month before. Null if that isn't known of any of the [rows].
  final Money? change;
  final List<AccountRow> rows;
}

/// Money or units that aren't in any total, because nobody knows what they are worth or how much
/// there is, or because no file shows where they went.
class LeftOut {
  const LeftOut(this.text, this.why, this.opens, {this.isInProblem = false});
  final String text, why;
  final Place opens;

  /// Whether the [AccountRow.problem] or [AccountRow.note] of its account says it too.
  final bool isInProblem;
}

/// Whether what is in a group with this name is owed.
bool isOwed(String group) => _Kind.values.any((kind) => kind.isOwed && kind.title == group);

enum _Kind {
  cash('Cash'),
  investments('Investments'),
  retirement('Retirement'),
  property('Property'),
  valuables('Valuables'),
  cards('Cards'),
  loans('Loans');

  const _Kind(this.title);
  final String title;
  bool get isOwed => this == cards || this == loans;
}

/// Banks that only invest, so that what they hold in cash isn't money to spend either.
const _brokers = {'Saxo', 'Morgan Stanley', 'StashAway', 'Interactive Brokers', 'Tiger Brokers'};

/// Whether what is owed in [account] is for a card, so that it isn't a loan.
bool isCard(String account, BankAccount? bank) {
  final parts = {...account.split(':'), ...?bank?.ledgerAccount.split(':')};
  return parts.contains('Card') || bank != null && !parts.contains('Loan');
}

/// [units] has the kinds of what is in the account besides money.
_Kind _kindOf(
  String account,
  BankAccount? bank, {
  required Set<AssetKind> units,
  required bool onlyTrades,
}) {
  final parts = {...account.split(':'), ...?bank?.ledgerAccount.split(':')};
  if (account.startsWith('Liabilities:')) {
    return isCard(account, bank) ? _Kind.cards : _Kind.loans;
  }
  if (parts.contains('CPF') || parts.contains('SRS')) return _Kind.retirement;
  if (units.contains(AssetKind.property)) return _Kind.property;
  if (units.contains(AssetKind.collectible)) return _Kind.valuables;
  final isInvested = units.isNotEmpty || onlyTrades || _brokers.contains(bank?.bank);
  return isInvested ? _Kind.investments : _Kind.cash;
}

/// Everything on the screen that is about accounts, for the month at [index] of [Wealth.months]. The
/// cells are for the [count] months from the one at [first].
///
/// An account that had nothing in it has no row, and what isn't due yet is in the row of what it is
/// for. The one to [keep] always has its own.
class Accounts {
  Accounts(
    this._now,
    this._wealth,
    this.index, {
    required this.first,
    required this.count,
    required this.today,
    this.keep,
  }) {
    _rows.addAll(_makeRows());
  }
  final LedgerNow _now;
  final Wealth _wealth;
  final int index, first, count;
  final Day today;
  final String? keep;

  late final Month _month = _wealth.months[index];

  /// Null if the ledger has nothing from before the month, so that nothing changed in it.
  late final List<Pile>? _pilesBefore = switch (_now.ledger.book.transactions.firstOrNull?.day) {
    final first? when index > 0 && first.month.compareTo(_month) < 0 => _wealth.at(index - 1),
    _ => null,
  };
  late final List<Pile> _piles = _wealth.at(index);
  late final Map<PileKey, AccountCover> _covers = {
    for (final cover in _now.cover.accounts)
      if (_wealth.has(cover.state.name)) (cover.state.name, cover.state.currency): cover,
  };

  final _rows = <(_Kind, AccountRow)>[];

  /// The group that each pile is in.
  final _kinds = <PileKey, _Kind>{};

  /// The name of the group that a pile is in. Null if it is in none.
  String? groupOf(PileKey key) => _kinds[key]?.title;

  /// Whether it is money to spend, which is what the group of that name has.
  bool isCash(PileKey key) => _kinds[key] == _Kind.cash;

  /// What the worth of each account is made of.
  final _keys = <String, List<PileKey>>{};

  /// The accounts with what isn't due yet for something, by the account of that.
  final _notDueFor = <String, Set<String>>{};

  /// What each group was worth at the end of every month, by its name, in the order of [groups].
  Map<String, List<Decimal>> get worthByGroup {
    final sums = <_Kind, List<Decimal>>{};
    for (var i = 0; i < _wealth.months.length; i++) {
      for (final Pile(:account, :amount, :worth) in _wealth.at(i)) {
        final kind = _kinds[(account, amount.currency)];
        if (worth == null || kind == null) continue;
        final all = sums[kind] ??= List.filled(_wealth.months.length, Decimal.zero);
        all[i] += worth.amount;
      }
    }
    return {for (final kind in _Kind.values) kind.title: ?sums[kind]};
  }

  /// What the row of [account] was worth at the end of each month of [Wealth.months], from the first
  /// that says something about it. A month is an estimate if a price in it is from later.
  List<({Month month, Money worth, bool isEstimate})> lineOf(String account) {
    final keys = _keys[account] ?? const <PileKey>[],
        line = <({Month month, Money worth, bool isEstimate})>[];
    for (final (i, month) in _wealth.months.indexed) {
      final piles = [
        for (final pile in _wealth.at(i))
          if (keys.contains((pile.account, pile.amount.currency))) pile,
      ];
      if (line.isEmpty) {
        final isKnown = piles.any(
          (pile) => !_wealth.isBeforeFiles((pile.account, pile.amount.currency), i),
        );
        if (!isKnown) continue;
      }
      line.add((
        month: month,
        worth: sumOf([for (final pile in piles) ?pile.worth], _now.mainCurrency),
        isEstimate: piles.any(
          (pile) => pile.quote?.steps.any((step) => step.day.compareTo(month.last) > 0) ?? false,
        ),
      ));
    }
    return line;
  }

  List<AccountGroup> get groups => [
    for (final kind in _Kind.values)
      if ([
            for (final (of, row) in _rows)
              if (of == kind) row,
          ]
          case final rows when rows.isNotEmpty)
        AccountGroup(
          name: kind.title,
          isOwed: kind.isOwed,
          worth: sumOf([for (final row in rows) ?row.worth], _now.mainCurrency),
          change: rows.every((row) => row.change == null)
              ? null
              : sumOf([for (final row in rows) ?row.change], _now.mainCurrency),
          rows: rows,
        ),
  ];

  /// How many accounts had nothing in them and no file in any of the months.
  int idle = 0;

  /// What isn't in the net worth.
  final leftOut = <LeftOut>[];

  List<(_Kind, AccountRow)> _makeRows() {
    // Every account with the currencies that it has balances in.
    final byAccount = <String, Set<String>>{};
    for (final (account, currency) in _covers.keys) {
      (byAccount[account] ??= {}).add(currency);
    }
    for (final (account, unit) in _wealth.keys) {
      final currencies = byAccount[account] ??= {};
      if (!_wealth.isUnits(unit)) currencies.add(unit);
    }
    if (keep case final account? when isOwned(account) && openOf(_now.ledger, account) != null) {
      if (_wealth.has(account)) byAccount[account] ??= {};
    }
    // What isn't due yet for something is a part of its row. If there is none, because it belongs to
    // somebody else, or if the bank says how much it is, it has one of its own. So has the one to keep.
    for (final account in _now.paysFor.notDue) {
      final thing = _now.paysFor.thingOf(account);
      if (!byAccount.containsKey(account) || !byAccount.containsKey(thing)) continue;
      if (account == keep || _covers.keys.any((key) => key.$1 == account)) continue;
      byAccount.remove(account);
      (_notDueFor[thing!] ??= {}).add(account);
    }
    final rows = [
      for (final MapEntry(key: account, value: currencies) in byAccount.entries)
        ?_row(account, currencies.isEmpty ? {_now.mainCurrency} : currencies),
    ];
    // Those that no file has been about for a long time come last.
    int rank((_Kind, AccountRow) row) =>
        row.$2.cells.isNotEmpty && row.$2.cells.every((cell) => cell.known == Known.noFile) ? 1 : 0;
    return rows..sort((a, b) {
      final byRank = rank(a) - rank(b);
      return byRank != 0 ? byRank : a.$2.name.compareTo(b.$2.name);
    });
  }

  (_Kind, AccountRow)? _row(String account, Set<String> currencies) {
    final covers = {for (final currency in currencies) currency: ?_covers[(account, currency)]};
    final units = [
      for (final key in _wealth.keys)
        if (key.$1 == account && _wealth.isUnits(key.$2)) key,
    ];
    final isNotDue = _now.paysFor.isNotDue(account);
    final kind = switch (isNotDue ? _now.paysFor.thingOf(account) : null) {
      final thing? => _kindOf(thing, null, units: _kindsEverIn(thing), onlyTrades: false),
      null => _kindOf(
        account,
        covers.values.firstOrNull?.state.account,
        units: {for (final (_, unit) in units) _now.prices.assets[unit].kind},
        onlyTrades: covers.values.any((cover) => cover.state.onlyTrades),
      ),
    };
    final notDue = {
      for (final key in _wealth.keys)
        if (_notDueFor[account]?.contains(key.$1) ?? false) key,
    };
    final keys = [for (final currency in currencies) (account, currency), ...units, ...notDue];
    _keys[account] = keys;
    for (final key in keys) {
      _kinds[key] = kind;
    }
    final cells = covers.isEmpty ? const <MonthCell>[] : _cells(account, covers);
    final isIdle =
        !keys.any((key) => _wealth.isEver(key, from: first, to: first + count)) &&
        cells.every((cell) => cell.known == Known.nothing);
    if (isIdle && account != keep) {
      idle++;
      return null;
    }

    final share = _wealth.belongings.of(account) ?? Share.whole;
    final unknown = [
      for (final currency in currencies)
        if (_wealth.unknown.contains((account, currency))) currency,
    ];
    final held = [
      for (final pile in _piles)
        if (pile.account == account) pile,
    ];
    final later = [
      for (final pile in _piles)
        if (notDue.contains((pile.account, pile.amount.currency))) pile,
    ];
    final all = [...held, ...later], money = held.where((pile) => !pile.isUnits);
    final name = _now.names.of(account), isOnly = currencies.length < 2;
    final opens = AccountsPlace(
      account: account,
      whose: _wealth.belongings.whose,
      month: _month == _wealth.months.last ? null : _month,
    );
    leftOut.addAll([
      for (final currency in unknown)
        LeftOut(isOnly ? name : '$name $currency', 'balance not known', opens, isInProblem: true),
      for (final Pile(:amount, :worth) in all)
        if (worth == null)
          _wealth.isUnits(amount.currency)
              ? LeftOut(amount.text, 'no price', PricesPlace(code: amount.currency))
              : LeftOut(amount.text, 'no rate', opens),
    ]);
    final missing = <String>[];
    for (final MapEntry(key: currency, value: cover) in covers.entries) {
      final gaps = cover.missingBy(_month);
      if (gaps.isEmpty) continue;
      Money part(Decimal of) => share.ofMoney(Money(of, currency));
      leftOut.addAll([
        for (final Mismatch(:gap, :opens) in gaps)
          LeftOut(part(gap.missing).text, 'missing in $name', opens, isInProblem: true),
      ]);
      final sum = part(gaps.fold(Decimal.zero, (sum, mismatch) => sum + mismatch.gap.missing));
      missing.add('${sum.text} missing');
    }
    // The net worth has everything that can be counted, so this has too.
    final counted = [for (final pile in all) ?pile.worth];
    final isPart = counted.isNotEmpty, isKnown = isPart || all.isEmpty && unknown.isEmpty;
    final worth = isKnown ? sumOf(counted, _now.mainCurrency) : null;
    return (
      kind,
      AccountRow(
        account: account,
        name: name,
        belongsTo: _belongsTo(account, share),
        trouble: [
          if (covers.values.any((cover) => cover.state.hasOldUnits))
            'wrong, with units from before a share split',
          if (unknown.isNotEmpty && !isElsewhere(account))
            isPart
                ? 'without its ${isOnly ? '' : '${listed(unknown)} '}balance, which isn’t known'
                : 'balance not known',
          for (final MapEntry(key: last, value: some) in _lastFiles(covers, held).entries)
            'no file ${some.length == covers.length ? '' : 'in ${listed(some)} '}'
                'since ${last.near(today)}',
          if (covers.isEmpty &&
              kind == _Kind.cash &&
              money.any((pile) => pile.amount.amount.isNegative))
            'below zero, so something is missing',
        ].join(', '),
        missing: missing.join(', '),
        note: [
          // Nobody can put that right by looking at it: it is known once a file from there is in.
          if (unknown.isNotEmpty && isElsewhere(account)) 'no file from there yet',
          for (final Pile(:amount, :worth) in held)
            if (worth == null && isPart) 'without ${amount.text}',
          // Which currencies are in it, unless that is only the main one.
          if ([
                for (final Pile(:amount, :worth) in money)
                  if (worth != null || !isPart) amount,
              ]
              case final amounts when amounts.any((amount) => amount.currency != _now.mainCurrency))
            listed([for (final amount in amounts) amount.text]),
          if (isNotDue) 'not due yet',
          for (final (word, piles) in [
            ('less', later.where((pile) => pile.worth != null)),
            // It can't be taken away without a rate.
            ('without', later.where((pile) => pile.worth == null)),
          ])
            if (piles.isNotEmpty)
              '$word ${listed([for (final Pile(:amount) in piles) Money(-amount.amount, amount.currency).whole])} '
                  'not due yet',
          if (_pricesFrom(held) case final day?) 'as of ${day.near(today)}',
        ].join(', '),
        worth: worth,
        change: worth == null ? null : _changeOf(worth, keys),
        cells: cells,
        opens: opens,
      ),
    );
  }

  /// How much more [worth] is than what the same things were worth a month before.
  Money? _changeOf(Money worth, List<PileKey> keys) {
    final before = _pilesBefore;
    if (before == null) return null;
    final was = [
      for (final Pile(:account, :amount, :worth) in before)
        if (keys.contains((account, amount.currency))) ?worth,
    ];
    return Money(worth.amount - sumOf(was, worth.currency).amount, worth.currency);
  }

  /// The kinds of all that was ever in [account] besides money, also if this is about somebody else.
  Set<AssetKind> _kindsEverIn(String account) => {
    for (final BookedTransaction(:postings) in _now.ledger.book.transactions)
      for (final BookedPosting(account: of, :currency, :lot) in postings)
        if (of == account && _now.prices.assets.isOwnedThing(currency, lot))
          _now.prices.assets[currency].kind,
  };

  String _belongsTo(String account, Share share) => switch (_wealth.belongings.whose) {
    Everyone() => _now.owners.of(account).join(', '),
    OnePerson() => share.isWhole ? '' : share.text,
  };

  /// The day of the oldest price that an amount counts on. Null if it counts on none.
  static Day? _pricesFrom(List<Pile> held) => ([
    for (final Pile(:isUnits, :quote) in held)
      if (isUnits) ?quote?.steps.firstOrNull?.day,
  ]..sort()).firstOrNull;

  /// The last month that a file says what is in the account for, with the currencies that this is so
  /// for. Those with a file for the month shown aren't in it, nor those with nothing that could have
  /// changed.
  Map<Month, List<String>> _lastFiles(Map<String, AccountCover> covers, List<Pile> held) {
    final all = <Month, List<String>>{};
    for (final MapEntry(key: currency, value: AccountCover(:last, :state)) in covers.entries) {
      if (last == null || state.onlyTrades || last.compareTo(_month) >= 0) continue;
      final isHeld = covers.length == 1
          ? held.isNotEmpty
          : held.any((pile) => pile.amount.currency == currency);
      if (isHeld) (all[last] ??= []).add(currency);
    }
    return all;
  }

  /// What the files say in each month. If they say several things about the currencies of an account,
  /// it is what a person has to look at first.
  List<MonthCell> _cells(String account, Map<String, AccountCover> covers) => [
    for (final (i, month) in _wealth.months.indexed.skip(first).take(count))
      [
        for (final MapEntry(key: currency, value: cover) in covers.entries)
          _cell(account, cover, month, isEmpty: _wealth.isNothing((account, currency), i)),
      ].reduce((a, b) => _urgency.indexOf(b.known) < _urgency.indexOf(a.known) ? b : a),
  ];
  static const _urgency = [Known.gap, Known.noFile, Known.noBalance, Known.addsUp, Known.nothing];

  MonthCell _cell(String account, AccountCover cover, Month month, {required bool isEmpty}) =>
      switch (cover.inMonth(month, isEmpty: isEmpty)) {
        Known.nothing => const MonthCell(Known.nothing, null),
        Known.noFile => const MonthCell(Known.noFile, FilesPlace()),
        final known => MonthCell(known, switch (cover.fileOf(month)) {
          final file? => FilesPlace(fileId: file),
          null => TransactionsPlace(
            filter: TransactionFilter(
              account: account,
              period: month.only,
              whose: _wealth.belongings.whose,
            ),
          ),
        }),
      };
}
