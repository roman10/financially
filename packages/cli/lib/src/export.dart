import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import 'command.dart';

class ExportCommand extends LedgerCommand {
  ExportCommand(super.out) {
    argParser
      ..addOption('output', abbr: 'o', help: 'Write to this file instead of the screen.')
      ..addFlag(
        'ids',
        defaultsTo: true,
        help: 'Include each entry’s fin-id, so edits can be imported back.',
      );
  }
  @override
  String get name => 'export';
  @override
  String get description => 'Write the ledger as Beancount.';
  @override
  bool get takesArguments => false;

  @override
  int act(Ledger ledger, List<String> rest) {
    final text = ledger.exportBeancount(
      ids: argResults!.flag('ids'),
      also: FetchedPrices(ledger.local).entriesFor(Assets.of(ledger.entries)),
    );
    if (argResults!.option('output') case final path?) {
      if (_isSameFile(path, globalResults!.option('ledger')!)) {
        throw Stop('$path is the ledger itself. Give the export another name.');
      }
      File(path).writeAsStringSync(text);
      out.writeln('Wrote ${count(ledger.entries.length, 'entry', 'entries')} to $path.');
    } else {
      out.write(text);
    }
    return 0;
  }
}

bool _isSameFile(String x, String y) {
  if (!File(x).existsSync()) return false;
  final [a, b] = [
    for (final path in [x, y]) File(path).resolveSymbolicLinksSync(),
  ];
  return FileSystemEntity.identicalSync(a, b);
}
