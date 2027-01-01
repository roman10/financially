import 'package:ledger/ledger.dart';

import 'command.dart';

class LogCommand extends LedgerCommand {
  LogCommand(super.out) {
    argParser.addOption('number', abbr: 'n', defaultsTo: '20', help: 'How many to show.');
  }
  @override
  String get name => 'log';
  @override
  String get description => 'Changes, newest first.';
  @override
  bool get takesArguments => false;

  @override
  int act(Ledger ledger, List<String> rest) {
    final limit = int.tryParse(argResults!.option('number')!);
    if (limit == null || limit < 1) usageException('-n needs a whole number above zero.');
    table([
      for (final b in ledger.changes.log(limit: limit))
        [b.id, if (b.agent case final agent?) '${b.label}, by $agent' else b.label],
    ]);
    return 0;
  }
}

class UndoCommand extends LedgerCommand {
  UndoCommand(super.out);
  @override
  String get name => 'undo';
  @override
  String get description =>
      'Take back a change: the one named, or the latest that hasn’t been taken back. '
      'Undoing an undo brings the change back.';
  @override
  String get invocation => 'fin undo [id]';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length > 1) usageException('Name one change at a time.');
    final log = ledger.changes.log();
    final target = rest.isEmpty ? _latest(log) : log.where((b) => b.id == rest.first).firstOrNull;
    if (target == null) {
      throw Stop(rest.isEmpty ? 'Nothing to undo.' : 'No change has the id ${rest.first}.');
    }
    if (target.actor == Actor.app) {
      throw Stop(
        'The app worked out “${target.label}” from the bank files that are here, so there is '
        'nothing to take back. Undo the import instead.',
      );
    }
    final result = ledger.undo(target.id);
    ledger.settle();
    if (result.batch == null) {
      out.writeln('Nothing left to take back from “${target.label}”.');
    } else {
      out.writeln('Took back “${target.label}”.');
    }
    if (result.skipped.isNotEmpty) {
      final items = {for (final (kind, id, _) in result.skipped) (kind, id)}.length;
      out.writeln('Left ${count(items, 'item')} alone, changed again since.');
    }
    return 0;
  }

  /// The newest change by a person that is still in effect. Reading [log] from the newest back, an
  /// undo that was itself undone is passed over, so what it took back counts again.
  static Batch? _latest(List<Batch> log) {
    final undone = <String>{};
    for (final batch in log) {
      if (undone.contains(batch.id) || batch.actor != Actor.person) continue;
      if (batch.undoes == null) return batch;
      undone.add(batch.undoes!);
    }
    return null;
  }
}
