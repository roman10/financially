import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agents/agents.dart';
import 'package:agents/src/program.dart';
import 'package:test/test.dart';

import 'fake_app.dart';

/// Runs the program as AI apps do, compiled as it comes with the app.
void main() {
  late Directory folder;
  late String program;
  setUpAll(() async {
    folder = await Directory.systemTemp.createTemp('pursefolk_mcp');
    program = '${folder.path}/pursefolk-mcp';
    final built = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'exe',
      'bin/pursefolk_mcp.dart',
      '-o',
      program,
    ]);
    expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');
  });
  tearDownAll(() => folder.delete(recursive: true));

  late FakeApp app;
  setUp(() async => app = await FakeApp.start());
  tearDown(() => app.host.close());

  Future<_Program> start([ConnectionCode? code]) async => _Program(
    await Process.start(
      program,
      const [],
      environment: {ConnectionCode.variable: (code ?? app.code).text},
      includeParentEnvironment: false,
    ),
  );

  test('It passes a question on to the app and the answer back', () async {
    app.answer = (_, _) async => (text: '{"where":"Café “Ω”"}', isError: false);
    final running = await start();
    final answer = await running.call('find_transactions', {'search': 'Café'});
    expect(answer['structuredContent'], {'where': 'Café “Ω”'});
    expect(app.asked.single.$3, {'search': 'Café'});
    expect(await running.stop(), 0);
    expect(await running.errors, isEmpty);
  });

  test('It starts without the app, and works as soon as the app is there', () async {
    final port = app.host.port;
    final code = app.code;
    await app.host.close();
    final running = await start(code);
    var answer = await running.call('get_access');
    expect(answer['isError'], isTrue);
    expect('${answer['content']}', contains('Pursefolk isn’t open'));
    app = await FakeApp.start(port: port);
    answer = await running.call('get_access');
    expect(answer['isError'], isFalse);
    app.keys.clear();
    answer = await running.call('get_access');
    expect('${answer['content']}', contains('Pursefolk doesn’t know this app'));
    await running.stop();
  });

  test('What is cancelled before its turn is never asked, and the next one is', () async {
    final first = Completer<AgentReply>();
    app.answer = (tool, _) async =>
        tool == AgentTool.getNetWorth ? await first.future : (text: 'next', isError: false);
    final running = await start();
    running
      ..ask('get_net_worth', id: 'first')
      ..ask('add_entry', id: 'cancelled')
      ..say({
        'jsonrpc': '2.0',
        'method': 'notifications/cancelled',
        'params': {'requestId': 'cancelled'},
      })
      ..ask('get_access', id: 'next');
    while (app.asked.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    first.complete((text: 'first', isError: false));
    expect((await running.next())['id'], 'first');
    expect((await running.next())['id'], 'next');
    expect(
      [for (final (_, tool, _) in app.asked) tool],
      [AgentTool.getNetWorth, AgentTool.getAccess],
    );
    await running.stop();
  });

  test('It ends with its input, also while the app hasn’t answered', () async {
    app.answer = (_, _) => Completer<AgentReply>().future;
    final running = await start();
    running.ask('get_access');
    while (app.asked.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(await running.stop(), 0);
  });

  test('Without a whole code it says so, and doesn’t show it', () async {
    for (final (text, message) in [
      (null, 'There is no connection code.'),
      ('', 'There is no connection code.'),
      (app.code.text.substring(1), 'isn’t whole'),
      ('pf1.0.$agentId.$agentKey', 'isn’t whole'),
    ]) {
      final done = await Process.run(
        program,
        const [],
        environment: {ConnectionCode.variable: ?text},
        includeParentEnvironment: false,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(done.exitCode, 64);
      expect(done.stdout, isEmpty);
      expect(done.stderr, contains(message));
      expect(done.stderr, isNot(contains(agentKey)));
    }
  });

  test('It says its version, and what it is for', () async {
    final version = await Process.run(program, ['--version']);
    expect(version.stdout, 'pursefolk-mcp $programVersion\n');
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $programVersion\n'));
    final help = await Process.run(program, ['--help']);
    expect(help.stdout, contains(ConnectionCode.variable));
    // Somebody could give the code as an argument.
    final wrong = await Process.run(program, [app.code.text]);
    expect(wrong.exitCode, 64);
    expect(wrong.stderr, isNot(contains(agentKey)));
  });
}

class _Program {
  _Program(this._process)
    : _lines = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ),
      errors = _process.stderr.transform(utf8.decoder).join();
  final Process _process;
  final StreamIterator<String> _lines;
  final Future<String> errors;
  int _last = 0;

  void say(Map<String, Object?> message) => _process.stdin.writeln(jsonEncode(message));

  void ask(String tool, {Map<String, Object?> arguments = const {}, Object? id}) => say({
    'jsonrpc': '2.0',
    'id': id ?? ++_last,
    'method': 'tools/call',
    'params': {
      'name': tool,
      'arguments': arguments,
      '_meta': {
        'io.modelcontextprotocol/protocolVersion': '2026-07-28',
        'io.modelcontextprotocol/clientCapabilities': const <String, Object?>{},
      },
    },
  });

  Future<Map<String, Object?>> next() async {
    expect(await _lines.moveNext(), isTrue);
    return jsonDecode(_lines.current) as Map<String, Object?>;
  }

  Future<Map<String, Object?>> call(
    String tool, [
    Map<String, Object?> arguments = const {},
  ]) async {
    ask(tool, arguments: arguments);
    return (await next())['result']! as Map<String, Object?>;
  }

  /// Closes its input, and gives its exit code.
  Future<int> stop() async {
    await _process.stdin.close();
    return _process.exitCode.timeout(const Duration(seconds: 5));
  }
}
