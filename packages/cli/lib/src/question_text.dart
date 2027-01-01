import 'package:ledger/ledger.dart';

import 'command.dart';
import 'entry_ids.dart';

/// `2026-03-02  4.50 SGD from Assets:Cash  LUNCH`. The words can be the bank's own.
String describe(Movement movement, {bool asAtBank = false}) {
  final Movement(:entry, :amount, :currency, :account, :bankText) = movement;
  return '${entry.day.iso}  ${amount.abs()} $currency ${isOut(movement) ? 'from' : 'to'} $account  '
      '${asAtBank && bankText != null ? _onOneLine(bankText) : wordsOf(movement)}';
}

bool isOut(Movement movement) => movement.amount.isNegative;

final _gap = RegExp(r'[\s\x00-\x1f\x7f-\x9f]+');
String _onOneLine(String text) => text.replaceAll(_gap, ' ').trim();

/// What the entry says, which is what the bank wrote unless a person has changed that.
String wordsOf(Movement movement) {
  final Transaction(:payee, :narration) = movement.entry;
  return [
    for (final text in [?payee, ?narration])
      if (text.trim().isNotEmpty) _onOneLine(text),
  ].join(', ');
}

/// Asks which entry belongs with another, with the command for each answer.
Iterable<String> askWhich(WhichEntry question, EntryIds ids) {
  final WhichEntry(:kind, :about, :candidates) = question;
  String idOf(Movement movement) => ids.ending(movement.entry.id!);
  final one = candidates.length == 1;
  final these = one ? 'this' : 'one of these';
  final isChanged = candidates.every((other) => other.currency != about.currency);
  return [
    describe(about),
    switch (kind) {
      MatchKind.transfer when isChanged =>
        '  Was it changed ${isOut(about) ? 'into' : 'from'} $these?',
      MatchKind.transfer when isOut(about) => '  Did it go ${one ? 'here' : 'to one of these'}?',
      MatchKind.transfer => '  Did it come from ${one ? 'here' : 'one of these'}?',
      MatchKind.typed when about.isAtBank => '  Is it $these, which you entered?',
      MatchKind.typed => '  You entered it. Does the bank show it as $these?',
    },
    for (final other in candidates) ...[
      '    ${describe(other)}',
      '      Yes: fin same ${idOf(about)} ${idOf(other)}',
    ],
    '  No: fin not-same ${[about, ...candidates].map(idOf).join(' ')}',
  ];
}

/// Rows that a person most likely gives one answer for.
typedef Alike = List<WhatFor>;

String _letters(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^\p{L}]+', unicode: true), ' ');

/// Puts questions about rows of one account together if the bank wrote the same for them, apart
/// from numbers, and if the money went the same way. The largest groups are first, and then those
/// with the newest rows.
List<Alike> alike(Iterable<WhatFor> questions) {
  final groups = <Object, Alike>{};
  for (final question in questions) {
    final WhatFor(:about, :suggestion) = question;
    final key = (about.account, isOut(about), _letters(wordsOf(about)), suggestion?.account);
    (groups[key] ??= []).add(question);
  }
  int compare(Alike a, Alike b) {
    final bySize = b.length.compareTo(a.length);
    return bySize != 0 ? bySize : b.first.about.entry.day.compareTo(a.first.about.entry.day);
  }

  return groups.values.toList()..sort(compare);
}

/// How many rows one command answers. Once these are answered, the others like them are suggested.
const _mostAtOnce = 10;

/// Asks what money was for, with the command for each answer. It names the suggested account,
/// because another answer can lead to another suggestion before a person gets to this one.
Iterable<String> askWhatFor(Alike questions, EntryIds ids) {
  final shown = questions.take(_mostAtOnce).toList(), rest = questions.length - shown.length;
  final endings = [for (final question in shown) ids.ending(question.about.entry.id!)].join(' ');
  final one = questions.length == 1;
  final answer = 'fin category $endings';
  return [
    for (final question in shown) describe(question.about),
    if (rest > 0) 'and $rest more like ${shown.length == 1 ? 'it' : 'them'}',
    if (questions.first.suggestion case final suggestion?) ...[
      '  ${one ? 'Was it' : 'Were they'} for ${suggestion.account}, '
          '${basisOf(questions.first)}?',
      '  Yes: $answer ${suggestion.account}',
      '  No: $answer <what for>',
    ] else
      '  What ${one ? 'was it' : 'were they'} for? $answer <what for>',
  ];
}

/// Which earlier choice a suggestion comes from: `like “LUNCH” on 2026-03-02`, or only the day if it
/// was for the same words. A payment for a loan needs none.
String basisOf(WhatFor question) {
  final basedOn = question.suggestion!.basedOn;
  if (basedOn == null) return 'because the bank’s text has its number';
  final Choice(:payee, :text, :day) = basedOn;
  final words = _onOneLine(payee ?? text);
  final isSame = _letters(words) == _letters(wordsOf(question.about));
  return isSame ? 'as on ${day.iso}' : 'like “$words” on ${day.iso}';
}

final _period = RegExp(r'^\d{4}(-\d{2})?$');

/// What the days in a month or a year start with, for `--in`.
String parsePeriod(String text) => _period.hasMatch(text) && Day.tryParse(_firstDay(text)) != null
    ? text
    : throw Stop('“$text” isn’t a month or a year. Write it like 2026-01 or 2026.');

String _firstDay(String period) => period.length == 4 ? '$period-01-01' : '$period-01';
