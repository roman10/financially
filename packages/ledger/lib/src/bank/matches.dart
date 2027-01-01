import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import 'app_accounts.dart';
import 'bank_row.dart';
import 'conversions.dart';
import 'decisions.dart';
import 'results.dart';
import 'transfers.dart';
import 'typed_entries.dart';

/// Which entries are about the same money: the two sides of a transfer, and what a person entered
/// and the bank's row for it.
///
/// It follows from the entries and from what people decided, and not from the order in which any of
/// it came. What people decided counts first, then what they entered, and then what can be told
/// from rows that nobody has given a category. Where more than one thing fits, it asks.
class Matches {
  /// [typed] are the transactions that people entered, by id. [links] has the links of entries that
  /// say which transfer they were part of when they came with a Beancount file, by entry, and
  /// [imported] those of these entries that no bank file shows. [references] has the ids of all rows
  /// with each reference of a bank, deleted ones included. [open] are the accounts for what
  /// nobody has settled, and [toReview] gives the one for an amount that isn't on its way.
  Matches({
    required this._rows,
    required this._typed,
    required this._imported,
    required this._links,
    required this._references,
    required this._decisions,
    required this._open,
    required this._inTransit,
    required this._toReview,
  }) {
    do {
      _followDecisions();
      _followLinks();
    } while (_matchWritten());
    final unsure = _fitting();
    _ask(MatchKind.typed, [
      for (final (expected, row) in unsure)
        if (_typed.containsKey(expected.entryId)) (expected.entryId, row.id),
    ]);
    _ask(MatchKind.transfer, [
      for (final (expected, row) in unsure)
        if (!_typed.containsKey(expected.entryId)) (expected.entryId, row.id),
    ]);
    _findTransfers();
    _takeSides();
  }

  final Map<String, BankRow> _rows, _imported;
  final Map<String, Transaction> _typed;
  final Map<String, Set<String>> _links, _references;
  final Decisions _decisions;
  final Set<String> _open;
  final String _inTransit;
  final String Function(Decimal number) _toReview;

  final transfers = <Transfer>[], typed = <TypedMatch>[], questions = <MatchQuestion>[];

  /// By the ids of their transactions.
  Map<String, BankRow> get rows => _rows;

  /// The rows in a transfer that only a link in a Beancount file tells of.
  final linkedOnly = <String>{};

  /// The rows that are matched, whose [BankRow.entry] has changed.
  Iterable<BankRow> get matched =>
      _rows.values.where((row) => row.typed != null || row.partner != null);

  /// The rows that stand for an entry of a person, by its id.
  final _takenBy = <String, BankRow>{};
  final _asked = <String>{};

  late final _accounts = {
    for (final row in [..._rows.values, ..._imported.values]) row.account,
  };
  late final _byAmount = _grouped(
    _rows.values.where((row) => row.isUsable),
    (row) => (row.account, row.currency, row.amount),
  );

  static Map<K, List<BankRow>> _grouped<K>(Iterable<BankRow> rows, K Function(BankRow) key) {
    final groups = <K, List<BankRow>>{};
    for (final row in rows) {
      (groups[key(row)] ??= []).add(row);
    }
    return groups;
  }

  /// Whether nobody has said what a row was for.
  bool _isOpen(BankRow row) =>
      row.typed == null && row.chosen.isEmpty ||
      row.others.isNotEmpty && row.others.every((p) => _open.contains(p.account));

  /// An entry and everything that it is matched with so far.
  Iterable<String> _with(String id) {
    final row = _takenBy[id] ?? _rows[id] ?? _imported[id], other = row?.partner;
    return {id, ?row?.id, ?row?.typed, ?other?.id, ?other?.typed};
  }

  bool areMatched(String a, String b) => _with(a).contains(b);

  /// When a person last said of two entries that they aren't the same, or that something they are
  /// matched with isn't. Null if nobody did.
  String? _apartSince(String a, String b) {
    if (_decisions.apart.isEmpty) return null;
    String? last;
    for (final x in _with(a)) {
      for (final y in _with(b)) {
        final said = _decisions.apartSince(x, y);
        if (said != null && (last == null || said.compareTo(last) > 0)) last = said;
      }
    }
    return last;
  }

