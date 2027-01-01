import 'dart:convert';
import 'dart:io';

import 'package:agents/src/program.dart';

Future<void> main(List<String> args) async {
  final code = await runMcpServer(
    args,
    environment: Platform.environment,
    input: stdin,
    output: stdout..encoding = utf8,
    errors: stderr..encoding = utf8,
  );
  // Not all of it if nobody reads it any more.
  await Future.wait([stdout.flush(), stderr.flush()]).then((_) {}, onError: (_) {});
  // Something could still be waiting for the app.
  exit(code);
}
