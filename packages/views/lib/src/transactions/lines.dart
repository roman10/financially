import 'package:ledger/ledger.dart' show Day, Decimal, Transaction;

import '../ledger/now.dart';
import '../review/proposed.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import 'payee.dart';
import 'search.dart';
import 'sides.dart';

/// A transaction in the list, or both sides of a transfer.
class TransactionRow {
  const TransactionRow({
    required this.entryId,
    this.otherId,
    required this.day,
    required this.title,
    required this.purpose,
    required this.account,
    required this.amount,
    this.cameIn = false,
    this.isTransfer = false,
    this.isUnsorted = false,
    this.suggestion,
  });

  /// The transaction, and for a transfer the one on its other side.
  final String entryId;
  final String? otherId;
  final Day day;
  final String title;

  /// What it was for, such as “Groceries”, or “Part of 132.75” if the rest was for something else.
  final String purpose;

  /// Where the money was, or “A to B”.
  final String account;

  /// `−132.75`, with its currency if that isn't the main one. A transfer has no sign.
  final String amount;

  /// Whether it is money that the person didn't have before, and not a transfer.
  final bool cameIn;
  final bool isTransfer, isUnsorted;

  /// What it surely was for, though nobody has said so yet. Null if it is sorted, or if that is no
  /// more than a guess.
  final Category? suggestion;

  bool isAbout(String? id) => id != null && (id == entryId || id == otherId);
}

/// A row, with what it counts for in a total. Money that came in is above zero there. What only
/// moved between own accounts isn't in it.
///
/// What a file has of it is in [inFile]: the money of every side of a transfer, so that the amounts of
/// a file add up, and no units of an investment. It is empty if no money moved. [category] has no “part of” in it.
typedef Line = ({TransactionRow row, List<Put> counted, List<FiledPut> inFile, String category});

/// An amount with the transaction that it is in. The two sides of a transfer can have different days.
typedef FiledPut = ({Transaction entry, Put put});

/// Makes the rows. One for each state of the ledger, because those without a filter and what can be
/// searched in stay the same.
class Lines {
  Lines._(this._now) : _sides = Sides.of(_now);

  /// Others while amounts are hidden, because the rows are kept with their amounts as they are written.
  static final _known = Expando<Lines>(), _knownHidden = Expando<Lines>();
  factory Lines.of(LedgerNow now) => (Money.isHidden ? _knownHidden : _known)[now] ??= Lines._(now);

  final LedgerNow _now;
  final Sides _sides;
  final _wholes = <Side, Line>{};
  late final _searchable = {for (final side in _sides.all) side: _searchableIn(side)};

  /// Newest first.
  Iterable<Line> where(TransactionFilter filter, {required Day today}) sync* {
    final TransactionFilter(:account, :category, :period, :isUnsorted, :payeeOf) = filter;
    final alike = payeeOf == null ? null : alikeTo(_now, payeeOf).toSet();
    final search = Search(filter.search, today: today), belongings = _now.of(filter.whose);
    final isOfOne = filter.whose is! Everyone;
    final proposed = filter.isAsInReport ? Proposed.of(_now) : null;
    for (final side in _sides.all) {
      if (period != null && !period.has(side.entry.day)) continue;
      if (account != null && !side.isIn(account)) continue;
      if (alike != null && !alike.contains(side)) continue;
      if (!search.isEmpty && !search.finds(_searchable[side]!)) continue;
      if (category != null || isUnsorted) {
        final part = [
          for (final put in side.purposes)
            if ((category == null ||
                    isWithin(
                      proposed?.categoryFor(side.entry, put.account) ?? put.account,
                      category,
                    )) &&
                (!isUnsorted || isToReview(put.account)))
              put,
        ];
        if (part.isEmpty) continue;
        if (!isOfOne) {
          yield _partOf(side, part);
        } else {
          final theirs = [
            for (final put in part)
              if (_theirs(put, side, belongings) case final theirs when !theirs.number.isZero)
                theirs,
          ];
          if (theirs.isNotEmpty) yield _partOf(side, theirs);
        }
      } else if (isOfOne) {
        if (side.isFirst) {
          if (_ofOne(side, account, belongings) case final line?) yield line;
        }
      } else if (side.partner case final partner?
          when account != null && !side.isTrade && !partner.isIn(account)) {
        yield _sideIn(side, account);
      } else if (side.isFirst) {
        if (account == null) {
          yield _whole(side);
        } else if (side.isMove || side.ownAccounts.length == 1) {
          final (:row, :counted, :inFile, :category) = _whole(side);
          yield (
            row: row,
            counted: counted,
            // The list says both accounts, but a file is about the one that was asked for.
            inFile: [
              for (final filed in inFile)
                if (isWithin(filed.put.account, account) || !_isOwn(filed.put.account)) filed,
            ],
            category: category,
          );
        } else {
          yield _sideIn(side, account);
        }
      }
    }
  }

