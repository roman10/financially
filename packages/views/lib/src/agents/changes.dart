import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isCurrency;

import '../entry/entry.dart';
import '../entry/own.dart';
import '../review/seen.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import '../transactions/detail.dart' show Filed;
import '../transactions/filing.dart';
import 'arguments.dart';
import 'connections.dart' show Agent;
import 'given.dart';
import 'refused.dart';
import 'sight.dart';
import 'suggestions.dart';
import 'transactions.dart';

/// Something that an agent wants to change, once it is sure that it may. Nothing is changed before [make].
class Wanted {
  const Wanted(this.make, {this.entryIds = const []});
  final Given Function() make;

  /// Those that are there already.
  final List<String> entryIds;
}

/// What a transaction is about to be filed under, once it is sure that [agent] may do that.
({String entryId, String account, Filed filed}) _checked(
  Sight sight,
  Arguments asked,
  Agent agent,
) {
  final seen = seenWith(sight, asked.text('id'));
  final wanted = sight.categoriesNamed(asked.text('category') ?? '');
  if (seen.isCut) {
    throw const Refused(
      'It is also about an account or a day that it can’t see.',
      tell: 'This is also about an account or a day that you can’t see, so only the person can file it.',
    );
  }
  final found = filedByOf(sight, seen);
  if (found == null) {
    final isSplit = (sight.ledger.partsOf(seen.id)?.length ?? 0) > 1;
    throw Refused(
      seen.isTransfer
          ? 'This moved money between the person’s own accounts, so it has no category.'
          : isSplit
          ? 'This is split over several categories. Only the person can change that, in Pursefolk.'
          : 'This can’t be filed under a single category in Pursefolk.',
    );
  }
  final (filed, :by) = found;
  // What a person sorted stays as it is, and so does what another agent did.
  if (!filed.isUnsorted && by != agent.name) {
    throw const Refused(
      'It is sorted already, and an AI app can only change what it filed itself.',
      tell: 'This is sorted already, so only the person can change it.',
    );
  }
  final fitting = {
    for (final category in filed.categories)
      if (wanted.contains(category.account)) category.account,
  };
  if (fitting.isEmpty) {
    throw Refused(
      filed.isIncome
          ? 'That category doesn’t fit this transaction.'
          : 'That category is for money that came in, and this money went out.',
    );
  }
  if (fitting.length > 1) {
    throw const Refused(
      'Several categories have that name, so the person has to give one of them another name first.',
    );
  }
  return (entryId: filed.entryId, account: fitting.single, filed: filed);
}

/// Suggests what a transaction was for, which files nothing. The suggestion is kept with [Wanted.make].
Wanted suggestCategory(Sight sight, Arguments asked, Agent agent) {
  final (entryId: id, :account, :filed) = _checked(sight, asked, agent);
  if (!filed.isUnsorted) {
    throw const Refused('It is sorted already, so there is nothing to suggest.');
  }
  final name = sight.names.of(account), askedId = asked.text('id');
  return Wanted(entryIds: [id], () {
    keepSuggestion(sight.app, agent, id, account);
    return Given(
      {
        'done': true,
        'id': askedId,
        'suggested': name,
        'notes': ['Nothing is filed yet. The person sees this in Review and decides.'],
      },
      'Suggested $name for ${_called(sight, id)}',
      entryIds: [id],
    );
  });
}

Wanted fileTransaction(Sight sight, Arguments asked, Agent agent) {
  final Sight(:app, :names) = sight;
  // A bank's row can stand for what was asked for. That there is one is for those that may see it, so the
  // answer only has the id that they sent.
  final (entryId: id, :account, :filed) = _checked(sight, asked, agent);
  final askedId = asked.text('id');
  return Wanted(entryIds: [id], () {
    final batchId = FileUnder([id], account).make(app, (_) {}).undo, name = names.of(account);
    return Given(
      {
        'done': batchId != null,
        'id': askedId,
        'category': name,
        'notes': [
          batchId == null
              ? 'It was filed under that already, so nothing changed.'
              : 'The person sees that you did this, and can undo it.',
        ],
      },
      batchId == null
          ? 'Nothing changed, because it was filed under $name already'
          : 'Filed ${_called(sight, id)} under $name, which was ${filed.isUnsorted ? 'not sorted yet' : 'under ${filed.name}'}',
      entryIds: [id],
      batchId: batchId,
    );
  });
}

String _called(Sight sight, String id) => switch (sight.ledger.entry(id)) {
  final Transaction entry when sight.app.titleOf(entry).isNotEmpty =>
    '“${sight.app.titleOf(entry)}”',
  _ => 'a transaction',
};