  bool _areApart(String a, String b) => _apartSince(a, b) != null;

  // ---- What people said

  void _followDecisions() {
    for (final (a, b, said) in _decisions.same) {
      if (areMatched(a, b) || whyNotTheSame(a, b) != null) continue;
      if (_apartSince(a, b) case final later? when later.compareTo(said) > 0) continue;
      if ((_rows[a], _rows[b]) case (final x?, final y?)) {
        _pair(x, y, MatchReason.said);
      } else {
        final row = (_rows[a] ?? _rows[b])!, typed = _rows.containsKey(a) ? b : a;
        switch (_takenBy[typed]) {
          case null:
            _take(typed, row, MatchReason.said);
          // It is a transfer, and this is its other side.
          case final by:
            _pair(by, row, MatchReason.said);
        }
      }
    }
  }

  /// What speaks against two entries being the same, whatever else they are matched with. Null if
  /// nothing does.
  String? whyNotTheSame(String a, String b) {
    if (a == b) return 'These are one entry.';
    final x = _rows[a], y = _rows[b];
    if (x == null && y == null) {
      return _typed.containsKey(a) && _typed.containsKey(b)
          ? 'You entered both of these yourself, so delete one of them.'
          : 'Neither of these is money in a bank’s file.';
    }
    if (x == null || y == null) {
      final row = (x ?? y)!, typed = _typed[x == null ? a : b];
      if (row.isTrade) {
        return 'One is a purchase or sale in a file, and you entered the other, so delete that one if '
            'it is the same.';
      }
      if (typed == null) return 'One of these is neither money in a bank’s file nor your entry.';
      final expected = expectedIn(typed, {
        row.account,
      }).where((expected) => expected.currency == row.currency).firstOrNull;
      if (expected == null) {
        return 'Your entry has no amount in ${row.currency} for ${row.account}.';
      }
      if (expected.amount.sign != row.amount.sign) return 'One is money in, the other is out.';
      return takeFrom(typed, row) == null
          ? 'The amounts differ, and nothing else in your entry can make up for that, so change it '
                'first.'
          : null;
    }
    if (!x.isUsable || !y.isUsable) return 'You changed the amount or account of one of these.';
    if (x.isTrade && y.isTrade) return 'Both are investments that were bought or sold.';
    if (x.currency != y.currency) {
      return _canBeSides(x, y)
          ? null
          : 'Both are money ${x.amount.isNegative ? 'out' : 'in'}, so one can’t have become the '
                'other.';
    }
    if (x.account == y.account) {
      return 'Both are in ${x.account}, so they can’t be the two sides of one transfer.';
    }
    return _canBeSides(x, y) ? null : 'What left one account isn’t what arrived in the other.';
  }

  /// Whether the amounts of two rows allow that they are one transfer. Those in different currencies
  /// always differ.
  bool _canBeSides(BankRow a, BankRow b) =>
      (!a.isTrade || _side(a, b) != null) &&
      (!b.isTrade || _side(b, a) != null) &&
      ((a.currency == b.currency
              ? a.amount == -b.amount
              : a.amount.isNegative != b.amount.isNegative) ||
          _side(a, b) != null ||
          _side(b, a) != null);

  Posting? _side(BankRow row, BankRow other) => sideFor(row, other, _open);

  /// Pairs two rows if neither is in another pair, nor stands for something else that a person
  /// entered.
  void _pair(BankRow a, BankRow b, MatchReason reason) {
    bool isFree(BankRow row, BankRow other) =>
        row.partner == null &&
        (row.typed == null ||
            _side(row, other) != null ||
            row.currency != other.currency && convertedIn(row, other, _open).isNotEmpty);
    if (!isFree(a, b) || !isFree(b, a)) return;
    a.partner = b;
    b.partner = a;
    final (from, to) = a.amount.isNegative ? (a, b) : (b, a);
    transfers.add(
      Transfer(
        from: from.id,
        to: to.id,
        reason: reason,
        named: reason == MatchReason.number ? namedNumber(a, b) : null,
      ),
    );
  }