  Line _whole(Side side) => _wholes[side] ??= _wholeOf(side);

  Line _wholeOf(Side side) {
    final Side(:own, :purposes, :partner, :isMove, :isTrade, :money) = side;
    if (!isMove && !isTrade) return _line(side, money: money, counted: own);
    final costs = [...purposes, ...?partner?.purposes];
    return _line(
      side,
      money: money,
      inFile: _bothSidesOf(side),
      hasSign: false,
      counted: [for (final put in costs) put.turned],
    );
  }

  /// What it was in one account, where a transfer comes in or goes out like anything else.
  Line _sideIn(Side side, String account) {
    final money = [
      for (final put in side.own.isEmpty ? side.onItsWay : side.own)
        if (isWithin(put.account, account)) put,
    ];
    return _line(side, money: money.isEmpty ? side.own : money, counted: money, isWithin: true);
  }

  /// What it was for one person. Moving money between accounts that are theirs alike is nothing to
  /// them, but between theirs and somebody else's it came in or went out.
  Line? _ofOne(Side side, String? account, Belongings belongings) {
    final own = [...side.own, ...?side.partner?.own];
    final shares = {for (final put in own) put.account: belongings.of(put.account)};
    if (shares.values.every((share) => share == null)) return null;
    final isAlike = {for (final share in shares.values) share?.count}.length == 1;
    final share = shares.values.nonNulls.first;
    final isInOne = account != null && shares.length > 1;
    if (isAlike && !isInOne) {
      final whole = _whole(side), counted = whole.counted;
      if (share.isWhole) return whole;
      return _line(
        side,
        money: [for (final put in side.money) _partIn(put, share)],
        counted: [for (final put in counted) _partIn(put, share)],
        inFile: !side.isMove && !side.isTrade
            ? null
            : [
                for (final (:entry, :put) in _bothSidesOf(side))
                  (entry: entry, put: _partIn(put, share)),
              ],
        hasSign: !side.isMove && !side.isTrade,
        purpose: _partly(side),
      );
    }
    final inFile = [
      for (final (:entry, :put) in _bothSidesOf(side))
        if (account == null || isWithin(put.account, account))
          if (shares[put.account] case final share?) (entry: entry, put: _partIn(put, share)),
    ];
    final theirs = [for (final (entry: _, :put) in inFile) put];
    return theirs.isEmpty
        ? null
        : _line(side, money: theirs, counted: theirs, inFile: inFile, isTransfer: false);
  }

  static bool _isOwn(String account) =>
      account.startsWith('Assets:') || account.startsWith('Liabilities:');

  static List<FiledPut> _bothSidesOf(Side side) => [
    for (final Side(:entry, :own, :units) in [side, ?side.partner])
      for (final put in own)
        if (!units.contains(put)) (entry: entry, put: put),
  ];

  static Put _partIn(Put put, Share share) =>
      (account: put.account, currency: put.currency, number: share.of(put.number, put.currency));

  /// Their part of what it was for.
  static Put _theirs(Put put, Side side, Belongings belongings) => (
    account: put.account,
    currency: put.currency,
    number: belongings.partOf(put.number, put.currency, side.own),
  );

  /// “Groceries, part of 132.75”
  String _partly(Side side) =>
      '${_purposeOf(side)}, part of ${_whole(side).row.amount.replaceFirst(_sign, '')}';

  /// What it was for one category.
  Line _partOf(Side side, List<Put> part) {
    final money = [for (final put in part) put.turned];
    final isAll =
        part.length == side.purposes.length && !side.isMove && part.every(side.purposes.contains);
    return _line(
      side,
      money: money,
      counted: money,
      category: _namesOf(part),
      purpose: isAll ? null : 'Part of ${_whole(side).row.amount.replaceFirst(_sign, '')}',
    );
  }

  static final _sign = RegExp('^[−+]');

