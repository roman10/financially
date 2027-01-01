import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;

/// Why a command can't go on, in one plain sentence.
class Stop implements Exception {
  const Stop(this.message);
  final String message;
}

/// `1 file`, `2 files`.
String count(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

Day parseDay(String text) =>
    Day.tryParse(text) ?? (throw Stop('“$text” isn’t a date. Write it like 2026-01-31.'));

Day today() {
  final now = DateTime.now();
  return Day(now.year, now.month, now.day);
}

abstract class FinCommand extends Command<int> {
  FinCommand(this.out);
  final StringSink out;

  /// Each of [lines] a little to the right.
  void list(Iterable<String> lines) {
    for (final line in lines) {
      out.writeln('  $line');
    }
  }

  /// Rows with the columns lined up. Columns in [right] are aligned right.
  void table(List<List<String>> rows, {Set<int> right = const {}}) {
    if (rows.isEmpty) return;
    final widths = [
      for (var c = 0; c < rows.first.length; c++)
        rows.map((r) => r[c].length).reduce((a, b) => a > b ? a : b),
    ];
    for (final row in rows) {
      out.writeln(
        [
          for (var c = 0; c < row.length; c++)
            right.contains(c) ? row[c].padLeft(widths[c]) : row[c].padRight(widths[c]),
        ].join('  ').trimRight(),
      );
    }
  }
}

/// A command that works on the ledger named with `--ledger`.
abstract class LedgerCommand extends FinCommand {
  LedgerCommand(super.out);

  /// Whether to start a new ledger when the file isn't there.
  bool get creates => false;

  int act(Ledger ledger, List<String> rest);

  @override
  Future<int> run() async {
    final path = globalResults!.option('ledger')!;
    if (path.isEmpty || FileSystemEntity.isDirectorySync(path)) {
      throw Stop('“$path” can’t be a ledger. Name a file with -l.');
    }
    if (!creates && !File(path).existsSync()) {
      throw Stop('There is no ledger at $path. Import a file to start one, or name it with -l.');
    }
    if (!Directory(p.dirname(path)).existsSync()) {
      throw Stop('There is no folder at ${p.dirname(path)} to keep a ledger in.');
    }
    final ledger = Ledger.open(path);
    try {
      return act(ledger, argResults!.rest);
    } finally {
      ledger.close();
    }
  }

  void addDayOption() => argParser.addOption(
    'at',
    help: 'Show the end of this day instead of the latest.',
    valueHelp: 'YYYY-MM-DD',
  );

  Day? get day => switch (argResults!.option('at')) {
    null => null,
    final text => parseDay(text),
  };

  void sayHowToUndo(Batch? batch) {
    if (batch != null) out.writeln('To take it back: fin undo ${batch.id}');
  }
}

/// An amount above zero, such as `4.50` or `1,022.50`.
Decimal parseAmount(String text) {
  final number = _amount.hasMatch(text) ? Decimal.parse(text.replaceAll(',', '')) : Decimal.zero;
  if (number.isZero) throw Stop('“$text” isn’t an amount above zero. Write it like 4.50.');
  return number;
}

final _amount = RegExp(r'^(\d{1,3}(,\d{3})+|\d+)(\.\d+)?$');
