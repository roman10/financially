import 'dart:io';

import 'package:fin/fin.dart';

Future<void> main(List<String> args) async {
  // Not an error: programs such as `head` stop reading when they have seen enough.
  stdout.done.ignore();
  exitCode = await runFin(args);
}
