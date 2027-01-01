import 'package:ledger/ledger.dart';

import '../files/held.dart';
import '../ledger/now.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import '../transactions/search.dart';
import '../transactions/sides.dart';
import 'arguments.dart';
import 'given.dart';
import 'sight.dart';

/// What an agent calls an account that it can't see.
const anotherAccount = 'another account';

/// A transaction as far as an agent can see it, or both sides of a transfer.
class Seen {
  Seen(this._sight, this.side, this.partner);
  final Sight _sight;
  final Side side;

  /// Null also if there is one that the agent can't see.
  final Side? partner;

  late final List<Side> sides = [side, ?partner];
  Transaction get entry => side.entry;
  String get id => entry.id!;
  Day get day => entry.day;

  /// With that of the other side.
  List<String> get ids => [for (final side in sides) side.entry.id!];

  /// Whether another account has to do with it that the agent can't see, or a day.
  late final bool isCut =
      side.partner != null && partner == null ||
      sides.any((side) => !side.ownAccounts.every(_sight.hasAccount));

  bool get isTrade => side.isTrade;
  bool get isTransfer => side.isMove;
  bool get isUnsorted => sides.any((side) => side.isUnsorted);

  /// What it did to the accounts that the agent can see.
  late final List<Put> own = sides.expand(ownOf).toList();
  Iterable<Put> ownOf(Side side) => side.own.where((put) => _sight.hasAccount(put.account));

  /// What it was for, as far as those accounts paid it or got it.
  late final List<Put> purposes = [
    for (final side in sides)
      for (final (:account, :currency, :number) in side.purposes)
        if (_sight.belongings.partOf(number, currency, side.own) case final part
            when !part.isZero || number.isZero)
          (account: account, currency: currency, number: part),
  ];

  /// Whether [amounts] has a sign. A transfer and an investment go two ways.
  bool get hasSign => !isTransfer && !isTrade;

  /// How much it was about, in each currency: below zero if money went out.
  late final Map<String, Decimal> amounts = () {
    final totals = totalsOf(switch (isCut) {
      false => side.money,
      true => switch ([
        for (final put in ownOf(side))
          if (!side.units.contains(put)) put,
      ]) {
        // Only the units are in an account that it can see.
        [] => ownOf(side),
        final money => money,
      },
    });
    return hasSign ? totals : totals.map((unit, total) => MapEntry(unit, total.abs()));
  }();

  /// What it counts for in a total, as in the list on screen: moving money between own accounts is
  /// nothing but its costs. In one [account] it comes in and goes out like anything else.
  List<Put> countedIn(Set<String>? account) {
    if (account != null) {
      final inIt = sides.where((side) => isIn(side, account)).toList();
      final isOneSide = inIt.length == 1 && side.partner != null && !inIt.single.isTrade;
      if (isOneSide || !isTransfer && side.ownAccounts.length > 1) {
        return [
          for (final put in ownOf(inIt.first))
            if (account.any((account) => isWithin(put.account, account))) put,
        ];
      }
    }
    return hasSign ? own : [for (final put in purposes) put.turned];
  }

  bool isIn(Side side, Set<String> account) =>
      ownOf(side).any((put) => account.any((account) => isWithin(put.account, account)));

  /// What a person sees it called. Empty if nothing is known about it, or if that [isTitleKept].
  late final String title = isCut && isTransfer
      // The bank writes there who the other side is.
      ? 'Transfer'
      : isTitleKept
      ? ''
      : _title;
  late final String _title = _sight.titleOf(entry);

  /// Whether the title isn't told, because it may name an account that the agent can't see. What a person
  /// wrote about something that is also in such an account isn't told at all, but for who was paid.
  late final bool isTitleKept =
      !(isCut && isTransfer) &&
      _title.isNotEmpty &&
      (_isKept(_title) || isCut && onOneLine(entry.payee ?? '').isEmpty);

  bool _isKept(String text) => _sight.namesHidden(text) && !_itsOwn.contains(text);

  /// Who was paid, if an agent wrote that, also if a bank's row stands for it now.
  late final Set<String> _itsOwn = {
    for (final id in [
      ...ids,
      for (final match in _sight.ledger.typedMatches)
        if (ids.contains(match.row)) match.typed,
    ])
      if (_sight.ledger.entry(id) case Transaction(:final payee?)
          when _sight.isPayeeByAgent(id, payee))
        onOneLine(payee),
  };

  /// Whether a bank wrote what the entry says.
  late final bool isFromBank = sides.any((side) => _byBank(_sight.app).contains(side.entry.id));

  /// What a person wrote about it besides its [title].
  late final String? note = switch (onOneLine(entry.narration ?? '')) {
    _ when isCut || isFromBank => null,
    final text when text.isEmpty || text == _title || _isKept(text) => null,
    final text => text,
  };