  bool _take(String typed, BankRow row, MatchReason reason) {
    final entry = _typed[typed]!;
    if (row.typed != null || !_isFor(entry, row)) return false;
    row
      ..entry = takeFrom(entry, row)!
      ..typed = typed;
    _takenBy[typed] = row;
    this.typed.add(TypedMatch(typed: typed, row: row.id, reason: reason));
    return true;
  }

  /// Whether an entry can be for [row] if that is a side of a transfer already. Then it has to be
  /// about the same transfer, though a bank may have taken a fee that the entry doesn't have.
  bool _isFor(Transaction entry, BankRow row) => switch (row.partner) {
    // The units would be gone.
    _ when row.isTrade => false,
    null => true,
    final other => expectedIn(entry, {other.account}).any(
      (expected) => expected.currency == other.currency && isSimilar(expected.amount, other.amount),
    ),
  };

  static bool _isExactly(Expected expected, BankRow row) =>
      (expected.account, expected.currency, expected.amount) ==
      (row.account, row.currency, row.amount);

  /// Whether what is [expected] is the row itself.
  static bool _isOwn(Expected expected, BankRow row) =>
      (expected.account, expected.currency) == (row.account, row.currency);

  void _followLinks() {
    final byLink = <String, List<String>>{};
    _links.forEach((id, links) {
      for (final link in links) {
        (byLink[link] ??= []).add(id);
      }
    });
    byLink.forEach((link, ids) {
      if (ids case [final a, final b] when link == transferLink(a, b) && !_areApart(a, b)) {
        final x = _rows[a] ?? _imported[a], y = _rows[b] ?? _imported[b];
        if (x == null || y == null || x.partner != null || y.partner != null) return;
        if (!x.isUsable || !y.isUsable || !_canBeSides(x, y)) return;
        _pair(x, y, MatchReason.said);
        if (x.partner == y) linkedOnly.addAll([a, b]);
      }
    });
  }

  // ---- What people entered

  /// Matches what people wrote with the only row that fits it, if nothing else fits that row.
  /// Returns whether there was any. A row that takes over a transfer expects its other side then.
  bool _matchWritten() {
    final fitting = _fitting();
    final perRow = <String, int>{}, perExpected = Map<Expected, int>.identity();
    for (final (expected, row) in fitting) {
      perRow[row.id] = (perRow[row.id] ?? 0) + 1;
      perExpected[expected] = (perExpected[expected] ?? 0) + 1;
    }
    final sure = [
      for (final (expected, row) in fitting)
        if (perRow[row.id] == 1 && perExpected[expected] == 1 && _agree(expected, row))
          (expected, row),
      // Of a transfer that a person entered, the side that pays takes it.
    ]..sort((a, b) => a.$2.amount.compareTo(b.$2.amount));
    var any = false;
    for (final (expected, row) in sure) {
      if (_takenBy.containsKey(expected.entryId)) continue;
      if (_rows[expected.entryId] case final from?) {
        if (from.partner != null || row.partner != null) continue;
        _pair(from, row, MatchReason.written);
        any |= from.partner == row;
      } else {
        any |= _take(expected.entryId, row, MatchReason.written);
      }
    }
    return any;
  }

  /// Whether nobody has said something else about [row] than what is [expected].
  bool _agree(Expected expected, BankRow row) {
    if (_isOpen(row)) return true;
    if (_rows[expected.entryId] case final from?) {
      return expectedIn(row.entry, {from.account}).any((back) => _isExactly(back, from));
    }
    // It was filed under what they entered too.
    return row.partner != null ||
        _accountsOf(row.entry).containsAll(_accountsOf(_typed[expected.entryId]!));
  }

  static Set<String> _accountsOf(Transaction entry) => {
    for (final posting in entry.postings) posting.account,
  };

