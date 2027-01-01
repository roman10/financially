/// Invents what happened in a few accounts, and downloads of it that overlap, begin or end part way
/// through a day, and were made before some rows arrived. Then it does things on several devices in
/// any order and notes each as an [_Act]. What a device should show follows from the acts it has
/// heard of.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';
import 'oracle.dart' as beancount;

void main() {
  for (var seed = 0; seed < 12; seed++) {
    test('seed $seed', () => _Run(seed).run());
  }
}

const _days = 14, _fees = 'Expenses:Fees', _loanNumber = '800005555';
Day _day(int n) => Day(2026, 3, 1).addDays(n);

class _Event {
  _Event(
    this.day,
    this.shownFrom,
    this.amount,
    this.words, {
    this.trade,
    this.sent,
    this.reference,
    this.foreign,
  });

  /// The day the bank counts it from, and the day it first appears in downloads.
  final int day, shownFrom;
  final Decimal amount;
  final List<String> words;
  final Trade? trade;

  /// Which account gets the money and how much of it, if it is sent to one.
  final ({int to, Decimal amount})? sent;

  /// What some files say about money that was changed to or from another currency.
  final String? reference;
  final AmountValue? foreign;
  String get units => trade == null ? '' : '${trade!.commodity} ${trade!.quantity}';
}

class _Account {
  _Account(this.bank, this.number, this.place, this.currency, this.opening, this.events);
  final String bank, number, place, currency;
  final Decimal opening;

  /// In the order the bank lists them.
  final List<_Event> events;

  bool get isShares => events.any((e) => e.trade != null);

  /// Whether files only say what is owed, and nothing of [events].
  bool get isLoan => number == _loanNumber;

  /// Accounts in several currencies share a name.
  (String, String) get id => (bank, number);

  /// What the bank said on [asOf] that it held at the start of [day].
  Decimal heldBefore(int day, {int asOf = _days * 2}) => events
      .where((e) => e.day < day && e.shownFrom <= asOf)
      .fold(opening, (sum, e) => sum + e.amount);
}

/// What rows have in common that only their order and text can tell apart. For a trade the amount
/// is left out.
typedef _Group = (_Account account, int day, String amount, String units);

class _Download {
  _Download({required this.isWrong});

  /// Whether its prices are in another currency than it says.
  final bool isWrong;
  late final StatementFile file;

  /// By line.
  final rows = <int, _Group>{}, texts = <int, String>{};
  final balances = <(_Account, int), Decimal>{};
}

/// Something a person did, saved as [batch].
sealed class _Act {
  _Act(this.batch);
  final Batch batch;
}

class _Import extends _Act {
  _Import(super.batch, this.files);
  final Set<_Download> files;
}

class _Edit extends _Act {
  _Edit(
    super.batch,
    this.entry,
    this.group, {
    this.text,
    this.category,
    this.typed,
    this.isDelete = false,
  });
  final String entry;
  final _Group group;
  final String? text, category;
  final bool isDelete;

  /// What a person had entered for the row, which is deleted with it.
  final String? typed;
}

/// What a person files the interest on the loan under.
class _File extends _Act {
  _File(super.batch, this.entry, this.category);
  final String entry, category;
}

class _Rename extends _Act {
  _Rename(super.batch, this.account, this.name);
  final (String, String) account;
  final String name;
}

class _SetBalance extends _Act {
  _SetBalance(super.batch, this.account, this.day);
  final _Account account;
  final int day;
}

/// An entry that a person writes: [amount] in [account] for [category], or from or to the account
/// [other]. The bank may show it too, now or later, or never.
class _ByHand extends _Act {
  _ByHand(
    super.batch,
    this.account,
    this.entry,
    this.text,
    this.amount, {
    this.category,
    this.other,
  });
  final _Account account;
  final String entry, text, amount;
  final String? category;
  final _Account? other;
}

/// A change to such an entry.
class _Retype extends _Act {
  _Retype(super.batch, this.entry, {this.text, this.amount, this.isDelete = false});
  final String entry;
  final String? text, amount;
  final bool isDelete;
}

/// What a person says about two entries.
class _Say extends _Act {
  _Say(super.batch);
}

class _Undo extends _Act {
  _Undo(super.batch, this.of);
  final _Act of;
}

/// The acts one device has heard of, oldest first.
class _Heard {
  _Heard(this.acts);
  final List<_Act> acts;

  /// The newest of [act], its undo, the undo of that, and so on, and how many undos that is.
  (_Act, int) latest(_Act act) {
    var last = act, undos = 0;
    while (true) {
      final next = acts.whereType<_Undo>().where((undo) => undo.of == last).lastOrNull;
      if (next == null) return (last, undos);
      last = next;
      undos++;
    }
  }

  Iterable<T> inEffect<T extends _Act>() => acts.whereType<T>().where((a) => latest(a).$2.isEven);

  Set<_Download> get files => {for (final import in inEffect<_Import>()) ...import.files};

  /// What there should be of an entry that a person wrote, as text and amount. Null if there should
  /// be nothing.
  (String, String)? written(_ByHand act) {
    final retyped = inEffect<_Retype>().where((r) => r.entry == act.entry).toList();
    final isGone =
        latest(act).$2.isOdd ||
        retyped.any((r) => r.isDelete) ||
        inEffect<_Edit>().any((edit) => edit.isDelete && edit.typed == act.entry);
    if (isGone) return null;
    return (
      retyped.map((r) => r.text).nonNulls.lastOrNull ?? act.text,
      retyped.map((r) => r.amount).nonNulls.lastOrNull ?? act.amount,
    );
  }

  /// The name a person gave an account.
  String? nameOf(_Account account) =>
      inEffect<_Rename>().where((rename) => rename.account == account.id).lastOrNull?.name;
}

class _Run {
  _Run(this.seed) : random = Random(seed);
  final int seed;
  final Random random;

  /// Whether every device may change every row. If not, a row belongs to one of them, and then
  /// edits can be undone too: their order is clear.
  late final bool isShared = seed.isOdd;

  late final accounts = [
    _money(0, 'Kestrel', '700001234', 'Assets:Kestrel', 'SGD'),
    _money(1, 'Kestrel', '700001234', 'Assets:Kestrel', 'USD'),
    // Ends like the one before, and the next one has a name above both.
    _money(2, 'Kestrel', '800001234', 'Assets:Kestrel', 'SGD'),
    _money(3, 'Kestrel', '', 'Assets:Kestrel', 'SGD'),
    _money(4, 'Osprey', '88', 'Liabilities:Osprey:Card', 'SGD'),
    _money(5, 'Wren', '', 'Assets:Wren', 'SGD'),
    _loan(),
    _shares(),
  ];
  _Account get loan => accounts.singleWhere((account) => account.isLoan);
  late final downloads = [for (var i = 0; i < 12; i++) _download(i == 0 ? 'wrong.csv' : '$i.csv')];
  late final devices = [for (var n = 2 + random.nextInt(3); n > 0; n--) Ledger.inMemory()];
  final acts = <_Act>[];
  int _made = 0;

  T pick<T>(Iterable<T> from) => from.elementAt(random.nextInt(from.length));
  bool oneIn(int n) => random.nextInt(n) == 0;

  /// Whether batches are missing that were made before others it has.
  bool hasGaps(Ledger ledger) =>
      ledger.changes.known.values.fold(0, (a, b) => a + b) != ledger.changes.log().length;

  /// Null if no file held shows the account.
  String? nameIn(Ledger ledger, _Account account) => ledger.bankAccounts
      .where((a) => (a.account.bank, a.account.number) == account.id)
      .firstOrNull
      ?.name;

