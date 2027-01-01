import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'connection.dart';
import 'host.dart';
import 'host_client.dart';
import 'mcp.dart';

/// Of the program. The same as in `pubspec.yaml`.
const programVersion = '0.1.0';

const _help =
    '''
Lets an AI app use the ledger that is open in Pursefolk on this computer.

AI apps start it by themselves, so there is no need to run it. Connect the AI app in Pursefolk, and put
what it shows into the settings of that app. The connection code goes into the variable
${ConnectionCode.variable}, never into an argument, because other people on this computer could see that.

  --version  Says which version this is
  --help     Says this
''';

/// Runs the MCP server until there is no more input, and gives its exit code.
Future<int> runMcpServer(
  List<String> args, {
  required Map<String, String> environment,
  required Stream<List<int>> input,
  required IOSink output,
  required IOSink errors,
}) async {
  switch (args) {
    case []:
      break;
    case ['--version']:
      output.writeln('pursefolk-mcp $programVersion');
      return 0;
    case ['--help'] || ['-h']:
      output.write(_help);
      return 0;
    default:
      // Not what it was, because that could be the code.
      errors.writeln('pursefolk-mcp takes only --version or --help.');
      return _badUsage;
  }
  final text = environment[ConnectionCode.variable] ?? '';
  final code = ConnectionCode.tryParse(text);
  if (code == null) {
    errors.writeln(
      text.isEmpty
          ? 'There is no connection code. Connect this AI app in Pursefolk, and put the code that it '
                'shows into the variable ${ConnectionCode.variable} in the settings of this app.'
          : 'The connection code in ${ConnectionCode.variable} isn’t whole. Copy it from Pursefolk once '
                'more. If it doesn’t show the code any more, connect this AI app again there.',
    );
    return _badUsage;
  }

  // The app answers one after the other, so what is cancelled before its turn is never asked.
  var last = Future<void>.value();
  final server = McpServer(
    version: programVersion,
    send: (message) => output.add(utf8.encode('$message\n')),
    ask: (tool, arguments, cancelled) {
      var isCancelled = false;
      cancelled.whenComplete(() => isCancelled = true);
      final AgentReply nobody = (text: '', isError: true);
      final reply = last.then(
        (_) async =>
            isCancelled ? nobody : await askHost(code, tool, arguments, cancelled: cancelled),
      );
      last = reply.then((_) {}, onError: (_) {});
      return reply;
    },
  );
  // Without anybody who reads the answers there is nothing left to do.
  await Future.any([server.serve(input), output.done.catchError((_) {})]);
  return 0;
}

const _badUsage = 64;