  /// Everything that people wrote about a bank account and that isn't matched yet, with the rows
  /// that have the same amount and nearly the same day.
  List<(Expected, BankRow)> _fitting() => [
    for (final MapEntry(key: id, value: entry) in _typed.entries)
      if (!_takenBy.containsKey(id))
        for (final expected in expectedIn(entry, _accounts))
          for (final row in _rowsWith(expected))
            if (row.typed == null && _isFor(entry, row) && takeFrom(entry, row) != null)
              (expected, row),
    for (final from in _rows.values)
      if (from.partner == null && from.isUsable && !_isOpen(from))
        for (final expected in expectedIn(from.entry, _accounts))
          if (!_isOwn(expected, from))
            for (final row in _rowsWith(expected))
              if (row.partner == null && (row.typed == null || _agree(expected, row)))
                (expected, row),
  ];

  Iterable<BankRow> _rowsWith(Expected expected) =>
      _rowsNear(expected).where((row) => !_areApart(expected.entryId, row.id));

  Iterable<BankRow> _rowsNear(Expected expected) =>
      (_byAmount[(expected.account, expected.currency, expected.amount)] ?? const []).where(
        expected.isNear,
      );

  /// Every row that fits something a person wrote, whatever they are matched with now.
  late final _expectedRows = {
    for (final entry in [
      ..._typed.values,
      for (final row in _rows.values)
        if (row.isUsable && !_isOpen(row)) row.entry,
    ])
      for (final expected in expectedIn(entry, _accounts))
        for (final row in _rowsNear(expected))
          if (row.id != entry.id) row.id,
  };

  // ---- Transfers that nobody wrote about

  void _findTransfers() {
    // Those that only a link pairs count too, so that it is known which ones need the link.
    bool isLeft(BankRow row) =>
        row.isUsable && (row.partner == null || linkedOnly.contains(row.id));
    final rows = [..._rows.values.where(isLeft)];
    final open = {
      for (final row in rows)
        if (_isOpen(row)) row.id,
    };
    bool areOpen(BankRow a, BankRow b) => open.contains(a.id) && open.contains(b.id);

    final conversions = Conversions(_rows.values, _references);
    final changed = [
      for (final (a, b) in conversions.among(rows))
        if (open.contains(a.id) || open.contains(b.id))
          if (!_areApart(a.id, b.id)) (a, b),
    ];
    // Here it doesn't matter what else fits, such as a fee, or a transfer of the same amount.
    _pairOnly([
      for (final (a, b) in changed)
        if (areOpen(a, b) && conversions.isCertain(a, b)) (a, b),
    ], conversions.proof);

    MatchReason? sign(BankRow a, BankRow b) => a.currency != b.currency
        ? conversions.proof(a, b)
        : signOfTransfer(a, b) ?? (_isSaid(a, b) || _isSaid(b, a) ? MatchReason.written : null);
    final both = <(BankRow, BankRow)>[], one = <(String, String)>[], likely = <(String, String)>[];
    void fits(BankRow a, BankRow b) {
      if (areOpen(a, b)) {
        both.add((a, b));
      } else if (open.contains(a.id) || open.contains(b.id)) {
        // A person gave one a category, so it is only worth asking if something points to it.
        if (a.typed != null || b.typed != null || sign(a, b) == null) return;
        one.add(open.contains(a.id) ? (a.id, b.id) : (b.id, a.id));
      }
    }

    final received = _grouped(
      rows.where((row) => isLeft(row) && !row.amount.isNegative),
      (row) => (row.currency, row.amount),
    );
    for (final a in rows.where((row) => isLeft(row) && row.amount.isNegative)) {
      for (final b in received[(a.currency, -a.amount)] ?? const <BankRow>[]) {
        if (canBeTransfer(a, b) && !_areApart(a.id, b.id)) fits(a, b);
      }
    }
    for (final (a, b) in changed) {
      if (!isLeft(a) || !isLeft(b)) continue;
      if (conversions.proof(a, b) != null) {
        fits(a, b);
      } else if (areOpen(a, b) && conversions.isLikely(a, b)) {
        likely.add((a.id, b.id));
      }
    }
    final unsure = _pairOnly(_withoutReturned(both), sign);
    bool areFree((String, String) pair) =>
        _rows[pair.$1]!.partner == null && _rows[pair.$2]!.partner == null;
    // An exact amount says more than a rate does, so these only get what is left.
    final isUnsure = {
      for (final (a, b) in unsure) ...[a, b],
    };
    bool isStillLeft(BankRow row, BankRow other) =>
        (row.partner == null || row.partner == other) && !isUnsure.contains(row.id);
    final byRate = _withoutReturned([
      for (final (a, b) in likely)
        if ((_rows[a]!, _rows[b]!) case final pair
            when isStillLeft(pair.$1, pair.$2) && isStillLeft(pair.$2, pair.$1))
          pair,
    ]);
    for (final pair in _onlyOnes(byRate)) {
      if (conversions.isPayout(pair.$1, pair.$2)) _pairIfFree(pair, MatchReason.place);
    }
    _askAboutSimilar();
    _ask(MatchKind.transfer, unsure);
    _ask(MatchKind.transfer, [
      for (final (a, b) in byRate)
        if (areFree((a.id, b.id))) (a.id, b.id),
    ]);
    _ask(MatchKind.transfer, [...one.where(areFree)], firstIsAsked: true);
    _askAboutSlowCards();
  }