  // ---- What happened

  /// Money that went from one account to another, with what the first bank says about it.
  late final _transfers = [
    for (var n = 8; n > 0; n--)
      if ([0, 2, 3, 4, 5]..shuffle(random) case [final from, final to, ...])
        (
          from: from,
          to: to,
          day: random.nextInt(_days),
          daysOnTheWay: random.nextInt(3),
          amount: d(pick(['5.00', '40', '61.80', '12.30'])),
          fee: d(pick(['0', '0', '0.50'])),
          words: switch (to) {
            0 => ['TO', '1234'],
            2 => ['TO', '800001234'],
            4 => ['OSPREY', 'CARD'],
            5 => ['WREN', 'BANK'],
            _ => ['MOVED'],
          },
        ),
  ];

  /// Money that was changed, in one account or on the way to another, with what it was before.
  late final _conversions = [
    for (var n = 6; n > 0; n--)
      if (pick(const [(0, 1), (0, 1), (1, 0), (5, 1), (1, 3)]) case (final from, final to))
        (
          from: from,
          to: to,
          day: random.nextInt(_days),
          daysOnTheWay: random.nextInt(3),
          paid: AmountValue(d(pick(['40', '100', '40.50'])), from == 1 ? 'USD' : 'SGD'),
          got: AmountValue(d(pick(['30', '40', '74.10'])), to == 1 ? 'USD' : 'SGD'),
          reference: oneIn(3) ? null : 'FX-$n',
          isNamed: !oneIn(3),
          hasFee: oneIn(3),
        ),
  ];

  /// What the first account pays for the loan, by day.
  late final _loanPayments = {
    random.nextInt(7): d('300.30'),
    7 + random.nextInt(7): d(pick(['300.30', '250.00'])),
  };

  /// A day of it costs less than 12% a year, which would be 16.44.
  _Account _loan() =>
      _Account('Kestrel', _loanNumber, 'Liabilities:Kestrel:Loan', 'SGD', d('-50000.00'), [
        for (var day = 0; day < _days; day++) ...[
          if (_loanPayments[day] case final paid?) _Event(day, day, paid, ['PAID']),
          if (oneIn(3)) _Event(day, day, d(pick(['-5.10', '-12.34'])), ['INTEREST']),
        ],
      ]);

  /// The account that will be number [n] of [accounts].
  _Account _money(int n, String bank, String number, String place, String currency) {
    final events = <_Event>[];
    for (var day = 0; day < _days; day++) {
      final today = [
        for (final t in _transfers) ...[
          if (t.from == n && t.day == day)
            _Event(
              day,
              day,
              -t.amount - t.fee,
              ['FAST', ...t.words],
              sent: (to: t.to, amount: t.amount),
            ),
          if (t.to == n && min(t.day + t.daysOnTheWay, _days - 1) == day)
            _Event(day, day, t.amount, ['INWARD']),
        ],
        if (n == 0)
          if (_loanPayments[day] case final paid?)
            _Event(day, day, -paid, ['LOAN', 'PAYMENT', _loanNumber]),
        for (final c in _conversions) ...[
          if (c.from == n && c.day == day) ...[
            _Event(
              day,
              day,
              -c.paid.number,
              ['CHANGED'],
              sent: (to: c.to, amount: c.got.number),
              reference: c.reference,
              foreign: c.isNamed ? c.got : null,
            ),
            if (c.hasFee) _Event(day, day, d('-0.20'), ['FEE'], reference: c.reference),
          ],
          if (c.to == n && min(c.day + c.daysOnTheWay, _days - 1) == day)
            _Event(day, day, c.got.number, ['EXCHANGE'], reference: c.reference),
        ],
      ];
      for (var n = random.nextInt(4); n > 0; n--) {
        // Few amounts, so that many rows of a day are alike, and some are refunds.
        final amount = today.isNotEmpty && oneIn(3)
            ? -today.last.amount
            : d(pick(['-5.00', '-5.00', '-12.30', '40.00', '0.00', '-7']));
        today.add(
          _Event(day, oneIn(6) ? day + 1 + random.nextInt(4) : day, amount, [
            pick(['CARD', 'NETS', 'GIRO']),
            pick(['Tiffin', 'Kopi', 'Books']),
            'REF${random.nextInt(4)}',
          ]),
        );
      }
      // The bank adds a late row below the others of its day.
      for (var shown = day; shown < day + 5; shown++) {
        events.addAll(today.where((e) => e.shownFrom == shown));
      }
    }
    return _Account(bank, number, place, currency, d(pick(['0', '100.00', '-20.50'])), events);
  }

  _Account _shares() {
    final events = <_Event>[], held = <String, int>{};
    void add(int day, String commodity, int units, String price) {
      held[commodity] = (held[commodity] ?? 0) + units;
      events.add(
        _Event(day, day, -(d('$units') * d(price)).withScale(2), [
          units < 0 ? 'SELL' : 'BUY',
        ], trade: trade('$units', commodity, price)),
      );
    }

    for (var day = 0; day < _days; day++) {
      final commodity = pick(['ACME', 'BRIO']);
      for (var n = random.nextInt(3); n > 0; n--) {
        add(day, commodity, 1 + random.nextInt(2), pick(['10', '12.5']));
      }
      if ((held[commodity] ?? 0) > 0 && oneIn(3)) add(day, commodity, -1, '11');
    }
    return _Account('Kestrel', '700005678', 'Assets:Kestrel:Shares', 'USD', Decimal.zero, events);
  }

  /// A download of some days, made on the last of them, or of [everything] long after.
  _Download _download(String name, {bool everything = false}) {
    final download = _Download(isWrong: name == 'wrong.csv');
    final from = everything ? 0 : random.nextInt(_days);
    final to = everything ? _days - 1 : from + random.nextInt(_days - from);
    final asOf = everything ? _days * 2 : to;
    var line = 1;

    Statement statementOf(_Account account) {
      final shown = [
        for (final e in account.isLoan ? const <_Event>[] : account.events)
          if (e.day >= from && e.day <= to && e.shownFrom <= asOf) e,
      ];
      int some(int day) => random.nextInt(shown.where((e) => e.day == day).length + 1);
      // Rows can be missing at the start of the first day and at the end of the last.
      final startsLate = !everything && oneIn(4), endsEarly = !everything && oneIn(4);
      if (startsLate) shown.removeRange(0, some(from));
      if (endsEarly) shown.length -= some(to);

      final rows = <StatementRow>[];
      for (final event in shown) {
        final factor = d(download.isWrong && event.trade != null ? '1.3' : '1');
        final amount = '${(event.amount * factor).trimmed}', units = event.units;
        // Banks change the order of the words between downloads, and cut some short.
        final words = [...event.words];
        if (oneIn(3)) words.shuffle(random);
        if (oneIn(4) && words.length > 1) words.removeLast();
        download.rows[++line] = (account, event.day, units.isEmpty ? amount : '', units);
        download.texts[line] = words.join(' ');
        rows.add(
          row(
            _day(event.day).iso,
            pick([amount, '${(event.amount * factor).withScale(2)}']),
            words.join(' '),
            line: line,
            trade: switch (event.trade) {
              null => null,
              final t => trade('${t.quantity}', t.commodity, '${(t.price! * factor).trimmed}'),
            },
            reference: oneIn(4) ? null : event.reference,
            foreign: oneIn(4) ? null : event.foreign,
          ),
        );
      }
      final certain = [
        if (!startsLate) from,
        if (!endsEarly) to + 1,
      ].where((_) => !account.isShares && (everything || !oneIn(4)));
      for (final day in certain) {
        download.balances[(account, day)] = account.heldBefore(day, asOf: asOf);
      }
      return statement(
        rows,
        bank: account.bank,
        number: account.number,
        ledgerAccount: account.place,
        currency: account.currency,
        stated: [
          for (final MapEntry(key: (of, day), value: amount) in download.balances.entries)
            if (of == account) StatedBalance(_day(day), amount),
        ],
        isLoan: account.isLoan,
      );
    }

    download.file = file(name, [
      for (final account in accounts)
        if (everything || !oneIn(3)) statementOf(account),
    ]);
    return download;
  }