  Line _line(
    Side side, {
    required List<Put> money,
    required List<Put> counted,
    bool hasSign = true,
    bool isWithin = false,
    bool? isTransfer,
    String? purpose,
    String? category,
    List<FiledPut>? inFile,
  }) {
    final Side(:entry, :isMove, :isUnsorted, :partner) = side;
    final totals = totalsOf(money);
    final row = TransactionRow(
      entryId: entry.id!,
      otherId: partner?.entry.id,
      day: entry.day,
      title: hideAmountsIn(_now.titleOf(entry)),
      purpose: purpose ?? _purposeOf(side),
      account: _whereOf(side, isWithin: isWithin),
      amount: _written(totals, hasSign: hasSign),
      cameIn: hasSign && !isMove && totals.values.any((total) => total.sign > 0),
      isTransfer: isTransfer ?? isMove,
      isUnsorted: isUnsorted || (partner?.isUnsorted ?? false),
      // A row about a part of it says so, and has no room for more.
      suggestion: purpose == null ? _suggestionFor(side) : null,
    );
    return (
      row: row,
      counted: counted,
      inFile: inFile ?? [for (final put in money) (entry: entry, put: put)],
      category: category ?? _purposeOf(side),
    );
  }

  String _written(Map<String, Decimal> totals, {required bool hasSign}) {
    final main = _now.mainCurrency;
    if (totals.isEmpty) return Money(Decimal.zero, main).number;
    return [
      for (final MapEntry(key: currency, value: total) in totals.entries)
        switch (_now.names.amount(hasSign ? total : total.abs(), currency)) {
          final money when currency == main => hasSign ? money.signedNumber : money.number,
          final money => hasSign ? money.signed : money.text,
        },
    ].join(', ');
  }

  Category? _suggestionFor(Side side) {
    if (!side.isUnsorted || side.isMove || side.isTrade || side.partner != null) return null;
    if (side.purposes.length != 1) return null;
    return Proposed.of(_now).sureFor(side.entry, _now.names);
  }

  String _purposeOf(Side side) {
    if (side.isTrade) return dealtIn(side.entry);
    if (side.isMove) return 'Transfer';
    if (side.unitsPaidIn(_now.ledger) != null) return 'For an investment';
    return _namesOf([...side.purposes, ...side.onItsWay]);
  }

  String _namesOf(Iterable<Put> puts) =>
      {for (final put in puts) _now.names.of(put.account)}.join(', ');

  String _whereOf(Side side, {required bool isWithin}) {
    if (side.isMove) {
      final (from, to) = _endsOf(side);
      if (isWithin && side.partner != null) return side.isFrom ? 'To $to' : 'From $from';
      if (from.isNotEmpty && to.isNotEmpty) return '$from to $to';
    }
    if (side.isExchange) {
      final (:left, :came) = exchangedIn(side.entry);
      String names(Map<String, Decimal> units) => units.keys.map(_now.names.of).join(', ');
      final (from, to) = (names(left), names(came));
      return from == to ? to : '$from to $to';
    }
    if (side.isTrade) return side.tradeAccounts.map(_now.names.of).join(', ');
    return side.ownAccounts.map(_now.names.of).join(', ');
  }

  /// The accounts that money left and arrived in.
  (String from, String to) _endsOf(Side side) {
    if (side.partner case final partner?) {
      final (from, to) = side.isFrom ? (side, partner) : (partner, side);
      return (_namesOf(from.own), _namesOf(to.own));
    }
    return (
      _namesOf(side.own.where((put) => put.number.isNegative)),
      _namesOf(side.own.where((put) => put.number.sign > 0)),
    );
  }

  Searchable _searchableIn(Side side) {
    final both = [side, ?side.partner];
    return (
      text: [
        for (final Side(:entry) in both) ...[?entry.payee, ?entry.narration, ...entry.head.tags],
        for (final some in both) ...[
          _purposeOf(some),
          for (final put in [...some.purposes, ...some.own]) _now.names.of(put.account),
        ],
      ].join('\n').toLowerCase(),
      amounts: {
        for (final some in both)
          for (final put in [...some.own, ...some.purposes]) _digits(put.number),
      },
      numbers: {
        for (final some in both)
          for (final put in [...some.own, ...some.purposes]) put.number.abs(),
      },
      days: {for (final some in both) some.entry.day},
    );
  }

  static String _digits(Decimal number) {
    final digits = number.abs();
    return '${digits.scale < 2 ? digits.withScale(2) : digits}';
  }
}
