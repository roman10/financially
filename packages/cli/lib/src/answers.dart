import 'package:ledger/ledger.dart';

import 'account_names.dart';
import 'command.dart';
import 'entry_ids.dart';
import 'question_text.dart';
import 'review.dart';

/// Does what the ledger refuses with an [ArgumentError] if a person can't have it.
T orStop<T>(T Function() change) {
  try {
    return change();
  } on ArgumentError catch (e) {
    throw Stop('${e.message}');
  }
}

Set<String> _surelySuggested(Ledger ledger) => {
  for (final question in ledger.questions.whereType<WhatFor>())
    if (isSure(question)) question.about.entry.id!,
};

class CategoryCommand extends LedgerCommand {
  CategoryCommand(super.out);
  @override
  String get name => 'category';
  @override
  String get description =>
      'Say what the money in one or more entries was for. The end of an account’s name is enough, '
      'such as food for Expenses:Food. Another account of yours means that the money moved there or '
      'came from there.';
  @override
  String get invocation => 'fin category <id> [id ...] <what for>';

  static bool _isIncome(Ledger ledger, String id) => switch (ledger.entry(id)) {
    Transaction(isTrade: true) => true,
    _ => ledger.movementOf(id)?.amount.isNegative == false,
  };

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length < 2) {
      throw const Stop('Give one or more ids and then what the money was for, such as food.');
    }
    final ids = EntryIds(ledger).findAll(rest.take(rest.length - 1)), names = AccountNames(ledger);
    final isIncome = ids.every((id) => _isIncome(ledger, id));
    final account = names.category(rest.last, inFull: isIncome ? 'Income:Salary' : 'Expenses:Food');
    final before = _surelySuggested(ledger);
    final batch = orStop(
      () => ledger.categorise({
        for (final id in ids) id: account,
      }, label: 'Put ${count(ids.length, 'entry', 'entries')} in $account'),
    );
    if (batch == null) {
      out.writeln('Already in $account.');
      return 0;
    }
    out.writeln('Put ${count(ids.length, 'entry', 'entries')} in $account.');
    if (names.isNew(account)) out.writeln('$account is new.');
    final others = _surelySuggested(ledger).difference(before).length;
    if (others > 0) {
      out.writeln(
        '${count(others, 'more entry has', 'more entries have')} a sure suggestion now. '
        'See them: fin review --sure',
      );
    }
    sayHowToUndo(batch);
    return 0;
  }
}

class AcceptCommand extends PeriodCommand {
  AcceptCommand(super.out);
  @override
  String get name => 'accept';
  @override
  String get description =>
      'Accept what is suggested for some entries, or every sure suggestion if you name none.';
  @override
  String get invocation => 'fin accept [id ...]';

  @override
  int act(Ledger ledger, List<String> rest) {
    final suggestions = {
      for (final WhatFor(:about, :suggestion)
          in (rest.isEmpty ? questionsIn(ledger) : ledger.questions).whereType<WhatFor>())
        about.entry.id!: ?suggestion,
    };
    final names = EntryIds(ledger);
    final chosen = rest.isEmpty
        ? [
            for (final MapEntry(key: id, value: suggestion) in suggestions.entries)
              if (suggestion.isSure) id,
          ]
        : names.findAll(rest);
    if (chosen.isEmpty) {
      out.writeln('There is no sure suggestion to accept.');
      return 0;
    }
    final accounts = {
      for (final id in chosen)
        id:
            suggestions[id]?.account ??
            (throw Stop(
              'Nothing is suggested for ${names.ending(id)}. '
              'Say what it was for: fin category ${names.ending(id)} <what for>',
            )),
    };
    final batch = orStop(
      () => ledger.categorise(accounts, label: 'Accepted ${count(chosen.length, 'suggestion')}'),
    );
    final counts = <String, int>{};
    for (final account in accounts.values) {
      counts[account] = (counts[account] ?? 0) + 1;
    }
    out.writeln('Accepted ${count(chosen.length, 'suggestion')}:');
    list([for (final account in counts.keys.toList()..sort()) '${counts[account]}  $account']);
    sayHowToUndo(batch);
    return 0;
  }
}

class SameCommand extends LedgerCommand {
  SameCommand(super.out);
  @override
  String get name => 'same';
  @override
  String get description =>
      'Say that two entries are about the same money: it moved from one of your accounts to the '
      'other, it was changed into another currency, or you entered what the bank shows too.';
  @override
  String get invocation => 'fin same <id> <id>';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length != 2) throw const Stop('Give the ids of two entries.');
    final ids = EntryIds(ledger), a = ids.find(rest.first), b = ids.find(rest.last);
    final batch = orStop(() => ledger.sayTheSame(a, b));
    if (batch == null) {
      out.writeln('That was said already.');
      return 0;
    }
    final transfer = ledger.transfers.where((t) => {t.from, t.to}.containsAll([a, b])).firstOrNull;
    if (transfer != null) {
      final from = ledger.movementOf(transfer.from)!, to = ledger.movementOf(transfer.to)!;
      final sent = '${from.amount.abs()} ${from.currency}';
      out.writeln(
        from.currency == to.currency
            ? '$sent moved from ${from.account} to ${to.account}.'
            : '$sent from ${from.account} became ${to.amount} ${to.currency} in ${to.account}.',
      );
      final fee = ledger.questions
          .whereType<WhatFor>()
          .where((q) => {transfer.from, transfer.to}.contains(q.about.entry.id))
          .firstOrNull;
      if (fee case WhatFor(about: Movement(:final entry, :final amount, :final currency))) {
        out.writeln(
          '${amount.abs()} $currency ${isOut(fee.about) ? 'less' : 'more'} arrived. '
          'What was that for? fin category ${ids.ending(entry.id!)} <what for>',
        );
      }
    } else {
      out.writeln('What you entered and what the bank shows count as one now.');
    }
    sayHowToUndo(batch);
    return 0;
  }
}

class NotSameCommand extends LedgerCommand {
  NotSameCommand(super.out);
  @override
  String get name => 'not-same';
  @override
  String get description =>
      'Say that an entry isn’t about the same money as the others you name. This also takes back a '
      'match.';
  @override
  String get invocation => 'fin not-same <id> <id> [id ...]';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length < 2) throw const Stop('Give the ids of at least two entries.');
    final [id, ...others] = EntryIds(ledger).findAll(rest);
    if (others.isEmpty) throw const Stop('These are one entry.');
    final batch = orStop(() => ledger.sayNotTheSame(id, others)), about = ledger.movementOf(id);
    out.writeln(switch (batch) {
      null => 'That was said already.',
      // An investment, for example, has no money to describe.
      _ => about == null ? 'Kept apart.' : 'Kept apart: ${describe(about)}',
    });
    sayHowToUndo(batch);
    return 0;
  }
}