  // ---- What a device should show

  _Heard heardBy(Ledger ledger) {
    final batches = {for (final batch in ledger.changes.log()) batch.id};
    return _Heard(
      acts.where((act) => batches.contains(act.batch.id)).toList()
        ..sort((a, b) => a.batch.stamp.compareTo(b.batch.stamp)),
    );
  }

  /// The rows that each transaction stands for, by file, with deleted transactions and rows that
  /// make none. Checks that no two rows of one file are the same transaction.
  Map<String, Map<_Download, int>> rowsIn(Ledger ledger, Set<_Download> files) {
    final byEntry = <String, Map<_Download, int>>{};
    var count = 0;
    for (final Item(:fields) in ledger.changes.all('evidence')) {
      if (fields case {
        'entry': final String entry,
        'file': final String id,
        'place': {'line': final int line},
      }) {
        final name = ledger.changes.get('file', id)!.fields['name'];
        final file = downloads.singleWhere((f) => f.file.name == name),
            rows = byEntry[entry] ??= {};
        expect(rows, isNot(contains(file)));
        rows[file] = line;
        count++;
      }
    }
    expect(count, files.fold(0, (sum, f) => sum + f.rows.length));
    expect({for (final rows in byEntry.values) ...rows.keys}, everyElement(isIn(files)));
    return byEntry;
  }

  _Group groupOf(Map<_Download, int> rows) =>
      {for (final MapEntry(key: file, value: line) in rows.entries) file.rows[line]!}.single;

  /// How often [files] show each row, but for sales of more than they show coming in.
  Map<_Group, int> shownIn(Set<_Download> files) {
    final shown = <_Group, int>{}, units = <String, Decimal>{};
    for (final file in files) {
      final copies = <_Group, int>{};
      for (final group in file.rows.values) {
        copies[group] = (copies[group] ?? 0) + 1;
      }
      copies.forEach((group, count) => shown[group] = max(shown[group] ?? 0, count));
    }
    bool isSale(_Group group) => group.$4.contains('-');
    final trades = shown.keys.where((group) => group.$4.isNotEmpty).toList()
      ..sort((a, b) {
        final byDay = a.$2.compareTo(b.$2);
        return byDay != 0 ? byDay : (isSale(a) ? 1 : 0).compareTo(isSale(b) ? 1 : 0);
      });
    for (final group in trades) {
      final [commodity, quantity] = group.$4.split(' ');
      for (var n = shown[group]!; n > 0; n--) {
        final after = (units[commodity] ?? Decimal.zero) + d(quantity);
        after.isNegative ? shown[group] = shown[group]! - 1 : units[commodity] = after;
      }
    }
    return shown;
  }

  void check(Ledger ledger) {
    expect(ledger.settle(), isNull, reason: 'settling twice changes nothing');
    final heard = heardBy(ledger), files = heard.files;
    final shown = shownIn(files), rows = rowsIn(ledger, files);
    final edits = <String, List<_Edit>>{};
    for (final edit in heard.inEffect<_Edit>()) {
      (edits[edit.entry] ??= []).add(edit);
    }

    void checkName(_Account account, String name) {
      final given = heard.nameOf(account);
      expect(name, given ?? startsWith(account.place));
      expect(name, nameIn(ledger, account) ?? name);
    }

    final byHand = {for (final act in heard.acts.whereType<_ByHand>()) act.entry: act};
    final typed = {for (final TypedMatch(:row, :typed) in ledger.typedMatches) row: typed};
    final sides = {
      for (final Transfer(:from, :to, :reason) in ledger.transfers) ...{from: reason, to: reason},
    };
    _checkMatches(ledger, heard, byHand);
    _checkQuestions(ledger, {...edits.keys, ...byHand.keys, ...typed.keys});
    _checkNamed(ledger, {...edits.keys, ...byHand.keys, ...typed.keys});
    final found = <String>{}, counts = <_Group, int>{};
    _checkLoan(ledger, heard);
    for (final t in ledger.entries.whereType<Transaction>()) {
      if (ledger.isLoanInterest(t.id!)) continue;
      if (byHand[t.id] case final act?) {
        final names = {for (final p in t.postings) p.account};
        expect(names, contains(nameIn(ledger, act.account) ?? anything));
        continue;
      }
      final mine = edits[t.id] ?? const <_Edit>[], from = rows[t.id];
      final group = from == null ? mine.first.group : groupOf(from);
      final (account, day, amount, units) = group;
      final first = units.isEmpty
          ? t.postings.firstWhere((p) => '${p.number?.trimmed}' == amount)
          : t.postings.first;
      found.add(t.id!);
      counts[group] = (counts[group] ?? 0) + 1;
      checkName(account, first.account);
      expect(t.day, _day(day));
      expect('${first.number!.trimmed} ${first.currency}', switch (units) {
        '' => '$amount ${account.currency}',
        _ => units.split(' ').reversed.join(' '),
      });
      final act = byHand[typed[t.id]], text = t.narration;
      final wrote = act == null ? null : heard.written(act);
      if (mine.map((e) => e.text).nonNulls.lastOrNull ?? wrote?.$1 case final chosen?) {
        expect(text, chosen);
      } else if (mine.isEmpty) {
        expect([
          for (final MapEntry(:key, :value) in from!.entries) key.texts[value],
        ], contains(text));
      }
      if (units.isNotEmpty) continue;

      final [other, ...fees] = [
        for (final p in t.postings)
          if (!identical(p, first)) p,
      ]..sort((a, b) => a.account == _fees ? 1 : 0);
      expect(fees.fold(_weightOf(other), (sum, p) => sum + p.number!), -_weightOf(first));
      final category = mine.map((e) => e.category).nonNulls.lastOrNull;
      if (sides[t.id] case final reason?) {
        expect(other.account, inTransit);
        if (category != null) expect(reason, MatchReason.said);
      } else if (category == null && act?.other != null) {
        final to = act!.other == account ? act.account : act.other!;
        checkName(to, other.account);
      } else {
        final usual = d(amount).isNegative ? expensesToReview : incomeToReview;
        category == _loanNumber
            ? checkName(loan, other.account)
            : expect(other.account, category ?? act?.category ?? usual);
      }
    }
    final deleted = {
      for (final MapEntry(key: entry, value: mine) in edits.entries)
        if (mine.any((edit) => edit.isDelete)) entry,
    };
    // Each row counts as often as the file that shows it most, whatever people did.
    final entries = <_Group, int>{};
    rows.forEach((entry, from) {
      final group = groupOf(from);
      entries[group] = (entries[group] ?? 0) + 1;
      if (group.$4.isEmpty && !deleted.contains(entry)) {
        expect(found.contains(entry), !d(group.$3).isZero, reason: '$group');
      }
    });
    for (final MapEntry(key: group, value: count) in shown.entries) {
      group.$4.isEmpty ? expect(entries[group], count) : expect(counts[group] ?? 0, count);
    }
    expect(found.intersection(deleted), isEmpty);
    // Through another device, an edit can come before the row it is about.
    final here = edits.keys.where(
      (id) => ledger.changes
          .history('entry', id)
          .any((b) => b.changes.any((c) => c.id == id && c.patch['type'] != null)),
    );
    expect(found, containsAll(here.toSet().difference(deleted)));
    final touched = {
      for (final mine in edits.values) mine.first.group,
      for (final row in typed.keys)
        if (rows[row] case final from?) groupOf(from),
    };
    _checkBalances(ledger, heard, _notAsAtTheBank(ledger, heard));
    _checkFresh(ledger, heard, touched);
    _checkPure(ledger);
    _checkAsked(ledger);
    _checkPrices(ledger, files);

    final names = {for (final a in ledger.bankAccounts) a.name};
    for (final name in names) {
      expect(names.where((other) => other.startsWith('$name:')), isEmpty);
    }
    // Accounts are open whenever they are used, only once, and no pad does nothing.
    expect({
      for (final problem in ledger.book.problems) problem.code,
    }, everyElement('balance-wrong'));
  }