  /// Whether a person said that the money of [row] is at the bank of [other], which had no file then.
  static bool _isSaid(BankRow row, BankRow other) {
    final bank = elsewhereAt(other.bank?.bank ?? '');
    // They can have said more than its name, such as “Wise Business”.
    return bank != null &&
        row.others.any((p) => p.account == bank || p.account.startsWith('$bank-'));
  }

  /// Pairs those of [fitting] where the text of one names the number of the other's account, if
  /// nothing speaks as clearly for another row. Then those left where neither row fits another one,
  /// if there is a [sign] that they belong together. Returns the others.
  ///
  /// Two equal payments to one account are left to a person, also if each has a row on its own day.
  /// Where money takes a day, the row of today can be yesterday's payment, whose own row isn't here.
  List<(String, String)> _pairOnly(
    List<(BankRow, BankRow)> fitting,
    MatchReason? Function(BankRow a, BankRow b) sign,
  ) {
    final reasons = {for (final pair in fitting) pair: sign(pair.$1, pair.$2)};
    bool isClear((BankRow, BankRow) pair) =>
        reasons[pair] != null && reasons[pair] != MatchReason.place;
    final taken = <String>{};
    for (final pair in _onlyOnes(fitting.where(isClear))) {
      if (reasons[pair] == MatchReason.number && _pairIfFree(pair, MatchReason.number)) {
        taken.addAll([pair.$1.id, pair.$2.id]);
      }
    }
    final left = [
      for (final (a, b) in fitting)
        if (!taken.contains(a.id) && !taken.contains(b.id)) (a, b),
    ];
    for (final pair in _onlyOnes(left)) {
      _pairIfFree(pair, reasons[pair]);
    }
    return [
      for (final (a, b) in left)
        if (a.partner == null && b.partner == null) (a.id, b.id),
    ];
  }

  /// The [pairs] without those of a payout that came back to the service, if what arrived fits another
  /// payout too. A service that sends the same money again has it as two payouts, and one arrives.
  List<(BankRow, BankRow)> _withoutReturned(List<(BankRow, BankRow)> pairs) {
    final fitting = <String, Set<String>>{};
    for (final (a, b) in pairs) {
      // One that was sent after the money arrived can't be it.
      if (!a.isOwnMoney || a.day.compareTo(b.day) > 0) continue;
      if (!_returned.contains(a.id)) (fitting[b.id] ??= {}).add(a.id);
    }
    return [
      for (final (a, b) in pairs)
        if (!_returned.contains(a.id) || !fitting.containsKey(b.id)) (a, b),
    ];
  }

