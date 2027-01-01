import 'dart:async';
import 'dart:convert';

import 'package:agents/agents.dart';
import 'package:agents/src/mcp.dart';
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

void main() {
  late StreamController<List<int>> input;
  late List<Object?> sent;
  late List<(AgentTool, _Json)> asked;
  late Future<AgentReply> Function(AgentTool, _Json, Future<void>) answer;
  late Future<void> served;

  setUp(() {
    input = StreamController();
    sent = [];
    asked = [];
    answer = (_, _, _) async => (text: '{"total":"12.50"}', isError: false);
    served = McpServer(
      version: '1.2.3',
      send: (message) {
        expect(message, isNot(contains('\n')));
        sent.add(jsonDecode(message));
      },
      ask: (tool, arguments, cancelled) {
        asked.add((tool, arguments));
        return answer(tool, arguments, cancelled);
      },
    ).serve(input.stream);
  });
  tearDown(() async {
    unawaited(input.close());
    await served;
  });

  Future<void> say(String line) async {
    input.add(utf8.encode('$line\n'));
    await pumpEventQueue();
  }

  /// What comes back for one message.
  Future<_Json> tell(Object? message) async {
    final before = sent.length;
    await say(jsonEncode(message));
    expect(sent, hasLength(before + 1));
    return sent.last! as _Json;
  }

  _Json older(String method, [_Json? params, Object? id = 1]) => {
    'jsonrpc': '2.0',
    'id': id,
    'method': method,
    'params': ?params,
  };
  _Json current(String method, [_Json params = const {}, Object id = 1]) => older(method, {
    ...params,
    '_meta': {
      'io.modelcontextprotocol/protocolVersion': '2026-07-28',
      'io.modelcontextprotocol/clientInfo': {'name': 'invented', 'version': '1'},
      'io.modelcontextprotocol/clientCapabilities': const <String, Object?>{},
    },
  }, id);
  Future<_Json> open([String version = '2025-11-25']) => tell(
    older('initialize', {
      'protocolVersion': version,
      'capabilities': const {},
      'clientInfo': const {'name': 'invented', 'version': '1'},
    }),
  );
  Object? codeOf(_Json answer) => (answer['error']! as _Json)['code'];
  _Json resultOf(_Json answer) => answer['result']! as _Json;

  group('In the current version', () {
    test('server/discover says what it is', () async {
      final answer = await tell(current('server/discover', {}, 'first'));
      expect(answer, {
        'jsonrpc': '2.0',
        'id': 'first',
        'result': {
          'resultType': 'complete',
          'supportedVersions': ['2026-07-28'],
          'capabilities': {'tools': const <String, Object?>{}},
          'instructions': agentInstructions,
          'ttlMs': 3600000,
          'cacheScope': 'public',
          '_meta': {
            'io.modelcontextprotocol/serverInfo': {
              'name': 'pursefolk',
              'title': 'Pursefolk',
              'version': '1.2.3',
            },
          },
        },
      });
    });

    test('tools/list gives all tools, in the same order each time', () async {
      final result = resultOf(await tell(current('tools/list')));
      expect(result['resultType'], 'complete');
      expect(result['ttlMs'], isA<int>());
      expect(result['cacheScope'], 'public');
      final tools = (result['tools']! as List).cast<_Json>();
      expect(
        [for (final tool in tools) tool['name']],
        [for (final tool in AgentTool.values) tool.id],
      );
      for (final tool in tools) {
        expect(tool['name'], matches(RegExp(r'^[a-z_]{1,64}$')));
        expect((tool['inputSchema']! as _Json)['type'], 'object');
        expect(tool['annotations'], {
          'title': tool['title'],
          'readOnlyHint': tool['name'] != 'file_transaction' && tool['name'] != 'add_entry',
          'destructiveHint': false,
          'openWorldHint': false,
        });
      }
    });

    test('tools/call passes on the question and the answer', () async {
      final result = resultOf(
        await tell(
          current('tools/call', {
            'name': 'get_net_worth',
            'arguments': {'month': '2026-11'},
          }),
        ),
      );
      final (tool, arguments) = asked.single;
      expect((tool, arguments['month']), (AgentTool.getNetWorth, '2026-11'));
      expect(result, {
        'resultType': 'complete',
        'content': [
          {'type': 'text', 'text': '{"total":"12.50"}'},
        ],
        'structuredContent': {'total': '12.50'},
        'isError': false,
        '_meta': isNotEmpty,
      });
    });

    test('text that isn’t an object has no structure', () async {
      for (final text in ['Plain', '[1]', '7', '']) {
        answer = (_, _, _) async => (text: text, isError: false);
        final result = resultOf(await tell(current('tools/call', {'name': 'export_ledger'})));
        expect(result.containsKey('structuredContent'), isFalse);
        expect(result['content'], [
          {'type': 'text', 'text': text},
        ]);
      }
    });

    test('what was refused is an answer and not an error of the protocol', () async {
      answer = (_, _, _) async => (text: '{"no":1}', isError: true);
      final result = resultOf(await tell(current('tools/call', {'name': 'list_files'})));
      expect(result['isError'], isTrue);
      expect(result.containsKey('structuredContent'), isFalse);
    });

    test('a version that it doesn’t know is refused with those that it does', () async {
      for (final asked in ['2027-01-01', '2025-11-25', '']) {
        final request = current('tools/list');
        ((request['params']! as _Json)['_meta']!
                as _Json)['io.modelcontextprotocol/protocolVersion'] =
            asked;
        expect((await tell(request))['error'], {
          'code': -32022,
          'message': 'Unsupported protocol version',
          'data': {
            'supported': ['2026-07-28'],
            'requested': asked,
          },
        });
      }
    });

    test('each request has to say what it has to', () async {
      expect(codeOf(await tell(older('tools/list'))), -32602);
      expect(codeOf(await tell(older('server/discover', {'_meta': const {}}))), -32602);
      const key = 'io.modelcontextprotocol/protocolVersion';
      expect(
        codeOf(
          await tell(
            older('tools/list', {
              '_meta': {key: 7},
            }),
          ),
        ),
        -32602,
      );
      expect(
        codeOf(
          await tell(
            older('tools/list', {
              '_meta': {key: '2026-07-28'},
            }),
          ),
        ),
        -32602,
      );
    });

    test('there are no methods of older versions', () async {
      for (final method in ['ping', 'logging/setLevel', 'resources/list', 'subscriptions/listen']) {
        expect(codeOf(await tell(current(method))), -32601, reason: method);
      }
    });

    test('a request counts by itself, also after initialize', () async {
      await open('2024-11-05');
      expect(resultOf(await tell(current('tools/list')))['resultType'], 'complete');
      expect(resultOf(await tell(older('tools/list'))).keys, ['tools']);
    });
  });

  group('In the older versions', () {
    test('initialize agrees on the version that was asked for', () async {
      for (final version in ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05']) {
        final result = resultOf(await open(version));
        expect(result['protocolVersion'], version);
        expect(result['instructions'], agentInstructions);
        expect(result['serverInfo'], containsPair('name', 'pursefolk'));
        expect(result['capabilities'], {'tools': const <String, Object?>{}});
      }
    });

    test('initialize offers the newest of them for any other', () async {
      for (final version in ['2026-07-28', '1.0', '2030-01-01']) {
        expect(resultOf(await open(version))['protocolVersion'], '2025-11-25');
      }
      expect(codeOf(await tell(older('initialize', {}))), -32602);
    });

    test('everything else works after it, and nothing goes back for a notification', () async {
      await open();
      await say('{"jsonrpc":"2.0","method":"notifications/initialized"}');
      expect(sent, hasLength(1));
      expect(resultOf(await tell(older('ping'))), isEmpty);
      expect(resultOf(await tell(older('tools/list'))).keys, ['tools']);
      expect(resultOf(await tell(older('tools/call', {'name': 'get_access'}))), {
        'content': [
          {'type': 'text', 'text': '{"total":"12.50"}'},
        ],
        'structuredContent': {'total': '12.50'},
        'isError': false,
      });
      expect(codeOf(await tell(older('server/discover'))), -32601);
    });

    test('only ping is answered before it', () async {
      expect(resultOf(await tell(older('ping'))), isEmpty);
      expect(codeOf(await tell(older('tools/call', {'name': 'get_access'}))), -32602);
      expect(asked, isEmpty);
    });

    test('several messages at once are only for the version that has them', () async {
      final batch = [
        older('ping', null, 1),
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        older('tools/call', {'name': 'get_access'}, 2),
        7,
      ];
      expect(codeOf(await tell(batch)), -32600);
      await open();
      expect(codeOf(await tell(batch)), -32600);
      await open('2025-03-26');
      await say(jsonEncode(batch));
      final answers = (sent.last! as List).cast<_Json>();
      expect([for (final answer in answers) answer['id']], [1, 2, null]);
      expect(codeOf(answers.last), -32600);
      expect(codeOf(await tell(const <Object?>[])), -32600);
      final before = sent.length;
      await say('[{"jsonrpc":"2.0","method":"notifications/initialized"}]');
      expect(sent, hasLength(before));
    });
  });

  group('What makes no sense', () {
    test('is an error, and the next message is answered', () async {
      for (final (line, code, id) in [
        ('{', -32700, null),
        ('{"jsonrpc":"2.0","id":1,', -32700, null),
        ('7', -32600, null),
        ('"text"', -32600, null),
        ('null', -32600, null),
        ('{}', -32600, null),
        ('{"id":3,"method":"ping"}', -32600, 3),
        ('{"jsonrpc":"2.0","id":null,"method":"ping"}', -32600, null),
        ('{"jsonrpc":"2.0","id":{},"method":"ping"}', -32600, null),
        ('{"jsonrpc":"2.0","id":4,"method":7}', -32600, 4),
        ('{"jsonrpc":"2.0","id":4,"method":"ping","params":[1]}', -32602, 4),
      ]) {
        final before = sent.length;
        await say(line);
        expect(sent, hasLength(before + 1), reason: line);
        final answer = sent.last! as _Json;
        expect((codeOf(answer), answer['id']), (code, id), reason: line);
        expect(answer.containsKey('id'), id != null, reason: line);
      }
      input.add([0xff, 0xfe, 0x0a]);
      await pumpEventQueue();
      expect(codeOf(sent.last! as _Json), -32700);
      expect(resultOf(await tell(older('ping'))), isEmpty);
    });

    test('is ignored if nothing may be sent back', () async {
      for (final line in [
        '',
        '  ',
        '{"jsonrpc":"2.0","method":"notifications/unknown","params":7}',
        '{"jsonrpc":"2.0","method":"tools/call","params":{"name":"add_entry"}}',
        '{"jsonrpc":"2.0","method":"notifications/cancelled"}',
        '{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":{}}}',
        '{"jsonrpc":"2.0","id":9,"result":{}}',
      ]) {
        await say(line);
        expect(sent, isEmpty, reason: line);
      }
      expect(asked, isEmpty);
    });

    test('is an error of the protocol for a tool that isn’t there', () async {
      for (final params in <_Json>[
        {'name': 'delete_everything'},
        {'name': 7},
        {},
        {
          'name': 'get_access',
          'arguments': [1],
        },
      ]) {
        expect(codeOf(await tell(current('tools/call', params))), -32602);
      }
      expect(asked, isEmpty);
    });

    test('is skipped when it is too long', () async {
      input.add(utf8.encode('x' * (McpServer.longestMessage + 10)));
      await pumpEventQueue();
      expect(codeOf(sent.last! as _Json), -32600);
      await say('the rest');
      expect(sent, hasLength(1));
      expect(resultOf(await tell(older('ping'))), isEmpty);
    });
  });

  group('Several requests at once', () {
    test('are answered as they get done', () async {
      final slow = Completer<AgentReply>();
      answer = (tool, _, _) async =>
          tool == AgentTool.exportLedger ? await slow.future : (text: 'quick', isError: false);
      await say(jsonEncode(current('tools/call', {'name': 'export_ledger'}, 'slow')));
      expect((await tell(current('tools/call', {'name': 'get_access'}, 'quick')))['id'], 'quick');
      expect((await tell(current('server/discover', {}, 3)))['id'], 3);
      slow.complete((text: 'slow', isError: false));
      await pumpEventQueue();
      expect((sent.last! as _Json)['id'], 'slow');
    });

    test('can’t have the same id', () async {
      answer = (_, _, _) => Completer<AgentReply>().future;
      await say(jsonEncode(current('tools/call', {'name': 'get_access'}, 5)));
      expect(codeOf(await tell(current('tools/call', {'name': 'get_access'}, 5))), -32600);
    });

    test('can be cancelled, and then nothing goes back', () async {
      final done = Completer<AgentReply>();
      var cancelled = false;
      answer = (_, _, wasCancelled) {
        wasCancelled.whenComplete(() => cancelled = true);
        return done.future;
      };
      await say(jsonEncode(current('tools/call', {'name': 'get_access'}, 5)));
      await say('{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":"5"}}');
      expect(cancelled, isFalse);
      await say('{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":5}}');
      expect(cancelled, isTrue);
      done.complete((text: 'late', isError: false));
      await pumpEventQueue();
      expect(sent, isEmpty);
    });

    test('end when nothing comes any more', () async {
      var cancelled = false;
      answer = (_, _, wasCancelled) {
        wasCancelled.whenComplete(() => cancelled = true);
        return Completer<AgentReply>().future;
      };
      await say(jsonEncode(current('tools/call', {'name': 'get_access'})));
      await input.close();
      await served;
      await pumpEventQueue();
      expect(cancelled, isTrue);
    });
  });

  test('A message can come in pieces, and several in one', () async {
    final bytes = utf8.encode(
      '${jsonEncode(current('tools/call', {
        'name': 'find_transactions',
        'arguments': {'search': 'Café'},
      }))}\r\n${jsonEncode(older('ping', null, 2))}\n',
    );
    for (final byte in bytes) {
      input.add([byte]);
    }
    await pumpEventQueue(times: 2000);
    expect(asked.single.$2, {'search': 'Café'});
    expect(sent, hasLength(2));
    input.add([...utf8.encode('{"jsonrpc":"2.0","id":1,"method":"ping"}\n' * 3)]);
    await pumpEventQueue();
    expect(sent, hasLength(5));
  });
}