  /// What a posting comes to in the currency that its transaction balances in.
  static Decimal _weightOf(Posting p) => switch (p.price?.number) {
    null => p.number!,
    final worth => p.number!.isNegative ? -worth : worth,
  };

  /// Matches fit together, and nothing that a person wrote or said is lost.
  void _checkMatches(Ledger ledger, _Heard heard, Map<String, _ByHand> byHand) {
    final here = {for (final entry in ledger.entries) entry.id!: entry};
    final pairs = [for (final t in ledger.transfers) (t.from, t.to)];
    final typed = {for (final match in ledger.typedMatches) match.typed: match.row};
    final sides = [
      for (final (a, b) in pairs) ...[a, b],
    ];
    expect(sides.toSet(), hasLength(sides.length));
    expect(typed.values.toSet(), hasLength(ledger.typedMatches.length));
    expect(here.keys, containsAll({...sides, ...typed.values}));
    expect(typed.keys.where(here.containsKey), isEmpty);
    for (final (a, b) in pairs) {
      expect(here[a]!.head.links.toSet().intersection(here[b]!.head.links.toSet()), hasLength(1));
    }
    final onTheirWay = {
      for (final t in here.values.whereType<Transaction>())
        if (t.postings.any((p) => p.account == inTransit)) t.id,
    };
    expect(onTheirWay, sides.toSet());
    expect(ledger.book.balances()[inTransit], isNull);

    final said = [for (final Item(:fields) in ledger.changes.all('match')) fields];
    for (final decision in said.where((decision) => decision['same'] == false)) {
      final [a, b] = (decision['entries']! as List<Object?>).cast<String>();
      if (!_areMatched(ledger, a, b)) continue;
      final later = said.where((d) => '${d['said']}'.compareTo('${decision['said']}') > 0);
      expect(later.map((d) => d['same']), contains(true), reason: 'only the last word counts');
    }
    final asked = [for (final question in ledger.matchQuestions) question.about];
    final candidates = {for (final question in ledger.matchQuestions) ...question.candidates};
    expect(asked.toSet(), hasLength(asked.length));
    expect(candidates.where(asked.contains), isEmpty);
    expect(here.keys, containsAll({...asked, ...candidates}));

    byHand.forEach((id, act) {
      // Two devices can delete one entry in two ways. Then it depends on who takes that back when.
      if (heard.acts.any((edit) => edit is _Edit && edit.typed == id)) return;
      final wrote = heard.written(act), entry = ledger.entry(id) as Transaction?;
      expect(entry?.narration, wrote?.$1);
      if (wrote != null) expect(entry!.postings.map((p) => p.number), contains(d(wrote.$2)));
      expect(here.containsKey(id) || typed.containsKey(id), wrote != null);
    });
  }

  /// Everything that nobody has settled is asked about, and only once. Suggestions come from
  /// entries that somebody [touched].
  void _checkQuestions(Ledger ledger, Set<String> touched) {
    final about = [for (final question in ledger.questions) question.about.entry.id!];
    final either = {
      for (final question in ledger.questions.whereType<WhichEntry>()) ...{
        question.about.entry.id!,
        for (final candidate in question.candidates) candidate.entry.id!,
      },
    };
    expect(about.toSet(), hasLength(about.length));
    final open = {
      for (final t in ledger.entries.whereType<Transaction>())
        if (t.postings.any((p) => const {expensesToReview, incomeToReview}.contains(p.account)))
          if (t.postings.every((p) => p.cost == null)) t.id!,
    };
    expect({...about, ...either}, containsAll(open));
    for (final WhatFor(:about, :suggestion) in ledger.questions.whereType<WhatFor>()) {
      expect(open.difference(either), contains(about.entry.id));
      if (suggestion == null) continue;
      if (suggestion.basedOn case final basedOn?) {
        expect(touched, contains(basedOn.id));
      } else {
        expect(suggestion.account, nameIn(ledger, loan));
        expect(about.bankText, contains(_loanNumber));
      }
      expect({expensesToReview, incomeToReview, inTransit}, isNot(contains(suggestion.account)));
    }
  }

  /// The interest is what is owed in addition to the balance before and what is in the ledger, unless
  /// that is too much. Otherwise something is missing, or there twice.
  void _checkLoan(Ledger ledger, _Heard heard) {
    final name = nameIn(ledger, loan), entries = ledger.entries;
    final interest = {
      for (final t in entries.whereType<Transaction>())
        if (ledger.isLoanInterest(t.id!)) t.day.addDays(1).iso: t,
    };
    if (name == null) return expect(interest, isEmpty);
    final asked = {
      for (final MatchQuestion(:about, :candidates) in ledger.matchQuestions) ...[
        about,
        ...candidates,
      ],
    };
    final moved = [
      for (final t in entries.whereType<Transaction>())
        if (!ledger.isLoanInterest(t.id!))
          for (final p in t.postings)
            if (p.account == name) (t.day, p.number!, asked.contains(t.id)),
    ];
    final balances = [
      for (final entry in entries)
        if (entry is Balance && entry.account == name) entry,
    ]..sort((a, b) => a.day.compareTo(b.day));
    final expected = <String, Decimal>{};
    for (final (i, to) in balances.indexed.skip(1)) {
      final from = balances[i - 1];
      final between = moved.where(
        (m) => m.$1.compareTo(from.day) >= 0 && m.$1.compareTo(to.day) < 0,
      );
      final more = between.fold(from.number, (sum, m) => sum + m.$2) - to.number;
      final most =
          -from.number * d('0.12') * d('${to.day.start.difference(from.day.start).inDays}');
      if (more.sign <= 0 || (more * d('365')).compareTo(most) > 0) continue;
      if (!between.any((m) => m.$3)) expected[to.day.iso] = more;
    }
    expect({
      for (final MapEntry(key: day, value: t) in interest.entries) day: t.postings.first.number,
    }, expected);
    interest.forEach((_, t) {
      final filed = heard.inEffect<_File>().where((act) => act.entry == t.id).lastOrNull;
      expect(t.postings.map((p) => p.account), [filed?.category ?? loanInterest, name]);
    });
  }

