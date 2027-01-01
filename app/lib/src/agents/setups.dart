import 'dart:convert';
import 'dart:io';

import 'package:agents/agents.dart' show ConnectionCode;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// An AI app that can be connected, as far as they are set up differently.
enum AiApp {
  claudeDesktop('Claude Desktop'),
  claudeCode('Claude Code'),
  codex('Codex'),
  lmStudio('LM Studio', runsModels: true),
  jan('Jan', runsModels: true),
  other('Another app');

  const AiApp(this.title, {this.runsModels = false});
  final String title;

  /// Whether it is made to run models on this computer, so that answers can stay here. The person can
  /// still choose a cloud model in it, and Pursefolk can't tell.
  final bool runsModels;

  /// What an agent is called if the person gives it no name.
  String get agentName => this == other ? '' : title;
}

/// Something to copy into the AI app, and what to do with it.
typedef SetupStep = ({String says, String copies});

/// How to let an AI app start the program at [server], which passes its questions on.
class Setup {
  const Setup({required this.name, required this.server, required this.code});

  /// What the AI app calls the program, see `serverName`.
  final String name;
  final String server;
  final ConnectionCode code;

  List<SetupStep> stepsFor(AiApp app) => switch (app) {
    AiApp.claudeDesktop => [
      (
        says:
            'In Claude Desktop, open Settings, then Developer, and choose Edit Config. Put this into '
            'the file claude_desktop_config.json and save it. If “mcpServers” is there already, add '
            'only “$name” to it. Then quit Claude Desktop and open it again.',
        copies: json,
      ),
    ],
    AiApp.claudeCode => [
      (
        says:
            'Run this in a terminal. If it says that $name exists already, run '
            '“claude mcp remove $name” first.',
        copies: _command('claude mcp add $name --scope user --env'),
      ),
    ],
    AiApp.codex => [
      (says: 'Run this in a terminal.', copies: _command('codex mcp add $name --env')),
    ],
    AiApp.lmStudio => [
      (
        says:
            'In LM Studio, open the Program tab in the sidebar on the right, then choose Install and '
            'Edit mcp.json. Put this into the file and save it. If “mcpServers” is there already, add '
            'only “$name” to it.',
        copies: json,
      ),
    ],
    // It has a field for each part.
    AiApp.jan => [
      (
        says:
            'In Jan, open Settings, then MCP Servers, and add a server. Choose STDIO if it asks for '
            'the transport. This is the name.',
        copies: name,
      ),
      (says: 'This is the command. Leave the arguments empty.', copies: server),
      (says: 'Add an environment variable with this name.', copies: ConnectionCode.variable),
      (
        says: 'And this is its value. Save the server, and turn it on if it is off.',
        copies: code.text,
      ),
    ],
    AiApp.other => [
      (says: 'Many apps have a file with MCP servers. Put this into it.', copies: json),
      (says: 'Others ask for each part. This is the command, without arguments.', copies: server),
      (says: 'And this is the variable that the command needs.', copies: _variable),
    ],
  };

  String get _variable => '${ConnectionCode.variable}=${code.text}';

  // Without `args`, some apps don't take it.
  String get json => const JsonEncoder.withIndent('  ').convert({
    'mcpServers': {
      name: {
        'command': server,
        'args': const <String>[],
        'env': {ConnectionCode.variable: code.text},
      },
    },
  });

  /// The `--` ends the variables, or Claude Code would take the command for one more.
  String _command(String start) => '$start $_variable -- ${quoted(server)}';

  /// [path] as a terminal takes it for one word.
  static String quoted(String path) =>
      RegExp(r'^[\w/.,:@%+=-]+$').hasMatch(path) ? path : "'${path.replaceAll("'", r"'\''")}'";
}

/// The program beside the app at [executable] that AI apps start.
String serverPath({String? executable, String link = '/usr/bin/$_program'}) {
  final folder = p.dirname(executable ?? Platform.resolvedExecutable);
  // From `Contents/MacOS`, where only the app itself is.
  if (defaultTargetPlatform == TargetPlatform.macOS) {
    return p.join(p.dirname(folder), 'Helpers', _program);
  }
  final path = p.join(folder, _program);
  try {
    // The package puts it there, and that stays if the package ever moves the rest.
    if (File(link).resolveSymbolicLinksSync() == path) return link;
  } on FileSystemException {
    // There is none, as in a build that nobody installed.
  }
  return path;
}

const _program = 'pursefolk-mcp';
