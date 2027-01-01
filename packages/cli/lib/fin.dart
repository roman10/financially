import 'dart:io';

import 'package:args/command_runner.dart';

import 'src/accounts.dart';
import 'src/add.dart';
import 'src/answers.dart';
import 'src/balances.dart';
import 'src/check.dart';
import 'src/command.dart';
import 'src/export.dart';
import 'src/formats.dart';
import 'src/history.dart';
import 'src/import.dart';
import 'src/investment_events.dart';
import 'src/investments.dart';
import 'src/price.dart';
import 'src/review.dart';
import 'src/sample.dart';
import 'src/show.dart';

/// Runs one command and returns the exit code: 0 fine, 1 problems found, 2 couldn't run.
///
/// [environment] is that of the process if it's left out.
Future<int> runFin(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
}) async {
  final o = out ?? stdout, e = err ?? stderr;
  final {'FIN_LEDGER': ledger, 'FIN_FORMATS': formats} = {
    'FIN_LEDGER': null,
    'FIN_FORMATS': null,
    ...environment ?? Platform.environment,
  };
  final runner = CommandRunner<int>('fin', 'Your ledger, from the command line.')
    ..argParser.addOption(
      'ledger',
      abbr: 'l',
      help: 'The ledger file.',
      defaultsTo: ledger ?? 'ledger.fin',
    )
    ..addCommand(ImportCommand(o, formats))
    ..addCommand(FormatsCommand(o, formats))
    ..addCommand(SampleCommand(o))
    ..addCommand(AccountsCommand(o))
    ..addCommand(SetBalanceCommand(o))
    ..addCommand(ReviewCommand(o))
    ..addCommand(CategoryCommand(o))
    ..addCommand(AcceptCommand(o))
    ..addCommand(SameCommand(o))
    ..addCommand(NotSameCommand(o))
    ..addCommand(AddCommand(o))
    ..addCommand(PriceCommand(o))
    ..addCommand(SplitCommand(o))
    ..addCommand(MoveCommand(o))
    ..addCommand(MergerCommand(o))
    ..addCommand(SpinOffCommand(o))
    ..addCommand(RightsCommand(o))
    ..addCommand(ExpireCommand(o))
    ..addCommand(ExportCommand(o))
    ..addCommand(CheckCommand(o))
    ..addCommand(BalancesCommand(o))
    ..addCommand(HoldingsCommand(o))
    ..addCommand(GainsCommand(o))
    ..addCommand(ShowCommand(o))
    ..addCommand(LogCommand(o))
    ..addCommand(UndoCommand(o));
  try {
    return await runner.run(args) ?? 0;
  } on UsageException catch (x) {
    e.writeln(x);
  } on Stop catch (x) {
    e.writeln(x.message);
  } on FileSystemException catch (x) {
    e.writeln('Can’t use ${x.path}: ${x.osError?.message ?? x.message}.');
  } on FormatException catch (x) {
    e.writeln(x.message);
  } on Exception catch (x) {
    // What SQLite says about a file it can't read. Only the first line is meant for people.
    e.writeln('Can’t use the ledger, which may be damaged: ${'$x'.split('\n').first}');
  }
  return 2;
}