  /// The payouts of services that the same amount came back for, as after one that failed.
  late final _returned = () {
    final sent = _grouped(
      _rows.values.where((row) => row.isOwnMoney && row.amount.isNegative),
      (row) => (row.account, row.currency, row.amount),
    );
    final back = _rows.values.where((row) => row.isOwnMoney && row.amount.sign > 0).toList()
      ..sort((a, b) => _byDay(a.id, b.id));
    final returned = <String>{};
    for (final row in back) {
      final before = [
        for (final payout in sent[(row.account, row.currency, -row.amount)] ?? const <BankRow>[])
          if (!returned.contains(payout.id) &&
              payout.day.compareTo(row.day) <= 0 &&
              daysBetween(payout.day, row.day) <= mostDaysToReturn)
            payout,
      ]..sort((a, b) => _byDay(a.id, b.id));
      // One of the same day is more likely the next attempt.
      final last = before.where((payout) => payout.day != row.day).lastOrNull ?? before.firstOrNull;
      if (last != null) returned.add(last.id);
    }
    return returned;
  }();

  /// Those of [pairs] whose rows are in no other one.
  static Set<(BankRow, BankRow)> _onlyOnes(Iterable<(BankRow, BankRow)> pairs) {
    final uses = <String, int>{};
    for (final (a, b) in pairs) {
      uses[a.id] = (uses[a.id] ?? 0) + 1;
      uses[b.id] = (uses[b.id] ?? 0) + 1;
    }
    return {
      for (final (a, b) in pairs)
        if (uses[a.id] == 1 && uses[b.id] == 1) (a, b),
    };
  }

  /// Pairs two rows if there is a [reason] and nothing else is known or asked about either. Returns
  /// whether they are a pair now, which can be because of a link that isn't needed then.
  bool _pairIfFree((BankRow, BankRow) pair, MatchReason? reason) {
    final (a, b) = pair;
    if (a.partner == b) {
      // Without the link, something that a person wrote would come first.
      if (reason == null || _expectedRows.contains(a.id) || _expectedRows.contains(b.id)) {
        return true;
      }
      linkedOnly.removeAll([a.id, b.id]);
      transfers
        ..removeWhere((transfer) => transfer.from == a.id)
        ..add(Transfer(from: a.id, to: b.id, reason: reason));
      return true;
    }
    if (a.partner != null || b.partner != null || reason == null) return false;
    if (_asked.contains(a.id) || _asked.contains(b.id)) return false;
    _pair(a, b, reason);
    return a.partner == b;
  }

  // ---- Questions

  /// Asks about what a person wrote with an amount that no row has, if one comes close.
  void _askAboutSimilar() {
    final byDay = <(String, String, Day), List<BankRow>>{};
    for (final row in _rows.values) {
      if (row.typed != null || !row.isUsable || !_isOpen(row)) continue;
      for (final day in {row.day, row.purchased}) {
        (byDay[(row.account, row.currency, day)] ??= []).add(row);
      }
    }
    Iterable<BankRow> similar(Expected expected) =>
        {for (final day in expected.daysNear) ...?byDay[(expected.account, expected.currency, day)]}
            .where(
              (row) =>
                  isSimilar(expected.amount, row.amount) && !_areApart(expected.entryId, row.id),
            );

    _ask(MatchKind.typed, [
      for (final MapEntry(key: id, value: entry) in _typed.entries)
        if (!_takenBy.containsKey(id) && !_asked.contains(id))
          for (final expected in expectedIn(entry, _accounts))
            for (final row in similar(expected))
              if (_isFor(entry, row) && takeFrom(entry, row) != null) (id, row.id),
    ]);
    _ask(MatchKind.transfer, [
      for (final from in _rows.values)
        if (from.partner == null && from.isUsable && !_isOpen(from))
          for (final expected in expectedIn(from.entry, _accounts))
            if (!_isOwn(expected, from))
              for (final row in similar(expected))
                if (row.partner == null) (from.id, row.id),
    ]);
  }

  /// Asks about payments with the whole number of a card, if the card shows the same amount later than
  /// other transfers arrive. The number only says which card it was, so the days still leave a doubt.
  void _askAboutSlowCards() {
    bool isFree(BankRow row) =>
        row.partner == null && row.typed == null && row.isUsable && _isOpen(row);
    final cards = {
      for (final row in _rows.values)
        if (row.isOwed) row.account,
    };
    _ask(MatchKind.transfer, [
      for (final a in _rows.values)
        if (a.amount.isNegative && !a.isOwed && !a.isTrade && isFree(a))
          for (final card in cards)
            for (final b in _byAmount[(card, a.currency, -a.amount)] ?? const <BankRow>[])
              if (isFree(b) &&
                  daysBetween(a.day, b.day) <= mostDaysToCard &&
                  namesWhole(b.bank!.number, text: a.text) &&
                  !_areApart(a.id, b.id))
                (a.id, b.id),
    ]);
  }

