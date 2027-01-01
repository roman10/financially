import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:views/demo.dart';

/// Makes a ledger about an invented person, to try the app by hand:
///
///     dart run tool/make_demo.dart <new folder> [months]
///
/// The folder gets `demo.fin`, the bank files it was made from, and some to import. The last month
/// is the one before today. 300 months give about 14,000 transactions.
void main(List<String> args) {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln('Usage: dart run tool/make_demo.dart <new folder> [months]');
    exit(64);
  }
  final folder = Directory(args.first);
  if (folder.existsSync()) {
    stderr.writeln('${folder.path} is there already, so choose a new folder.');
    exit(64);
  }
  final now = DateTime.now();
  final demo = Demo(
    today: Day(now.year, now.month, now.day),
    months: args.length > 1 ? int.parse(args[1]) : 14,
  );
  for (final (name, files) in [('bank files', demo.files), ('to import', demo.others)]) {
    final to = Directory(p.join(folder.path, name))..createSync(recursive: true);
    for (final file in files) {
      File(p.join(to.path, file.name)).writeAsBytesSync(file.bytes);
    }
  }
  final path = p.join(p.absolute(folder.path), 'demo.fin');
  final ledger = Ledger.open(path);
  demo.fill(ledger);
  ledger.close();
  stdout.writeln(path);
}