  /// If the bank's text for one of two rows has the number of the other's account, a question about
  /// them has a reason: another row fits, and that can be said of it too.
  void _checkNamed(Ledger ledger, Set<String> touched) {
    final numbers = {for (final a in ledger.bankAccounts) a.name: a.account.number};
    final rows = {
      for (final t in ledger.entries.whereType<Transaction>())
        if (ledger.movementOf(t.id!) case final Movement about? when about.isAtBank) t.id!: about,
    };
    bool names(Movement a, Movement b) => a.bankText!
        .split(' ')
        .any((word) => word.length >= 4 && (numbers[b.account] ?? '').endsWith(word));
    bool isClear(Movement a, Movement b) =>
        a.account != b.account &&
        a.currency == b.currency &&
        a.amount == -b.amount &&
        a.entry.day.start.difference(b.entry.day.start).inDays.abs() <= 3 &&
        (names(a, b) || names(b, a));
    // What became another currency can have as good a sign.
    bool isPlain(String id) =>
        !touched.contains(id) &&
        rows.containsKey(id) &&
        !const {'CHANGED', 'EXCHANGE'}.contains(rows[id]!.bankText);
    for (final MatchQuestion(:about, :candidates) in ledger.matchQuestions) {
      for (final other in candidates.where((id) => isPlain(id) && isPlain(about))) {
        if (!isClear(rows[about]!, rows[other]!)) continue;
        final rivals = [
          for (final MapEntry(key: id, value: row) in rows.entries)
            if (id != about && id != other)
              if (isClear(rows[about]!, row) || isClear(rows[other]!, row)) id,
        ];
        expect(rivals, isNotEmpty, reason: '${rows[about]!.bankText} and ${rows[other]!.bankText}');
      }
    }
  }

  /// Where an entry says that an account paid or got about what an open row there shows, one of the
  /// two is in a question, unless a person said that they aren't the same.
  void _checkAsked(Ledger ledger) {
    final all = ledger.entries.whereType<Transaction>().where(
      (t) => ledger.movementOf(t.id!) != null,
    );
    final inQuestions = {
      for (final question in ledger.matchQuestions) ...[question.about, ...question.candidates],
    };
    final apart = {
      for (final Item(:fields) in ledger.changes.all('match'))
        if (fields['same'] == false) '${fields['entries']}',
    };
    final rows = [
      for (final t in all)
        if (ledger.evidenceFor(t.id!).isNotEmpty && !inQuestions.contains(t.id))
          if (t.postings.skip(1).every((p) => p.account.endsWith(':To-Review'))) t,
    ];
    for (final t in all) {
      if (inQuestions.contains(t.id)) continue;
      final isRow = ledger.changes.get('entry', t.id!)!.fields['made'] == true;
      if (isRow && ledger.evidenceFor(t.id!).isEmpty) continue;
      final own = isRow ? ledger.movementOf(t.id!) : null;
      for (final row in rows.where((row) => row.id != t.id)) {
        final Movement(:account, :amount, :currency) = ledger.movementOf(row.id!)!;
        final expected = t.postings.where((p) => p.account == account && p.currency == currency);
        if ((account, currency) == (own?.account, own?.currency) || expected.length != 1) continue;
        final number = expected.single.number!;
        final isSimilar =
            number.sign == amount.sign && (number - amount).abs() * d('10') <= number.abs();
        final isNear = row.day.start.difference(t.day.start).inDays.abs() <= 5;
        if (!isSimilar || !isNear) continue;
        final matched = {
          t.id!,
          for (final TypedMatch(:typed, row: by) in ledger.typedMatches)
            if (by == t.id) typed,
        };
        expect(
          matched.any((id) => apart.contains('${[id, row.id!]..sort()}')),
          isTrue,
          reason: 'counts twice:\n${printEntry(t)}\n${printEntry(row)}',
        );
      }
    }
  }

  /// The file with the wrong prices is reported for as long as another shows the same trades, and
  /// once it is undone nothing is left of them.
  void _checkPrices(Ledger ledger, Set<_Download> files) {
    Set<_Group> tradesIn(Iterable<_Download> some) => {
      for (final file in some)
        for (final group in file.rows.values)
          if (group.$4.isNotEmpty) group,
    };
    final wrong = files.where((f) => f.isWrong), right = files.where((f) => !f.isWrong);
    final reported = {
      for (final problem in ledger.fileProblems)
        if (problem.code == BookProblem.tradesDisagree) problem.message,
    };
    final named = reported.where((text) => wrong.any((f) => text.contains(f.file.name)));
    expect(named.isNotEmpty, tradesIn(wrong).intersection(tradesIn(right)).isNotEmpty);
    if (wrong.isNotEmpty) return;
    final prices = {
      for (final e in accounts.last.events) (e.trade!.commodity, '${e.trade!.price!.trimmed}'),
    };
    for (final t in ledger.entries.whereType<Transaction>()) {
      final Posting(:currency, :cost, :price) = t.postings.first;
      final number = cost?.perUnit ?? price?.number;
      if (accounts.last.events.every((e) => e.trade!.commodity != currency)) continue;
      expect(prices, contains((currency, '${number?.trimmed}')));
    }
  }

  /// Whether two entries are the sides of a transfer, or one or what stands for it is the other.
  bool _areMatched(Ledger ledger, String a, String b) {
    final rows = {for (final TypedMatch(:typed, :row) in ledger.typedMatches) typed: row};
    if (rows[a] == b || rows[b] == a) return true;
    final both = {rows[a] ?? a, rows[b] ?? b};
    return ledger.transfers.any((t) => both.containsAll([t.from, t.to]));
  }

  /// The accounts that hold more or less than the bank says, because of what people did.
  Set<_Account> _notAsAtTheBank(Ledger ledger, _Heard heard) {
    final here = {for (final t in ledger.entries.whereType<Transaction>()) t.id!: t};
    final rows = {for (final TypedMatch(:typed, :row) in ledger.typedMatches) typed: row};
    final accounts = {
      for (final edit in heard.inEffect<_Edit>())
        if (edit.isDelete) edit.group.$1,
      if (heard.inEffect<_Import>().isNotEmpty && !_isLoanPaid(ledger)) loan,
    };
    for (final act in heard.acts.whereType<_ByHand>()) {
      final row = rows[act.entry], t = here[row ?? act.entry];
      // A row stands for all of it, unless it is a transfer and the bank's other row isn't here.
      final isWhole = row != null && act.other == null;
      if (t == null || isWhole || t.postings.any((p) => p.account == inTransit)) continue;
      accounts.addAll([act.account, ?act.other]);
    }
    return accounts;
  }

