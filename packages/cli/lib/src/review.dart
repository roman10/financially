import 'package:ledger/ledger.dart';

import 'command.dart';
import 'entry_ids.dart';
import 'question_text.dart';

/// A command that can be about one month or year only.
abstract class PeriodCommand extends LedgerCommand {
  PeriodCommand(super.out) {
    argParser.addOption(
      'in',
      help: 'Only what happened in this month or year.',
      valueHelp: 'YYYY-MM or YYYY',
    );
  }

  /// Null for any time.
  late final String? period = switch (argResults!.option('in')) {
    null => null,
    final text => parsePeriod(text),
  };
  String get _suffix => period == null ? '' : ' --in $period';

  bool isInPeriod(Movement movement) => movement.entry.day.startsWith(period ?? '');

  /// A question about a match counts for the days of all its entries, because none of them is in
  /// another question.
  List<Question> questionsIn(Ledger ledger) => [
    for (final question in ledger.questions)
      if (switch (question) {
        WhichEntry(:final about, :final candidates) => [about, ...candidates].any(isInPeriod),
        WhatFor(:final about) => isInPeriod(about),
      })
        question,
  ];
}

bool isSure(WhatFor question) => question.suggestion?.isSure ?? false;

class ReviewCommand extends PeriodCommand {
  ReviewCommand(super.out) {
    argParser
      ..addFlag('sure', negatable: false, help: 'Show the sure suggestions, to check them.')
      ..addFlag(
        'matched',
        negatable: false,
        help: 'Show what was matched automatically, to check it.',
      )
      ..addOption('number', abbr: 'n', help: 'How many to show.', valueHelp: '10')
      ..addOption('page', defaultsTo: '1', help: 'Which page to show.');
  }
  @override
  String get name => 'review';
  @override
  String get description => 'What only you can tell, with the command for each answer.';
  @override
  bool get takesArguments => false;

  @override
  int act(Ledger ledger, List<String> rest) {
    final ids = EntryIds(ledger), isAboutSure = argResults!.flag('sure');
    if (argResults!.flag('matched')) {
      if (isAboutSure) throw const Stop('Choose one of --sure and --matched.');
      _showMatched(ledger, ids);
      return 0;
    }
    final questions = questionsIn(ledger).reversed;
    final which = questions.whereType<WhichEntry>().toList();
    final all = questions.whereType<WhatFor>();
    final sure = all.where(isSure).toList(), whatFor = all.where((q) => !isSure(q)).toList();
    if (isAboutSure) {
      _showSure(sure, ids);
      return 0;
    }

    final investments = _openInvestments(ledger);
    if (questions.isEmpty) {
      out.writeln(period == null ? 'Nothing to answer.' : 'Nothing to answer in $period.');
    } else {
      final groups = alike(whatFor);
      final transfers = which.where((q) => q.kind == MatchKind.transfer).length;
      final page = _page(
        [
          for (final question in which) askWhich(question, ids),
          for (final group in groups) askWhatFor(group, ids),
        ],
        usual: 10,
        areApart: true,
      );
      list([
        if (transfers > 0) '${count(transfers, 'question')} about money between your accounts',
        if (which.length > transfers)
          '${count(which.length - transfers, 'question')} about what you entered yourself',
        if (whatFor.isNotEmpty)
          '${count(whatFor.length, 'entry', 'entries')} to say what the money was for'
              '${groups.length < whatFor.length ? ', in ${count(groups.length, 'question')}' : ''}',
        if (sure.isNotEmpty)
          '${count(sure.length, 'entry', 'entries')} with a sure suggestion. '
              'See them: fin review --sure$_suffix. Accept them all: fin accept$_suffix',
      ]);
      page.forEach(out.writeln);
    }
    if (investments > 0) {
      out.writeln(
        '\n${count(investments, 'purchase or sale', 'purchases and sales')} of investments '
        '${investments == 1 ? 'doesn’t' : 'don’t'} say which account the money left or came to, '
        'and no file shows it so far. Import the files of that account, or name it with '
        'fin category <id> <account>. If units came from an employer, say so with '
        'fin category <id> $vestedShares',
      );
    }
    return 0;
  }

