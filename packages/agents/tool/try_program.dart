import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../test/fake_app.dart';

/// Starts a built `pursefolk-mcp` as an AI app does, with a stand-in for Pursefolk, and asks it something:
///
///     dart run tool/try_program.dart <program and what else to start it with>
///
/// Nothing that it asks for is real, and it touches no ledger.
Future<void> main(List<String> command) async {
  if (command.isEmpty) {
    stderr.writeln('Which program?');
    exit(64);
  }
  final app = await FakeApp.start();
  final process = await Process.start(
    command.first,
    command.sublist(1),
    environment: {'PURSEFOLK_CONNECTION': app.code.text},
  );
  // It may be gone before it has read them.
  process.stdin.done.ignore();
  for (final (id, method, params) in [
    (1, 'initialize', {'protocolVersion': '2025-11-25'}),
    (2, 'tools/call', {'name': 'get_net_worth'}),
  ]) {
    process.stdin.writeln(
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}),
    );
  }
  final errors = process.stderr.transform(utf8.decoder).join();
  final lines = <String>[];
  final answered = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .take(2)
      .forEach(lines.add);
  await answered.timeout(const Duration(seconds: 20), onTimeout: () {});
  final isAnswered = lines.length == 2 && app.asked.length == 1 && lines.last.contains('12.50');
  if (isAnswered) {
    unawaited(process.stdin.close().then((_) {}, onError: (_) {}));
  } else {
    process.kill();
  }
  final code = await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -9;
    },
  );
  if (isAnswered && code == 0) {
    print('It started, reached the stand-in and answered.');
    exit(0);
  }
  print(
    'It ${isAnswered ? 'answered, but didn’t end by itself' : 'didn’t answer'}: exit code $code.',
  );
  if (lines.isNotEmpty) print('It said: ${lines.join('\n')}');
  final said = await errors.timeout(const Duration(seconds: 1), onTimeout: () => '');
  if (said.isNotEmpty) print('Its errors: $said');
  exit(1);
}
