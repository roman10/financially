import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:views/src/review/alike.dart';
import 'package:views/views.dart';

/// Counts what the app settles by itself after a first import, and what it asks:
///
///     dart run tool/count_questions.dart <folder of bank files>
///
/// The files are imported into a ledger in memory that is gone afterwards. Only counts are printed, so
/// that they can be written down. The categories count as nobody having sorted anything yet.
Future<void> main(List<String> args) async {
  if (args.length != 1 || !Directory(args.single).existsSync()) {
    stderr.writeln('Usage: dart run tool/count_questions.dart <folder of bank files>');
    exit(64);
  }
  final paths = [
    for (final file in Directory(args.single).listSync(recursive: true).whereType<File>())
      if (!p.basename(file.path).startsWith('.')) file.path,
  ]..sort();
  final ledger = Ledger.inMemory();
  final now = LedgerNow(ledger);
  final report = await ImportFiles(paths).make(now, (_) {});
  final counts = countsOf(now);
  stdout.writeln(
    [
      ('Files read', report.taken.length),
      ('Files not read, or with a question first', paths.length - report.taken.length),
      ('Transactions', ledger.entries.whereType<Transaction>().length),
      ...counts,
    ].map((line) => '${'${line.$2}'.padLeft(8)}  ${line.$1}').join('\n'),
  );
  ledger.close();
}

/// Each count with what it is of.
List<(String, int)> countsOf(LedgerNow now) {
  final LedgerNow(:ledger) = now;
  final months = monthsToAsk(now), everywhere = askedEverywhere(now);
  int rowsIn(Iterable<Alike> groups) =>
      groups.fold(0, (sum, group) => sum + group.questions.length);
  final pairs = ledger.questions.whereType<WhichEntry>();
  final open = everywhere.alike.where((group) => group.proposed == null);
  return [
    ('Transfers matched without asking', ledger.transfers.length),
    ('Transfers asked about', pairs.where((q) => q.kind == MatchKind.transfer).length),
    ('Transactions with a category that is sure', rowsIn(proposedIn(now).where((g) => g.isSure))),
    ('Transactions with a guessed category', rowsIn(proposedIn(now).where((g) => !g.isSure))),
    ('Transactions with no category proposed', rowsIn(open)),
    ('Months with questions', months.length),
    ('Questions month by month', months.values.fold(0, (sum, toAsk) => sum + toAsk.count)),
    ('Questions with all months at once', everywhere.count),
  ];
}
