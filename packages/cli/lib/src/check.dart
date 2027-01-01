import 'package:ledger/ledger.dart';

import 'command.dart';
import 'gaps.dart';

class CheckCommand extends LedgerCommand {
  CheckCommand(super.out);
  @override
  String get name => 'check';
  @override
  String get description => 'Look for transactions that don’t balance and other problems.';
  @override
  bool get takesArguments => false;

  @override
  int act(Ledger ledger, List<String> rest) {
    final found = [
      ...describeGaps(ledger.book),
      for (final problem in ledger.book.problems)
        if (problem.code != BookProblem.balanceWrong) '$problem',
      for (final problem in ledger.fileProblems) '$problem',
    ];
    if (found.isEmpty) {
      out.writeln('No problems in ${count(ledger.entries.length, 'entry', 'entries')}.');
      return 0;
    }
    out.writeln('${count(found.length, 'problem')}:');
    list(found);
    return 1;
  }
}