  /// Asks about [pairs] that may go together. Entries that are linked by any of them are sorted out
  /// with as few questions as there are entries on the shorter side, or on the first one if
  /// [firstIsAsked].
  void _ask(MatchKind kind, List<(String, String)> pairs, {bool firstIsAsked = false}) {
    final first = <String, Set<String>>{}, second = <String, Set<String>>{};
    for (final (a, b) in pairs) {
      if (_asked.contains(a) || _asked.contains(b)) continue;
      if (second.containsKey(a) || first.containsKey(b)) continue;
      (first[a] ??= {}).add(b);
      (second[b] ??= {}).add(a);
    }
    final seen = <String>{};
    for (final start in first.keys) {
      if (seen.contains(start)) continue;
      final firsts = {start}, seconds = <String>{}, next = [start];
      while (next.isNotEmpty) {
        final id = next.removeLast();
        for (final other in firsts.contains(id) ? first[id]! : second[id]!) {
          if ((firsts.contains(id) ? seconds : firsts).add(other)) next.add(other);
        }
      }
      seen.addAll(firsts);
      final isFirst = firstIsAsked || firsts.length <= seconds.length;
      for (final id in isFirst ? firsts : seconds) {
        questions.add(
          MatchQuestion(
            kind,
            about: id,
            candidates: (isFirst ? first : second)[id]!.toList()..sort(_byDay),
          ),
        );
      }
      _asked.addAll([...firsts, ...seconds]);
    }
  }

  int _byDay(String a, String b) {
    final byDay = _dayOf(a).compareTo(_dayOf(b));
    return byDay != 0 ? byDay : a.compareTo(b);
  }

  String _dayOf(String id) => ((_rows[id] ?? _imported[id])?.day ?? _typed[id]!.day).iso;

  // ---- What it leads to

  void _takeSides() {
    for (final Transfer(:from, :to) in transfers) {
      final a = (_rows[from] ?? _imported[from])!, b = (_rows[to] ?? _imported[to])!;
      final isConversion = a.currency != b.currency;
      var ours = _side(a, b), theirs = _side(b, a);
      if (isConversion && ours == null && theirs == null) {
        final (paid, got) = asConversion(a, b, inTransit: _inTransit, open: _open);
        a.entry = paid;
        b.entry = got;
        continue;
      }
      if (ours != null && theirs != null && (isConversion || ours.number != -theirs.number!)) {
        // Both have what was lost on the way, such as a fee, or what it became in another currency,
        // and it counts once. One with what the other bank shows knows best, and then the one that
        // names the other account.
        int rank(Posting side, BankRow other) =>
            (side.number == other.amount ? 2 : 0) + (side.account == other.account ? 1 : 0);
        final isTheirs = a.isTrade == b.isTrade ? rank(theirs, a) > rank(ours, b) : b.isTrade;
        isTheirs ? ours = null : theirs = null;
      }
      final onItsWay = ours?.number ?? -(theirs?.number ?? a.amount);
      // What became another currency has as many digits as its bank gives it.
      Decimal like(BankRow row, Decimal number) =>
          isConversion && row.own.number == number ? row.own.number! : number;
      for (final (row, other, side, amount) in [
        (a, b, ours, like(b, onItsWay)),
        (b, a, theirs, like(a, -onItsWay)),
      ]) {
        row.entry = asSideOf(
          row,
          other,
          side: side,
          onItsWay: amount,
          inTransit: _inTransit,
          open: _open,
          toReview: _toReview,
        );
      }
    }
    transfers.sort((a, b) => _byDay(a.from, b.from));
    typed.sort((a, b) => _byDay(a.row, b.row));
    questions.sort((a, b) => _byDay(a.about, b.about));
  }
}
