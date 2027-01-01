import 'dart:io';

import 'package:importer/importer.dart';
import 'package:path/path.dart' as p;

import 'command.dart';

class SampleCommand extends FinCommand {
  SampleCommand(super.out) {
    argParser.addOption('to', help: 'The file to write. Without it, the sample is shown.');
  }

  @override
  String get name => 'sample';
  @override
  String get description =>
      'Makes a file that is laid out like one from your bank, with everything in it made up. It is '
      'for showing somebody how the file looks, so that they can write a format for it.';
  @override
  String get invocation => 'fin sample <file> [--to <new file>]';

  @override
  int run() {
    if (argResults!.rest case [final path]) return _make(path, argResults!.option('to'));
    usageException('Name one file at a time.');
  }

  int _make(String path, String? to) {
    final sample = scrambled(File(path).readAsBytesSync());
    if (sample == null) {
      throw Stop('“${p.basename(path)}” isn’t a table. Only CSV and Excel files can be made up.');
    }
    if (to == null) {
      out.write(sample);
      return 0;
    }
    // It could be the file itself, or another one from the bank.
    if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound) {
      throw Stop('There is something at $to already.');
    }
    File(to).writeAsStringSync(sample);
    out.writeln(
      'Wrote $to. The names of the columns and words such as “Statement” are still in it. Read it '
      'before you give it to anybody.',
    );
    return 0;
  }
}
