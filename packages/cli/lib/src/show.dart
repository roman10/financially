import 'package:ledger/ledger.dart';

import 'command.dart';
import 'entry_ids.dart';

class ShowCommand extends LedgerCommand {
  ShowCommand(super.out);
  @override
  String get name => 'show';
  @override
  String get description => 'One entry, where it came from and how it changed.';
  @override
  String get invocation => 'fin show <id, or words from the payee or description>';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.isEmpty) usageException('Give an id, or words to look for.');
    final words = rest.join(' ');
    final exact = ledger.entry(words);
    // Four letters can also be a word.
    final byEnding = words.length < 4 ? const <String>{} : {...EntryIds(ledger).endingIn(words)};
    final found = exact != null
        ? [exact]
        : [
            for (final id in byEnding) ledger.entry(id)!,
            for (final e in ledger.entries.whereType<Transaction>())
              if (!byEnding.contains(e.id) &&
                  '${e.payee ?? ''} ${e.narration ?? ''}'.toLowerCase().contains(
                    words.toLowerCase(),
                  ))
                e,
          ];
    if (found.isEmpty) throw Stop('Nothing matches “$words”.');
    if (found.length > 1) {
      table([
        for (final e in found.cast<Transaction>())
          [
            e.id!,
            e.day.iso,
            [?e.payee, ?e.narration].where((s) => s.isNotEmpty).join(', '),
          ],
      ]);
      return 0;
    }
    final entry = found.single;
    out.writeln(printEntry(entry, ids: false));
    out.writeln('\nId    ${entry.id}');
    for (final Evidence(:fileName, :place) in ledger.evidenceFor(entry.id!)) {
      final line = place['line'], last = place['endLine'] ?? line;
      out.writeln('From  $fileName, ${line == last ? 'line $line' : 'lines $line to $last'}');
    }
    for (final batch in ledger.changes.history('entry', entry.id!)) {
      out.writeln('Log   ${batch.id}  ${batch.label}');
    }
    return 0;
  }
}
