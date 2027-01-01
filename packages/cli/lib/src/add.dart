import 'package:ledger/ledger.dart';

import 'account_names.dart';
import 'answers.dart';
import 'command.dart';
import 'entry_ids.dart';
import 'question_text.dart';

class AddCommand extends LedgerCommand {
  AddCommand(super.out) {
    argParser
      ..addOption('from', help: 'The account that the money left.', valueHelp: 'account')
      ..addOption('to', help: 'The account that the money went to.', valueHelp: 'account')
      ..addOption('for', help: 'What it was for, such as food.', valueHelp: 'category')
      ..addOption('on', help: 'The day. Today if you leave it out.', valueHelp: 'YYYY-MM-DD');
  }
  @override
  String get name => 'add';
  @override
  String get description =>
      'Enter something yourself, such as a payment in cash. If the bank shows it later, it counts '
      'once.';
  @override
  String get invocation => 'fin add <amount> [currency] [words] --from <account> --for <category>';

  static final _currency = RegExp(r'^[A-Z]{3}$');

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.isEmpty) {
      throw const Stop('Start with the amount, such as: fin add 4.50 lunch --from cash --for food');
    }
    final amount = parseAmount(rest.first);
    final names = AccountNames(ledger);
    final (from, to) = _accounts(names);
    final own = [if (argResults!.wasParsed('from')) from, if (argResults!.wasParsed('to')) to];
    final written = rest.length > 1 && _currency.hasMatch(rest[1]) ? rest[1] : null;
    final currency = _currencyOf(ledger, own, written);
    final words = rest.skip(written == null ? 1 : 2).join(' ').trim();
    final day = switch (argResults!.option('on')) {
      null => today(),
      final text => parseDay(text),
    };
    final text = words.isEmpty ? from : words;

    final entry = Transaction(
      Head(day),
      narration: words,
      postings: [
        Posting(from, number: -amount, currency: currency),
        Posting(to, number: amount, currency: currency),
      ],
    );
    final batch = orStop(() => ledger.enter('Entered $text', entry));
    out.writeln('Entered: ${day.iso}  $amount $currency from $from to $to  $words'.trimRight());
    for (final account in [from, to]) {
      if (names.isNew(account)) out.writeln('$account is new.');
    }
    _sayWhatFits(ledger, batch.changes.firstWhere((c) => c.patch['type'] == 'transaction').id);
    sayHowToUndo(batch);
    return 0;
  }

  /// Which account the money left, and which it went to. One of them can be a category.
  (String from, String to) _accounts(AccountNames names) {
    final options = argResults!;
    String? own(String option) => switch (options.option(option)) {
      null => null,
      final text => names.own(text),
    };
    String category(String inFull) => names.category(options.option('for')!, inFull: inFull);
    final from = own('from'), to = own('to'), hasCategory = options.wasParsed('for');
    return switch ((from, to)) {
      (final from?, final to?) when hasCategory => throw Stop(
        'Money that went from $from to $to is still yours, so leave out --for.',
      ),
      (final from?, final to?) when from == to => throw const Stop(
        'The money left the account that it went to, so change one of them.',
      ),
      (final from?, final to?) => (from, to),
      (final from?, null) when hasCategory => (from, category('Expenses:Food')),
      (null, final to?) when hasCategory => (category('Income:Salary'), to),
      (null, null) => throw const Stop(
        'Say which account the money left with --from, or which it went to with --to.',
      ),
      (_, _) => throw Stop(
        'Say what it was for with --for, or name your other account with '
        '${from == null ? '--from' : '--to'}.',
      ),
    };
  }

  /// The currency that was [written], or else the only one that the accounts are in.
  String _currencyOf(Ledger ledger, List<String> own, String? written) {
    var possible = written == null ? null : {written};
    for (final account in own) {
      final held = {
        for (final state in ledger.bankAccounts)
          if (state.name == account) state.currency,
      };
      if (held.isEmpty) continue;
      if (written != null && !held.contains(written)) {
        throw Stop(
          '$account is in ${held.join(' and ')}, so give the amount that the bank will show.',
        );
      }
      possible = possible == null ? held : possible.intersection(held);
      if (possible.isEmpty) {
        throw const Stop(
          'These accounts are in different currencies, and that can’t be entered yet.',
        );
      }
    }
    if (possible == null) {
      final balances = ledger.book.balances();
      possible = {for (final account in own) ...?balances[account]?.keys};
    }
    return possible.length == 1
        ? possible.single
        : throw const Stop('Add the currency after the amount, such as: fin add 4.50 SGD');
  }

  void _sayWhatFits(Ledger ledger, String id) {
    for (final TypedMatch(:row, :typed) in ledger.typedMatches) {
      if (typed != id) continue;
      out.writeln('The bank shows it too, on ${ledger.entry(row)!.day.iso}, so it counts once.');
    }
    for (final question in ledger.questions.whereType<WhichEntry>()) {
      if (![question.about, ...question.candidates].any((m) => m.entry.id == id)) continue;
      out.writeln('\nThe bank may show it already:');
      askWhich(question, EntryIds(ledger)).forEach(out.writeln);
      out.writeln();
    }
  }
}