  int _openInvestments(Ledger ledger) {
    // The bank's row for these may be there.
    final asked = {
      for (final WhichEntry(:about, :candidates) in ledger.questions.whereType<WhichEntry>())
        for (final Movement(:entry) in [about, ...candidates]) entry.id,
    };
    return ledger.entries
        .whereType<Transaction>()
        .where(
          (t) =>
              t.day.startsWith(period ?? '') &&
              t.isTrade &&
              !asked.contains(t.id) &&
              t.postings.any((p) => p.account == expensesToReview || p.account == incomeToReview),
        )
        .length;
  }

  void _showSure(List<WhatFor> sure, EntryIds ids) {
    if (sure.isEmpty) {
      out.writeln('There is no sure suggestion.');
      return;
    }
    _page([
      for (final question in sure)
        [
          '${ids.ending(question.about.entry.id!)}  ${describe(question.about)}',
          '  for ${question.suggestion!.account}, ${basisOf(question)}',
        ],
    ], usual: 20).forEach(out.writeln);
    out.writeln('\nAccept them all: fin accept$_suffix');
    out.writeln('If one is wrong, first say what it was for: fin category <id> <what for>');
  }

  void _showMatched(Ledger ledger, EntryIds ids) {
    final pairs = [
      for (final Transfer(:from, :to, :reason) in ledger.transfers) (from, to, reason, true),
      for (final TypedMatch(:row, :typed, :reason) in ledger.typedMatches)
        (row, typed, reason, false),
    ];
    final shown = <(Day, List<String>)>[];
    for (final (a, b, reason, isTransfer) in pairs) {
      final one = ledger.movementOf(a), other = ledger.movementOf(b);
      if (reason == MatchReason.said || one == null || other == null) continue;
      if (!isInPeriod(one) && !isInPeriod(other)) continue;
      shown.add((
        one.entry.day,
        [
          describe(one, asAtBank: true),
          isTransfer ? describe(other) : '${describe(other)} (what you entered)',
          '  ${_why(reason, isTransfer: isTransfer)} '
              'If not: fin not-same ${ids.ending(a)} ${ids.ending(b)}',
        ],
      ));
    }
    if (shown.isEmpty) {
      out.writeln('Nothing was matched automatically.');
      return;
    }
    shown.sort((a, b) => b.$1.compareTo(a.$1));
    final page = _page([for (final (_, lines) in shown) lines], usual: 10, areApart: true);
    out.writeln('${count(shown.length, 'pair')} matched automatically:');
    page.forEach(out.writeln);
  }

  static String _why(MatchReason reason, {required bool isTransfer}) => switch (reason) {
    MatchReason.number => 'One names the number of the other account.',
    MatchReason.place => 'One names the bank of the other account.',
    MatchReason.reference => 'The bank gave both the same reference.',
    MatchReason.amount => 'One names the amount of the other.',
    MatchReason.written ||
    MatchReason.said when isTransfer => 'You said where the money went, and only this fits.',
    MatchReason.written || MatchReason.said => 'Only this fits what you entered.',
  };

  /// The lines of those [items] that are on the page asked for, and how to see the next.
  List<String> _page(List<Iterable<String>> items, {required int usual, bool areApart = false}) {
    int read(String option, int usual) {
      final text = argResults!.option(option), n = text == null ? usual : int.tryParse(text);
      return n != null && n > 0
          ? n
          : throw Stop('--$option needs a whole number above zero, not “$text”.');
    }

    final number = read('number', usual), page = read('page', 1);
    final pages = items.isEmpty ? 1 : (items.length + number - 1) ~/ number;
    if (page > pages) {
      throw Stop('There ${pages == 1 ? 'is only 1 page' : 'are only $pages pages'}.');
    }
    final options = [
      for (final flag in ['sure', 'matched'])
        if (argResults!.flag(flag)) ' --$flag',
      _suffix,
      if (number != usual) ' -n $number',
      ' --page ${page + 1}',
    ].join();
    return [
      for (final item in items.skip((page - 1) * number).take(number)) ...[
        if (areApart) '',
        ...item,
      ],
      if (page < pages) '\nPage $page of $pages. To see the next: fin review$options',
    ];
  }
}