  late final List<String> tags = [
    if (!isCut)
      for (final tag in entry.head.tags)
        if (!_isKept(tag)) tag,
  ];

  /// The names of those accounts that the agent can see, and [anotherAccount] for the others.
  Set<String> _where(Iterable<Put> puts) => {
    for (final put in puts)
      _sight.hasAccount(put.account) ? _sight.names.of(put.account) : anotherAccount,
  };

  /// The accounts that money left and arrived in.
  (String from, String to) get _ends {
    String names(Iterable<Put> puts) => switch (_where(puts)) {
      final names when names.isEmpty => anotherAccount,
      final names => names.join(', '),
    };
    if (side.partner != null) {
      final other = partner?.own ?? const <Put>[];
      final (from, to) = side.isFrom ? (side.own, other) : (other, side.own);
      return (names(from), names(to));
    }
    return (
      names(side.own.where((put) => put.number.isNegative)),
      names(side.own.where((put) => put.number.sign > 0)),
    );
  }

  /// What the app is sure it was for, though nobody has said so. Null if that isn't so.
  String? get proposed {
    if (!isUnsorted || isTransfer || isTrade || side.partner != null) return null;
    return switch (side.purposes) {
      [final only] => _sight.proposedFor(entry, only.account),
      _ => null,
    };
  }

  /// All that the agent can look for, and nothing that it doesn't also get to see. The bank's own words
  /// are only in it [withFiles].
  Searchable searchable({required bool withFiles}) => (
    text: [
      title,
      ?note,
      ...tags,
      for (final side in sides)
        for (final text in [
          if (withFiles || !isFromBank) ...[side.entry.payee, side.entry.narration],
        ].nonNulls)
          if (!isCut && !_isKept(onOneLine(text))) text,
      if (isTransfer) 'Transfer',
      if (isTrade) dealtIn(entry),
      for (final put in [...purposes, ...own]) _sight.names.of(put.account),
    ].map(plain).join('\n').toLowerCase(),
    amounts: {
      for (final put in [...own, ...purposes])
        if (put.number.abs() case final number)
          '${number.scale < 2 ? number.withScale(2) : number}',
    },
    numbers: {
      for (final put in [...own, ...purposes]) put.number.abs(),
    },
    days: {for (final side in sides) side.entry.day},
  );

  /// A row of a list, with the id and the day of one side [of] it. With [part], also what of it is for
  /// the category that was asked for. [suggested] is the category that the agent itself suggested before.
  Map<String, Object?> toJson({Side? of, List<Put>? part, String? suggested}) {
    final shown = (of ?? side).entry;
    final now = _sight.now, names = _sight.names, all = amountsJson(now, amounts);
    final (from, to) = isTransfer ? _ends : ('', '');
    final categories = {
      for (final put in purposes) names.of(put.account),
      for (final put in side.onItsWay)
        if (!isTransfer && !isTrade)
          _sight.isAll && side.unitsPaidIn(_sight.ledger) != null
              ? 'For an investment'
              : names.of(put.account),
    };
    return {
      'id': shown.id,
      'day': shown.day.iso,
      if (title.isNotEmpty) 'title': title,
      if (isTitleKept) 'no_title': 'It may name an account that you can’t see.',
      if (all.length == 1) ...all.single else 'amounts': all,
      'kind': isTransfer
          ? 'transfer'
          : isTrade
          ? 'investment'
          : amounts.values.any((amount) => amount.sign > 0)
          ? 'in'
          : 'out',
      if (isTransfer) ...{'from': from, 'to': to},
      if (isTrade) ...{
        'what': dealtIn(entry),
        'units': [
          for (final Posting(:account, :number, :currency, :isUnits) in entry.postings)
            if (isUnits && number != null && currency != null && _sight.hasAccount(account))
              amountJson(now, number, currency),
        ],
      },
      if (!isTransfer)
        if (_where(sides.expand((side) => side.own)) case final where when where.isNotEmpty)
          'account': where.join(', '),
      if (categories.length == 1) 'category': categories.single,
      if (categories.length > 1) 'categories': [...categories],
      if (part != null)
        'for_this_category': amountsJson(now, totalsOf([for (final put in part) put.turned])),
      if (isUnsorted) 'unsorted': true,
      if (isUnsorted) 'you_suggested': ?suggested,
      if (proposed case final category?) 'proposed': names.of(category),
    };
  }
}

final _fromBanks = Expando<Set<String>>();
Set<String> _byBank(LedgerNow now) => _fromBanks[now] ??= {
  for (final rows in HeldFiles.of(now).rows.values)
    for (final (:evidence, :record) in rows)
      if (record != null) ?entryIn(evidence.fields),
};