  /// Whether every payment that files show is in the loan too, once.
  bool _isLoanPaid(Ledger ledger) {
    final name = nameIn(ledger, loan);
    final paid = [
      for (final t in ledger.entries.whereType<Transaction>())
        if (!ledger.isLoanInterest(t.id!))
          for (final p in t.postings)
            if (p.account == name) '${t.day.iso} ${p.number!.trimmed}',
    ];
    return '${paid..sort()}' ==
        '${[
          for (final MapEntry(key: day, value: amount) in _loanPayments.entries) '${_day(day).iso} ${amount.trimmed}', //
        ]..sort()}';
  }

  /// A device that hears only what people did, and works out the rest itself, shows the same.
  void _checkPure(Ledger ledger) {
    final other = Ledger.inMemory();
    other
      ..receive([
        for (final batch in ledger.changes.log()..shuffle(random))
          if (batch.actor != Actor.app) batch,
      ])
      ..settle();
    // Which of two rows that are alike is which can depend on what was imported first.
    if ('${savedFiles(other)}' == '${savedFiles(ledger)}') {
      expect(_matchesIn(other), _matchesIn(ledger));
    }
    other.close();
  }

  Map<String, Object?> _matchesIn(Ledger ledger) => {
    'transfers': [
      for (final Transfer(:from, :to, :reason) in ledger.transfers) '$reason $from $to',
    ],
    'typed': [
      for (final TypedMatch(:typed, :row, :reason) in ledger.typedMatches) '$reason $typed $row',
    ],
    'questions': [
      for (final MatchQuestion(:kind, :about, :candidates) in ledger.matchQuestions)
        '$kind $about $candidates',
    ],
    'suggestions': [
      for (final WhatFor(:about, :suggestion) in ledger.questions.whereType<WhatFor>())
        '${about.entry.id} ${suggestion?.account} ${suggestion?.basedOn?.id} ${suggestion?.isSure}',
    ],
  };

  /// Everything that no person has touched is as if the files had all been imported at once.
  void _checkFresh(Ledger ledger, _Heard heard, Set<_Group> touched) {
    final fresh = Ledger.inMemory();
    fresh.importStatements([for (final f in heard.files.toList()..shuffle(random)) f.file]);
    final names = {
      for (final account in accounts) ?nameIn(fresh, account): nameIn(ledger, account)!,
    };
    for (final _SetBalance(:account, :day) in heard.inEffect<_SetBalance>()) {
      _setBalance(fresh, account, day);
    }
    String key(String account, String currency, Day day, Decimal number) =>
        '$account ${day.iso} ${number.trimmed} $currency';
    final skipped = {
      for (final (account, day, amount, _) in touched)
        key('${nameIn(ledger, account)}', account.currency, _day(day), d(amount)),
    };
    // What a person did to one row can decide what another is matched with.
    final isMatchedAlike =
        touched.isEmpty && heard.inEffect<_ByHand>().isEmpty && heard.inEffect<_Say>().isEmpty;
    String other(Posting posting) => isMatchedAlike || posting.account != inTransit
        ? posting.account
        : posting.number!.isNegative
        ? incomeToReview
        : expensesToReview;
    // These can name another account first, and rows that are like them are skipped.
    final typed = {for (final TypedMatch(:row) in ledger.typedMatches) row};
    // Which of two rows that are alike has which id depends on what was imported first. The second
    // posting is what was on its way, and a third what a bank took of that.
    List<String> untouched(Ledger from, String Function(String) nameOf) => [
      for (final Transaction(:id, :day, :narration, :postings) in from.entries.whereType())
        if (!typed.contains(id) && from.evidenceFor(id!).isNotEmpty)
          if (key(
                nameOf(postings.first.account),
                postings.first.currency!,
                day,
                postings.first.number!,
              )
              case final row when !skipped.contains(row))
            '$row "$narration" ${other(postings[1])}',
    ];
    expect(
      untouched(ledger, (name) => name),
      unorderedEquals(untouched(fresh, (name) => names[name]!)),
    );
    fresh.close();
  }

  /// Every balance that was given is there, and accounts nobody has [touched] start with what makes
  /// the first one right.
  void _checkBalances(Ledger ledger, _Heard heard, Set<_Account> touched) {
    final given = <(_Account, int), Set<Decimal>>{};
    final inFiles = <(String, String)>{};
    for (final f in heard.files) {
      f.balances.forEach((key, amount) => (given[key] ??= {}).add(amount));
      inFiles.addAll([for (final s in f.file.statements) (s.account.bank, s.account.number)]);
    }
    for (final _SetBalance(:account, :day) in heard.inEffect<_SetBalance>()) {
      if (inFiles.contains(account.id)) given[(account, day)] = {account.heldBefore(day)};
    }
    final balances = {
      for (final b in ledger.entries.whereType<Balance>()) (b.account, b.currency, b.day.iso): b,
    };
    expect(balances, hasLength(given.length));
    final first = <_Account, int>{};
    given.forEach((key, amounts) {
      final (account, day) = key;
      final balance = balances[(nameIn(ledger, account), account.currency, _day(day).iso)];
      expect(amounts, contains(balance?.number));
      first[account] = min(first[account] ?? day, day);
    });
    first.forEach((account, day) {
      if (touched.contains(account)) return;
      final name = nameIn(ledger, account)!;
      expect(
        _held(ledger, name, account.currency, day - 1),
        balances[(name, account.currency, _day(day).iso)]!.number,
        reason: 'the opening amount of $name',
      );
    });
  }

  Decimal _held(Ledger ledger, String name, String currency, int day) =>
      ledger.book.balances(on: _day(day))[name]?[currency] ?? Decimal.zero;

  // ---- What people do

  void step() {
    final n = random.nextInt(devices.length), ledger = devices[n], heard = heardBy(ledger);
    switch (random.nextInt(30)) {
      case > 27:
        _payLoan(ledger, (id) => isShared || id.hashCode % devices.length == n);
      case 27:
        _fileInterest(ledger, (id) => isShared || id.hashCode % devices.length == n);
      case > 23:
        _sort(ledger, (id) => isShared || id.hashCode % devices.length == n);
      case > 19:
        _say(ledger);
      case 18 || 19:
        final written = heard.inEffect<_ByHand>().where(
          (act) => isShared || act.batch.device == ledger.changes.device,
        );
        if (written.isNotEmpty) _retype(ledger, pick(written));
      case < 4:
        _import(ledger, {for (var n = 1 + random.nextInt(3); n > 0; n--) pick(downloads)});
      case < 7:
        // After an undo and before settling, a row can be there that no file shows any more.
        final rows = ledger.entries.whereType<Transaction>().where(
          (t) =>
              (isShared || t.id.hashCode % devices.length == n) &&
              ledger.evidenceFor(t.id!).isNotEmpty,
        );
        if (rows.isNotEmpty) _change(ledger, pick(rows));
      case < 9:
        final own = heard.acts.where((act) => act.batch.device == ledger.changes.device);
        if (own.isNotEmpty) _undo(ledger, heard, pick(own));
      case 9:
        final account = pick(accounts);
        if (accounts.indexWhere((a) => a.id == account.id) % devices.length != n) return;
        final name = '${account.place.split(':').first}:Name${++_made}';
        if (nameIn(ledger, account) case final old?) {
          if (ledger.renameAccount(old, name) case final batch?) {
            acts.add(_Rename(batch, account.id, name));
          }
        }
      case 13 || 16 || 17:
        _enterByHand(ledger, pick(accounts));
      case 10:
        _setBalance(ledger, pick(accounts), random.nextInt(_days));
      case 11:
        ledger.settle();
      case 12:
        // Some of what another device has, in any order, and perhaps not for the first time.
        final batches = pick(devices).changes.log()..shuffle(random);
        ledger.receive(batches.take(random.nextInt(batches.length + 1)));
        if (random.nextBool()) ledger.settle();
      default:
        exchange(ledger, pick(devices));
        if (random.nextBool()) ledger.settle();
    }
  }

  void _import(Ledger ledger, Set<_Download> files) {
    final fresh = files.difference(heardBy(ledger).files);
    final result = ledger.importStatements([for (final f in files) f.file]);
    if (fresh.isNotEmpty) acts.add(_Import(result.batch!, fresh));
    if (!hasGaps(ledger)) {
      expect(ledger.settle(), isNull, reason: 'an import leaves nothing to settle');
    }
  }

  /// Null if no file shows the entry.
  _Group? _groupIn(Ledger ledger, String entry) => switch (ledger.evidenceFor(entry).firstOrNull) {
    Evidence(:final fileName, :final place) =>
      downloads.singleWhere((f) => f.file.name == fileName).rows[place['line']],
    null => null,
  };

  void _change(Ledger ledger, Transaction t) {
    final group = _groupIn(ledger, t.id!)!;
    if (group.$1.isShares) return;
    if (oneIn(3)) {
      final batch = ledger.delete('Delete', [t.id!])!;
      final typed = batch.changes.where((change) => change.id != t.id).firstOrNull?.id;
      acts.add(_Edit(batch, t.id!, group, typed: typed, isDelete: true));
      return;
    }
    final text = random.nextBool() ? 'Edit ${++_made}' : null;
    final category = text == null || random.nextBool() ? 'Expenses:C${++_made}' : null;
    final own = t.postings.firstWhere((p) => '${p.number?.trimmed}' == group.$3);
    final batch = ledger.save('Edit', [
      if (category != null) Open(Head(Day(2020, 1, 1)), category),
      edited(
        t,
        narration: text,
        postings: category == null
            ? null
            : [
                Posting(own.account, number: own.number, currency: own.currency),
                Posting(category, number: -own.number!, currency: group.$1.currency),
              ],
      ),
    ])!;
    acts.add(_Edit(batch, t.id!, group, text: text, category: category));
  }

  /// Answers what one of the rows that this device [mayChange] was for. Where nothing is suggested,
  /// that is an account that nobody has opened.
  void _sort(Ledger ledger, bool Function(String id) mayChange) {
    final open = ledger.questions
        .whereType<WhatFor>()
        .where((q) => q.suggestion?.account != nameIn(ledger, loan) || oneIn(4))
        .where((q) => mayChange(q.about.entry.id!) && _groupIn(ledger, q.about.entry.id!) != null)
        .toList();
    if (open.isEmpty) return;
    final suggested = open.where((q) => q.suggestion?.account.startsWith('Expenses:') ?? false);
    final WhatFor(:about, :suggestion) = pick(suggested.isEmpty ? open : suggested);
    final id = about.entry.id!;
    final account = suggested.isEmpty ? 'Expenses:C${++_made}' : suggestion!.account;
    final batch = ledger.categorise({id: account})!;
    acts.add(_Edit(batch, id, _groupIn(ledger, id)!, category: account));
    if (!hasGaps(ledger)) {
      expect(ledger.settle(), isNull, reason: 'an answer leaves nothing to settle');
    }
  }

  /// Accepts that rows pay the loan.
  void _payLoan(Ledger ledger, bool Function(String id) mayChange) {
    for (final WhatFor(:about, :suggestion) in ledger.questions.whereType<WhatFor>().toList()) {
      final id = about.entry.id!, group = _groupIn(ledger, id);
      if (suggestion == null || suggestion.basedOn != null || group == null) continue;
      if (!mayChange(id)) continue;
      expect(suggestion.isSure, isTrue);
      final batch = ledger.categorise({id: suggestion.account})!;
      acts.add(_Edit(batch, id, group, category: _loanNumber));
    }
  }

  void _fileInterest(Ledger ledger, bool Function(String id) mayChange) {
    final all = [
      for (final t in ledger.entries.whereType<Transaction>())
        if (ledger.isLoanInterest(t.id!) && mayChange(t.id!)) t.id!,
    ];
    if (all.isEmpty) return;
    final id = pick(all), category = 'Expenses:C${++_made}';
    acts.add(_File(ledger.categorise({id: category})!, id, category));
    if (!hasGaps(ledger)) expect(ledger.settle(), isNull);
  }

  /// Undoes [act], or whatever was the last to undo or redo it.
  void _undo(Ledger ledger, _Heard heard, _Act act) {
    var root = act;
    while (root is _Undo) {
      root = root.of;
    }
    final (latest, _) = heard.latest(root);
    // Taking back anything but the newest change to a row or a name only does part of it.
    bool isNewest(Iterable<_Act> alike) => alike.every(
      (other) => heard.latest(other).$1.batch.stamp.compareTo(latest.batch.stamp) <= 0,
    );
    final canUndo = switch (root) {
      _Edit(typed: _?) => false,
      _Edit(:final entry) =>
        !isShared && isNewest(heard.acts.whereType<_Edit>().where((e) => e.entry == entry)),
      _File(:final entry) =>
        !isShared && isNewest(heard.acts.whereType<_File>().where((f) => f.entry == entry)),
      _ByHand(:final entry) =>
        !isShared && !heard.acts.any((r) => r is _Retype && r.entry == entry),
      _Retype(:final entry) =>
        !isShared && isNewest(heard.acts.whereType<_Retype>().where((r) => r.entry == entry)),
      _Rename(:final account) => isNewest(
        heard.acts.whereType<_Rename>().where((r) => r.account == account),
      ),
      _ => true,
    };
    if (!canUndo) return;
    if (ledger.undo(latest.batch.id).batch case final batch?) acts.add(_Undo(batch, latest));
  }

  /// Often about something that the bank shows as well, but not always with the same amount, or with
  /// the fee.
  void _enterByHand(Ledger ledger, _Account account) {
    final name = nameIn(ledger, account);
    if (account.isShares || name == null) return;
    final sending = [
      for (final e in account.events)
        if (e.sent != null) e,
    ];
    final event = oneIn(4) ? null : pick(sending.isEmpty || oneIn(3) ? account.events : sending);
    final sent = oneIn(4) ? null : event?.sent;
    final other = sent != null
        ? accounts[sent.to]
        : accounts
              .where((a) => a.id != account.id && a.currency == account.currency && !a.isShares)
              .where((a) => oneIn(6))
              .firstOrNull;
    final otherName = other == null ? null : nameIn(ledger, other);
    if (other != null && otherName == null) return;
    final day = event == null ? random.nextInt(_days) - 3 : event.day + random.nextInt(5) - 2;
    final amount = event == null || event.amount.isZero ? '-1.23' : _nearly(event.amount);
    final text = 'By hand ${++_made}', category = other == null ? 'Expenses:C$_made' : null;
    final t = Transaction(
      Head(_day(day)),
      narration: text,
      postings: [
        ..._postings(
          name,
          amount,
          category ?? otherName!,
          account.currency,
          oneIn(2) && other?.currency == account.currency ? null : sent?.amount,
          other?.currency,
        ),
      ]..shuffle(random),
    );
    final batch = random.nextBool()
        ? ledger.enter('By hand', t)
        : ledger.save('By hand', [
            if (category != null && random.nextBool()) Open(Head(Day(2020, 1, 1)), category),
            t,
          ])!;
    final entry = batch.changes.singleWhere((change) => change.patch['type'] == 'transaction').id;
    acts.add(_ByHand(batch, account, entry, text, amount, category: category, other: other));
  }

  String _nearly(Decimal amount) =>
      '${oneIn(4) ? (amount * d('1.05')).withScale(2) : amount.trimmed}';

  /// With a fee if not all of it has [arrived], or with a price if that is in [another] currency.
  List<Posting> _postings(
    String account,
    String amount,
    String other,
    String currency, [
    Decimal? arrived,
    String? another,
  ]) {
    final rest = -d(amount);
    if (another != null && another != currency) {
      final number = rest.isNegative ? -arrived!.abs() : arrived!.abs();
      final price = PriceSpec(number: rest.abs(), currency: currency, total: true);
      return [
        // Without digits, Beancount doesn't allow for the rounding of the price.
        Posting(account, number: d(amount).withScale(2), currency: currency),
        Posting(other, number: number, currency: another, price: price),
      ];
    }
    final fee = rest - (arrived ?? rest);
    return [
      Posting(account, number: d(amount), currency: currency),
      Posting(other, number: arrived ?? rest, currency: currency),
      if (!fee.isZero) Posting(_fees, number: fee, currency: currency),
    ];
  }

  void _retype(Ledger ledger, _ByHand act) {
    final t = ledger.entry(act.entry), name = nameIn(ledger, act.account);
    if (t is! Transaction || name == null) return;
    if (oneIn(3)) {
      final batch = ledger.delete('Delete', [act.entry])!;
      return acts.add(_Retype(batch, act.entry, isDelete: true));
    }
    final text = random.nextBool() ? 'By hand ${++_made}' : null;
    final amount = text == null ? _nearly(pick(act.account.events).amount) : null;
    final own = t.postings.singleWhere(
      (p) => p.account == name && p.currency == act.account.currency,
    );
    final other = t.postings.firstWhere((p) => !identical(p, own) && p.account != _fees);
    final batch = ledger.save('Edit', [
      edited(
        t,
        narration: text,
        postings: amount == null
            ? null
            : _postings(name, amount, other.account, own.currency!, switch (other.price) {
                null => null,
                _ => other.number,
              }, other.currency),
      ),
    ]);
    if (batch != null) acts.add(_Retype(batch, act.entry, text: text, amount: amount));
  }

  /// Answers a question, takes back a match, or says that any two entries belong together.
  void _say(Ledger ledger) {
    final questions = ledger.matchQuestions;
    final matches = [
      for (final Transfer(:from, :to) in ledger.transfers) (from, to),
      for (final TypedMatch(:typed, :row) in ledger.typedMatches) (row, typed),
    ];
    final all = ledger.entries.whereType<Transaction>();
    if (all.isEmpty) return;
    var same = random.nextBool(), isGuess = false;
    final String a, b;
    switch (random.nextInt(4)) {
      case < 2 when questions.isNotEmpty:
        final MatchQuestion(:about, :candidates) = pick(questions);
        (a, b) = (about, pick(candidates));
      case 2 when matches.isNotEmpty:
        (a, b) = pick(matches);
        same = oneIn(4);
      default:
        (a, b) = (pick(all).id!, pick(all).id!);
        isGuess = true;
    }
    final Batch? batch;
    try {
      batch = same ? ledger.sayTheSame(a, b) : ledger.sayNotTheSame(a, [b]);
    } on ArgumentError {
      expect(isGuess, isTrue, reason: 'a question makes sense');
      return;
    }
    expect(_areMatched(ledger, a, b), same);
    if (batch == null) return;
    acts.add(_Say(batch));
    if (!hasGaps(ledger)) {
      expect(ledger.settle(), isNull, reason: 'a decision leaves nothing to settle');
    }
  }

  void _setBalance(Ledger ledger, _Account account, int day) {
    final name = nameIn(ledger, account);
    if (account.isShares || name == null) return;
    final batch = ledger.setBalance(
      name,
      StatedBalance(_day(day), account.heldBefore(day)),
      account.currency,
    );
    if (batch != null && devices.contains(ledger)) acts.add(_SetBalance(batch, account, day));
  }

  /// Everyone hears everything, and then they agree.
  void meet() {
    for (var round = 0; round < 2; round++) {
      for (final a in devices) {
        for (final b in devices) {
          if (a != b) exchange(a, b);
        }
      }
      for (final ledger in devices) {
        final batch = ledger.settle();
        if (round == 1) expect(batch, isNull, reason: 'there is an end to settling');
      }
    }
    for (final other in devices.skip(1)) {
      expect(saved(other), saved(devices.first));
      expect(other.exportBeancount(), devices.first.exportBeancount());
    }
    check(devices.first);
  }

  void run() {
    for (final ledger in devices) {
      ledger.save('Fees', [
        Open(Head(Day(2020, 1, 1), id: IdMaker.of(['fees'])), _fees),
      ]);
    }
    for (var i = 0; i < 40; i++) {
      step();
      final ledger = pick(devices);
      if (oneIn(6) && !hasGaps(ledger)) {
        ledger.settle();
        check(ledger);
      }
    }
    meet();

    // Once every row has been seen, the ledger holds what the accounts really held.
    final ledger = devices.first, everything = _download('everything.csv', everything: true);
    downloads.add(everything);
    _import(ledger, {everything});
    for (final account in accounts) {
      // Some balances were given before a late row arrived, so a person puts them right.
      final days = {
        for (final f in downloads)
          for (final (of, day) in f.balances.keys)
            if (of == account && f.balances[(of, day)] != account.heldBefore(day)) day,
      };
      for (final day in days) {
        _setBalance(ledger, account, day);
      }
    }
    _payLoan(ledger, (_) => true);
    meet();
    final changed = _notAsAtTheBank(ledger, heardBy(ledger));
    for (final account in accounts.where((a) => !a.isShares && !changed.contains(a))) {
      final name = nameIn(ledger, account)!;
      // What a loan cost is only known where the bank says what is owed.
      final stated = {
        for (final entry in ledger.entries)
          if (entry is Balance && entry.account == name) entry.day.iso,
      };
      for (var day = 0; day <= _days; day++) {
        if (account.isLoan && !stated.contains(_day(day + 1).iso)) continue;
        final held = _held(ledger, name, account.currency, day);
        expect(held, account.heldBefore(day + 1), reason: '${account.place} on day $day');
      }
    }
    if (changed.isEmpty) expect(ledger.book.problems.map((p) => '$p'), isEmpty);
    _checkExport(ledger);
    for (final device in devices) {
      device.close();
    }
  }

  /// A new ledger gets all of it from an export, and Beancount works out the same.
  void _checkExport(Ledger ledger) {
    final folder = Directory.systemTemp.createTempSync('statement_merge'), copy = Ledger.inMemory();
    final path = '${folder.path}/export.beancount', text = ledger.exportBeancount();
    try {
      File(path).writeAsStringSync(text);
      expect(copy.importBeancount(path).problems, isEmpty);
      expect(copy.exportBeancount(), text);
      _checkQuestions(copy, {for (final entry in copy.entries) entry.id!});

      // Its rows aren't added again by the files they came from. An export doesn't say what was
      // deleted, so that comes back.
      final heard = heardBy(ledger);
      final isWhole = heard.inEffect<_Edit>().every((edit) => !edit.isDelete);
      copy.importStatements([for (final f in heard.files.toList()..shuffle(random)) f.file]);
      expect(copy.settle(), isNull);
      List<String> said(Ledger from) => [
        for (final entry in from.entries)
          if (entry is Transaction) printEntry(entry.withId(null)),
      ];
      if (isWhole) {
        expect(said(copy), unorderedEquals(said(ledger)));
        expect(copy.book.balances(), ledger.book.balances());
        expect(
          copy.transfers.map((t) => (t.from, t.to)),
          ledger.transfers.map((t) => (t.from, t.to)),
        );
        expect(
          {for (final a in copy.bankAccounts) a.name},
          {for (final a in ledger.bankAccounts) a.name},
        );
      }
      if (seed > 1 || beancount.without([beancount.python]) != null) return;
      final run = Process.runSync(beancount.python, [beancount.oracle, 'state', path]);
      final state = jsonDecode(run.stdout as String) as Map<String, Object?>;
      expect(state['errors'], hasLength(ledger.book.problems.length));
      expect(
        {
          for (final MapEntry(key: account, value: held) in ledger.book.balances().entries)
            for (final MapEntry(key: currency, :value) in held.entries)
              '$account $currency': value.withScale(20),
        },
        {
          for (final MapEntry(key: account, value: held)
              in (state['balances']! as Map<String, Object?>).entries)
            for (final MapEntry(key: currency, :value) in (held! as Map<String, Object?>).entries)
              '$account $currency': d(value! as String).withScale(20),
        },
      );
    } finally {
      copy.close();
      folder.deleteSync(recursive: true);
    }
  }
}