Wanted addEntry(Sight sight, Arguments asked) {
  final Sight(:app, :now, :names, :today, :ledger, :first) = sight;
  final title = asked.text('title');
  if (title == null || !_letters.hasMatch(title)) {
    throw const Refused('“title” has to have a word in it.');
  }
  final amount = asked.amount('amount')!,
      day = asked.day('day')!,
      isOut = !asked.isSet('is_income');
  if (amount.isZero) throw const Refused('“amount” has to be above zero.');
  if (amount >= _tooMuch) {
    throw const Refused('“amount” can’t have more than 12 digits before the point.');
  }
  if (day.compareTo(today) > 0) throw Refused('That day hasn’t come yet. Today is ${today.iso}.');
  if (!sight.hasDay(day)) throw sight.tooEarly;
  if (day.compareTo(earliestDay) < 0) {
    throw Refused('“day” has to be ${earliestDay.iso} or later.');
  }
  // The bank's row of a few days before would stand for it, and the agent can't see that. Whether its
  // entry is there or not would then tell what is in that row.
  if (first?.addDays(_mostDaysFromRow) case final possible? when day.compareTo(possible) < 0) {
    throw Refused(
      'It can only add something from ${possible.iso} on.',
      tell:
          'You can only add something from ${possible.iso} on, a few days after the first one that you '
          'can see.',
    );
  }

  final own = OwnAccounts.of(now);
  final accounts = [
    for (final account in sight.accountsNamed(asked.text('account') ?? ''))
      if (own.of(account) case final own? when own.hasMoney) own,
  ];
  if (accounts.isEmpty) {
    throw const Refused('That account can’t pay for anything, or it is closed.');
  }
  if (accounts.length > 1) {
    throw const Refused(
      'Several accounts have that name, so the person has to give one of them another name first.',
    );
  }
  final account = accounts.single, held = own.currenciesOf(account), main = now.mainCurrency;
  final currency = switch (asked.text('currency')?.toUpperCase()) {
    null => held.isEmpty || held.contains(main) ? main : held.first,
    final code => code,
  };
  if (held.isEmpty ? !isCurrency(currency) : !held.contains(currency)) {
    throw Refused(
      held.isEmpty
          ? '“currency” has to be the code of one, such as SGD.'
          : 'That account is in ${listed([...held])}, so say how much of that it was.',
    );
  }
  final parts = hasCents(currency) ? 2 : 0;
  if (amount.trimmed.scale > parts) {
    throw Refused(
      parts == 0
          ? '“amount” has to be a whole number.'
          : '“amount” can’t have more than 2 decimals.',
    );
  }
  Purpose? purpose;
  if (asked.has('category')) {
    final wanted = [
      for (final category in sight.categoriesNamed(asked.text('category') ?? ''))
        // Money can also come back for something that it was spent on.
        if (!isOut || names.canBePaid(category)) category,
    ];
    if (wanted.isEmpty) {
      throw const Refused('That category is for money that came in, and this money went out.');
    }
    if (wanted.length > 1) {
      throw const Refused(
        'Several categories have that name, so the person has to give one of them another name first.',
      );
    }
    purpose = Purpose(names.of(wanted.single), account: wanted.single);
  }
  final entry = NewEntry(
    title: title,
    day: day,
    money: Money(amount.scale > parts ? amount.trimmed : amount, currency),
    account: Purpose(account.name, account: account.account),
    purpose: purpose,
    isOut: isOut,
  );
  return Wanted(() {
    final before = ledger.changes.known;
    final batchId = AddEntry(entry).make(app, (_) {}).undo!;
    final batch = ledger.changes.since(before).firstWhere((batch) => batch.id == batchId);
    final id = [
      for (final Change(:kind, :id, :patch) in batch.changes)
        if (kind == 'entry' && patch['type'] == 'transaction') id,
    ].single;
    final match = ledger.typedMatches.where((match) => match.typed == id).firstOrNull;
    return Given(
      {
        'done': true,
        'id': id,
        'notes': [
          // It would tell an agent that can't look for filed transactions that there is one.
          if (match != null && sight.seesSorted) 'A bank file shows it already, so it counts once.',
          if (purpose == null) 'Review will ask the person what it was for.',
          'The person sees that you did this, and can undo it.',
        ],
      },
      'Added ${entry.what}, ${isOut ? 'paid from' : 'received in'} ${account.name}'
      '${purpose == null ? '' : ', under ${purpose.name}'}',
      entryIds: [id],
      batchId: batchId,
    );
  });
}

/// How far a bank's row can be from what somebody typed for it, as the ledger matches them.
const _mostDaysFromRow = 5;

final _tooMuch = Decimal(BigInt.from(1_000_000_000_000));
final _letters = RegExp(r'[\p{L}\p{Nd}]', unicode: true);
