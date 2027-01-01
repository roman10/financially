import 'package:ledger/ledger.dart';

import '../shared/names.dart';
import '../shared/words.dart';
import '../transactions/detail.dart';
import '../transactions/search.dart';
import '../transactions/sides.dart';
import 'arguments.dart';
import 'bank_files.dart';
import 'given.dart';
import 'refused.dart';
import 'seen.dart';
import 'sight.dart';
import 'suggestions.dart';

/// Those that fit everything asked for, and what they come to. [withFiles] is whether the agent may read
/// what the bank wrote, so that it can also search in that.
Given findTransactions(
  Sight sight,
  Arguments asked, {
  required bool withFiles,
  required String agentId,
}) {
  final from = asked.day('from'), to = asked.day('to');
  if (from != null && to != null && from.compareTo(to) > 0) {
    throw const Refused('“from” has to be before “to”.');
  }
  final least = asked.amount('min_amount'), most = asked.amount('max_amount');
  if (least != null && most != null && least > most) {
    throw const Refused('“min_amount” can’t be above “max_amount”.');
  }
  if (to != null && !sight.hasDay(to)) throw sight.tooEarly;
  final accounts = asked.has('account') ? sight.accountsNamed(asked.text('account') ?? '') : null;
  final categories = asked.has('category')
      ? sight.categoriesNamed(asked.text('category') ?? '')
      : null;
  final search = Search(asked.text('search') ?? '', today: sight.today);
  final isUnsorted = asked.isSet('unsorted');

  final found = <(Side, Seen, List<Put>?)>[], counted = <Put>[];
  for (final (side, seen) in sight.found) {
    // A transfer is one row. In an account it is the side in that, which can have another day.
    final shown = accounts == null
        ? seen.side
        : seen.sides.where((side) => seen.isIn(side, accounts)).firstOrNull;
    if (side != shown) continue;
    if (from != null && side.entry.day.compareTo(from) < 0) continue;
    if (to != null && side.entry.day.compareTo(to) > 0) continue;
    if (!search.isEmpty && !search.finds(seen.searchable(withFiles: withFiles))) continue;
    bool fits(Decimal amount) =>
        (least == null || amount.abs() >= least) && (most == null || amount.abs() <= most);
    if (least != null || most != null) {
      if (!seen.amounts.values.any(fits)) continue;
    }
    List<Put>? part;
    if (categories != null || isUnsorted) {
      part = [
        for (final put in seen.purposes)
          if (categories == null || categories.any((category) => isWithin(put.account, category)))
            if (!isUnsorted || isToReview(put.account)) put,
      ];
      if (part.isEmpty) continue;
    }
    found.add((side, seen, part));
    counted.addAll(part == null ? seen.countedIn(accounts) : [for (final put in part) put.turned]);
  }

  final suggested = suggestedBy(sight, agentId);
  final offset = asked.number('offset'), limit = asked.number('limit');
  final page = found.skip(offset).take(limit).toList(), next = offset + page.length;
  final transfers = found.where((one) => one.$2.isTransfer).length;
  return Given(
    {
      'count': found.length,
      'all_together': {
        'came_in': amountsJson(sight.now, totalsOf(counted.where((put) => put.number.sign > 0))),
        'went_out': amountsJson(
          sight.now,
          totalsOf([
            for (final put in counted)
              if (put.number.isNegative) put.turned,
          ]),
        ),
        if (accounts == null && transfers > 0) 'transfers_not_counted': transfers,
      },
      if (!sight.seesSorted) 'only': 'You can only see what nobody has filed yet.',
      if (offset > 0) 'from': offset + 1,
      'transactions': [
        for (final (side, seen, part) in page)
          // Mostly all of it is for that category, which its amount says already.
          seen.toJson(
            of: side,
            part: part != null && part.length < seen.purposes.length ? part : null,
            suggested: suggested[seen.id],
          ),
      ],
      if (next < found.length) 'next': 'There are more. Ask the same with offset $next.',
      if (sight.first case final first?)
        if (from == null || from.compareTo(first) < 0) 'since': first.iso,
    },
    '${_counted(page.length)}: days, payees and amounts'
    '${page.length < found.length ? ', of ${found.length} that fit' : ''}',
    entryIds: [for (final (_, seen, _) in page) ...seen.ids],
  );
}

String _counted(int count) => count == 0 ? 'No transactions' : counted(count, 'transaction');

/// The one with that id. Throws a [Refused] that is the same whether the agent can't see it or it isn't
/// there.
Seen seenWith(Sight sight, String? id) => switch (id == null ? null : sight[id]) {
  null => throw const Refused(
    'There is no transaction with that id that it can see.',
    tell: 'There is no transaction with that id that you can see. find_transactions has the ids.',
  ),
  final seen => seen,
};

/// What the app lets a person change about it. Null if nothing, or if that would do something to an
/// account that the agent can't see.
Filed? filedOf(Sight sight, Seen seen) => _detailOf(sight, seen)?.filed;

/// The same with the name of the agent that filed it, if one did and no person has changed it since.
(Filed, {String? by})? filedByOf(Sight sight, Seen seen) => switch (_detailOf(sight, seen)) {
  final detail? => (detail.filed!, by: detail.byAgent?.agent),
  null => null,
};

TransactionDetail? _detailOf(Sight sight, Seen seen) {
  if (seen.isCut) return null;
  final detail = TransactionDetailQuery(seen.id, today: sight.today).answer(sight.app);
  final filed = detail?.filed;
  return filed != null && seen.ids.contains(filed.entryId) && filed.categories.isNotEmpty
      ? detail
      : null;
}

/// What an agent suggested for transactions that aren't sorted yet, by the id of the transaction. It never
/// hears what another one did.
Map<String, String> suggestedBy(Sight sight, String agentId) => {
  for (final MapEntry(key: id, value: suggested) in Suggested.of(sight.app).entries)
    if (suggested.agentId == agentId) id: sight.names.of(suggested.account),
};

Given oneTransaction(
  Sight sight,
  Arguments asked, {
  required bool withFiles,
  required String agentId,
}) {
  final Sight(:now, :names) = sight;
  final seen = seenWith(sight, asked.text('id'));
  final other = seen.partner;
  return Given(
    {
      ...seen.toJson(suggested: suggestedBy(sight, agentId)[seen.id]),
      if (other != null) 'other_side': {'id': other.entry.id, 'day': other.entry.day.iso},
      'accounts': [
        for (final (:account, :currency, :number) in seen.own)
          {'account': names.of(account), ...amountJson(now, number, currency)},
      ],
      if (seen.purposes.isNotEmpty)
        'for': [
          for (final put in seen.purposes)
            {
              'category': names.of(put.account),
              ...amountJson(now, put.turned.number, put.currency),
            },
        ],
      'note': ?seen.note,
      if (seen.tags.isNotEmpty) 'tags': seen.tags,
      'can_be_filed': filedOf(sight, seen) != null,
      if (withFiles) 'in_files': sourcesOf(sight, seen),
      if (!withFiles && seen.isFromBank)
        'notes': ['Its row in the bank’s file is only for those that may see “Bank files”.'],
    },
    'One transaction: its day, payee, amount and what it was for'
    '${withFiles ? ', and its rows in bank files' : ''}',
    entryIds: seen.ids,
  );
}
