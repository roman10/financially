import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agents/agents.dart';
import 'package:agents/src/host_client.dart';
import 'package:agents/src/lines.dart';
import 'package:agents/src/wire.dart';
import 'package:test/test.dart';

import 'fake_app.dart';

void main() {
  late FakeApp app;
  setUp(() async => app = await FakeApp.start());
  tearDown(() => app.host.close());

  Future<AgentReply> ask({
    AgentTool tool = AgentTool.getNetWorth,
    Map<String, Object?> arguments = const {},
    String key = agentKey,
    String id = agentId,
    int? port,
    Future<void>? cancelled,
  }) => askHost(
    ConnectionCode(port: port ?? app.host.port, id: id, key: key),
    tool,
    arguments,
    cancelled: cancelled,
    patience: const Duration(seconds: 1),
  );

  group('An agent that is connected', () {
    test('gets what the app answers', () async {
      final reply = await ask(arguments: {'month': '2026-11', 'name': 'Café “Ω”\n'});
      expect(reply, (text: '{"tool":"get_net_worth","total":"12.50"}', isError: false));
      final (id, tool, arguments) = app.asked.single;
      expect((id, tool), (agentId, AgentTool.getNetWorth));
      expect(arguments, {'month': '2026-11', 'name': 'Café “Ω”\n'});
    });

    test('gets errors as such', () async {
      app.answer = (_, _) async => (text: 'Turn on “Transactions” first.', isError: true);
      expect(await ask(), (text: 'Turn on “Transactions” first.', isError: true));
    });

    test('doesn’t hear what went wrong inside of the app', () async {
      app.answer = (_, _) async => throw StateError('A secret path');
      final reply = await ask();
      expect(reply.isError, isTrue);
      expect(reply.text, 'Pursefolk couldn’t answer that.');
      app.answer = (_, _) => throw StateError('A secret path');
      expect((await ask()).text, 'Pursefolk couldn’t answer that.');
    });

    test('gets long answers whole', () async {
      final text = 'é' * 5000000;
      app.answer = (_, _) async => (text: text, isError: false);
      expect((await ask()).text == text, isTrue);
    });

    test('can’t ask for more than fits', () async {
      final reply = await ask(arguments: {'search': 'x' * longestQuestion});
      expect(reply, (text: 'That is too much to ask for at once.', isError: true));
      expect(app.asked, isEmpty);
    });

    test('is answered one question after the other, but doesn’t hold up another agent', () async {
      const other = '01jd8x5y7e3k9m2n4p6q8r0stw';
      app.keys[other] = agentKey.toUpperCase();
      final first = Completer<AgentReply>();
      var running = 0, most = 0;
      app.answer = (tool, arguments) async {
        if (tool == AgentTool.getInvestments) return (text: 'other', isError: false);
        running++;
        most = running > most ? running : most;
        final reply = arguments['n'] == 0
            ? await first.future
            : (text: '${arguments['n']}', isError: false);
        running--;
        return reply;
      };
      final all = [
        for (var n = 0; n < 5; n++) ask(arguments: {'n': n}),
      ];
      final fromOther = await ask(
        id: other,
        key: agentKey.toUpperCase(),
        tool: AgentTool.getInvestments,
      );
      expect(fromOther.text, 'other');
      first.complete((text: '0', isError: false));
      expect([for (final reply in await all.wait) reply.text], ['0', '1', '2', '3', '4']);
      expect(most, 1);
    });

    test('can’t pile up questions without end', () async {
      final first = Completer<AgentReply>();
      app.answer = (_, _) => first.future;
      final all = [for (var n = 0; n < AgentHost.mostWaiting + 1; n++) ask()];
      final tooMany = await Future.any(all);
      expect(tooMany.isError, isTrue);
      expect(tooMany.text, startsWith('That is too much at once.'));
      first.complete((text: '1', isError: false));
      expect((await all.wait).where((reply) => !reply.isError), hasLength(AgentHost.mostWaiting));
    });

    test('is out as soon as it is disconnected, also with a question that waits', () async {
      final first = Completer<AgentReply>();
      app.answer = (_, _) => first.future;
      final one = ask();
      await _until(() => app.asked.length == 1);
      final two = ask();
      await _wait();
      app.keys.clear();
      first.complete((text: 'late', isError: false));
      await one;
      expect((await two).isError, isTrue);
      expect(app.asked, hasLength(1));
      expect((await ask()).text, startsWith('Pursefolk doesn’t know this app.'));
      expect(app.asked, hasLength(1));
    });

    test('isn’t asked about any more if it gave up while it waited', () async {
      final first = Completer<AgentReply>(), cancelled = Completer<void>();
      app.answer = (_, _) => first.future;
      final one = ask();
      await _until(() => app.asked.length == 1);
      final two = ask(cancelled: cancelled.future);
      await _wait();
      cancelled.complete();
      await two;
      await _wait();
      first.complete((text: '1', isError: false));
      expect((await one).text, '1');
      await _wait();
      expect(app.asked, hasLength(1));
    });

    test('is told what to do when the app isn’t there', () async {
      final port = app.host.port;
      await app.host.close();
      final reply = await ask(port: port);
      expect(reply.isError, isTrue);
      expect(reply.text, startsWith('Pursefolk isn’t open on this computer.'));
    });

    test('is told when the app closes before it has answered', () async {
      app.answer = (_, _) => Completer<AgentReply>().future;
      final read = ask(), change = ask(tool: AgentTool.addEntry);
      await _until(() => app.asked.isNotEmpty);
      await _wait();
      await app.host.close();
      expect((await read).text, startsWith('Pursefolk stopped before it answered.'));
      expect((await change).text, contains('it isn’t sure whether it made the change'));
    });
  });

  test('It listens only on the loopback address', () async {
    final others = [
      for (final network in await NetworkInterface.list())
        for (final address in network.addresses)
          if (address.type == InternetAddressType.IPv4 && !address.isLoopback) address,
    ];
    for (final address in others) {
      await expectLater(
        Socket.connect(address, app.host.port, timeout: const Duration(seconds: 1)),
        throwsA(isA<SocketException>()),
      );
    }
  });

  test('A port that another program has is an error', () async {
    await expectLater(FakeApp.start(port: app.host.port), throwsA(isA<SocketException>()));
  });

  group('Somebody who isn’t let in', () {
    test('gets nothing with a wrong secret', () async {
      final reply = await ask(key: agentKey.replaceFirst('i', 'j'));
      expect(reply.text, startsWith('Pursefolk doesn’t know this app.'));
      expect(app.asked, isEmpty);
    });

    test('sees no difference between an unknown agent and a wrong secret', () async {
      final seen = <List<Object?>>[];
      for (final id in [agentId, '01jd8x5y7e3k9m2n4p6q8r0stx']) {
        final raw = await _Raw.connect(app.host.port);
        final hello = objectOn(await raw.hello(id: id));
        raw.send({'proof': 'ab' * 32});
        raw.socket.write('a question\n');
        seen.add([
          hello.keys.join(),
          for (final value in hello.values) (value! as String).length,
          await raw.next(),
        ]);
      }
      expect(seen.first, seen.last);
      expect(seen.first.last, isNull);
      expect(app.asked, isEmpty);
    });

    test('can’t use what they heard once more', () async {
      // Reads along with a real question.
      final recorded = <List<int>>[];
      final between = await _between(app.host.port, fromAgent: (chunk) => recorded.add([...chunk]));
      // Works only because this one knows the port of the app, and says so.
      final agent = await _Raw.connect(between.port);
      final session = await agent.meet(port: app.host.port);
      agent.socket.add(session.signQuestion({'tool': 'get_net_worth', 'arguments': const {}}));
      expect(session.checkAnswer((await agent.next())!), containsPair('isError', false));
      expect(app.asked, hasLength(1));

      final raw = await _Raw.connect(app.host.port);
      for (final chunk in recorded) {
        raw.socket.add(chunk);
      }
      expect(objectOn(await raw.next()), contains('proof'));
      expect(await raw.next(), isNull);
      expect(app.asked, hasLength(1));
      await between.close();
    });

    test('can’t pass everything on from another port', () async {
      final between = await _between(app.host.port);
      final reply = await ask(port: between.port);
      expect(reply.text, startsWith('Pursefolk doesn’t know this app.'));
      expect(app.asked, isEmpty);
      await between.close();
    });

    test('can’t send the proof of the app back to it', () async {
      final raw = await _Raw.connect(app.host.port);
      final hello = objectOn(await raw.hello());
      raw.send({'proof': hello['proof']});
      expect(await raw.next(), isNull);
    });

    test('can’t change or put in a question', () async {
      for (final change in <Uint8List Function(WireSession, Uint8List)>[
        (_, line) => line..[line.length - 3] ^= 1,
        (_, line) => line..[0] = line[0] == 0x61 ? 0x62 : 0x61,
        (_, line) => Uint8List.sublistView(line, 65),
        // Signed as an answer is.
        (session, _) => session.signAnswer({'tool': 'get_net_worth', 'arguments': const {}}),
        (_, _) => utf8.encode('\n'),
        (_, _) => Uint8List.fromList([0xff, 0xfe, 0x0a]),
      ]) {
        final raw = await _Raw.connect(app.host.port), session = await raw.meet();
        final line = session.signQuestion({'tool': 'get_net_worth', 'arguments': const {}});
        raw.socket.add(change(session, line));
        expect(await raw.next(), isNull);
      }
      expect(app.asked, isEmpty);
    });

    test('is thrown out for lines that are too long', () async {
      final early = await _Raw.connect(app.host.port);
      early.socket.write('x' * (longestHandshake + 1));
      expect(await early.next(), isNull);
      final late = await _Raw.connect(app.host.port);
      await late.meet();
      late.socket.add(Uint8List(longestQuestion + 1));
      expect(await late.next(), isNull);
    });

    test('is thrown out for anything else', () async {
      for (final line in [
        '',
        'GET / HTTP/1.1',
        '[]',
        '{}',
        '{"pursefolk":2,"agent":"$agentId","nonce":"${newNonce()}"}',
        '{"pursefolk":1,"agent":7,"nonce":"${newNonce()}"}',
        '{"pursefolk":1,"agent":"$agentId","nonce":"short"}',
        '[' * 1000,
      ]) {
        final raw = await _Raw.connect(app.host.port);
        raw.socket.write('$line\n');
        expect(await raw.next(), isNull, reason: line);
      }
      expect((await ask()).isError, isFalse);
    });
  });

  test('Questions that make no sense are answered as errors', () async {
    for (final (question, answer) in [
      ({'tool': 'get_everything', 'arguments': const {}}, contains('get_everything')),
      ({'tool': 'get_net_worth'}, contains('understand')),
      (const [], contains('understand')),
    ]) {
      final raw = await _Raw.connect(app.host.port), session = await raw.meet();
      raw.socket.add(session.signQuestion(question));
      final reply = session.checkAnswer((await raw.next())!)! as Map<String, Object?>;
      expect(reply['isError'], isTrue);
      expect(reply['text'], answer);
    }
    expect(app.asked, isEmpty);
  });

  group('Connections that say nothing', () {
    test('end after a while', () async {
      final quick = await FakeApp.start(patience: const Duration(milliseconds: 200));
      final silent = await _Raw.connect(quick.host.port);
      final half = await _Raw.connect(quick.host.port);
      await half.hello();
      final proven = await _Raw.connect(quick.host.port);
      await proven.meet();
      expect(await silent.next(), isNull);
      expect(await half.next(), isNull);
      expect(await proven.next(), isNull);
      await quick.host.close();
    });

    test('don’t keep an agent out', () async {
      final many = [
        for (var i = 0; i < AgentHost.mostUnknown * 3; i++) await _Raw.connect(app.host.port),
      ];
      expect((await ask()).isError, isFalse);
      expect(await many.first.next(), isNull);
      for (final raw in many) {
        raw.socket.destroy();
      }
    });

    test('are few of each agent, also once it has shown who it is', () async {
      final many = <_Raw>[];
      for (var i = 0; i <= AgentHost.mostWaiting * 2; i++) {
        many.add(await _Raw.connect(app.host.port));
        await many.last.meet();
      }
      expect(await many.last.next(), isNull);
      for (final raw in many) {
        raw.socket.destroy();
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((await ask()).isError, isFalse, reason: 'they are gone, so there is room again');
    });

    test('end when the app stops', () async {
      final silent = await _Raw.connect(app.host.port), half = await _Raw.connect(app.host.port);
      await half.hello();
      await app.host.close();
      expect(await silent.next(), isNull);
      expect(await half.next(), isNull);
    });
  });

  group('A program that has taken the port', () {
    test('learns only the id of the agent', () async {
      for (final hello in [
        () => {'nonce': newNonce(), 'proof': 'ab' * 32},
        () => {'nonce': newNonce()},
        () => {'nonce': 'short', 'proof': 'ab' * 32},
      ]) {
        final heard = BytesBuilder(), done = Completer<void>();
        final impostor = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        impostor.listen((socket) {
          socket.listen((chunk) {
            heard.add(chunk);
            socket.add(lineOf(hello()));
          }, onDone: done.complete);
        });
        final reply = await ask(port: impostor.port, arguments: {'search': 'very private'});
        expect(reply.isError, isTrue);
        await done.future;
        final text = utf8.decode(heard.takeBytes());
        expect(text, isNot(contains('private')));
        expect(text, isNot(contains(agentKey)));
        expect((jsonDecode(text) as Map).keys, ['pursefolk', 'agent', 'nonce']);
        await impostor.close();
      }
    });

    test('doesn’t keep the agent waiting', () async {
      final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      silent.listen((_) {});
      final reply = await ask(port: silent.port);
      expect(reply.text, startsWith('Pursefolk doesn’t answer.'));
      await silent.close();
    });

    test('can’t change an answer or send one of its own', () async {
      for (final change in <Uint8List Function(WireSession, Uint8List)>[
        (_, line) => line..[line.length - 3] ^= 1,
        (session, _) => session.signQuestion({'text': '{}', 'isError': false}),
        (_, _) => lineOf({'text': '{}', 'isError': false}),
      ]) {
        final impostor = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        impostor.listen((socket) async {
          final lines = Lines(socket);
          final hello = objectOn(await lines.next(limit: 1000)), nonce = newNonce();
          final session = WireSession(
            key: agentKey,
            port: impostor.port,
            agentId: agentId,
            agentNonce: hello['nonce']! as String,
            hostNonce: nonce,
          );
          socket.add(lineOf({'nonce': nonce, 'proof': '${session.hostProof}'}));
          await lines.next(limit: 1000);
          await lines.next(limit: 1000);
          socket.add(change(session, session.signAnswer({'text': '{}', 'isError': false})));
        });
        final reply = await ask(port: impostor.port);
        expect(reply.isError, isTrue);
        expect(reply.text, startsWith('Pursefolk stopped before it answered.'));
        await impostor.close();
      }
    });
  });

  test('No two sessions look the same because of where one part ends', () {
    WireSession of(String id, String nonce) =>
        WireSession(key: agentKey, port: 1, agentId: id, agentNonce: nonce, hostNonce: 'c');
    expect(of('ab', 'c').hostProof, isNot(of('a', 'bc').hostProof));
    expect(of('a', 'b').hostProof, of('a', 'b').hostProof);
    expect(of('a', 'b').hostProof, isNot(of('a', 'b').agentProof));
  });
}

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 100));

Future<void> _until(bool Function() isSo) async {
  while (!isSo()) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// Somebody who says to the app what they want, line by line.
class _Raw {
  _Raw(this.socket) : _lines = Lines(socket) {
    socket.done.ignore();
  }
  final Socket socket;
  final Lines _lines;
  final nonce = newNonce();

  static Future<_Raw> connect(int port) async =>
      _Raw(await Socket.connect(InternetAddress.loopbackIPv4, port));

  void send(Map<String, Object?> json) => socket.add(lineOf(json));

  /// Null if the app has hung up.
  Future<Uint8List?> next() async {
    try {
      return await _lines.next(limit: longestAnswer).timeout(const Duration(seconds: 3));
    } on SocketException {
      return null;
    }
  }

  Future<Uint8List?> hello({String id = agentId}) {
    send({'pursefolk': wireVersion, 'agent': id, 'nonce': nonce});
    return next();
  }

  /// Does all that comes before the question.
  Future<WireSession> meet({int? port}) async {
    final hello = objectOn(await this.hello());
    final session = WireSession(
      key: agentKey,
      port: port ?? socket.remotePort,
      agentId: agentId,
      agentNonce: nonce,
      hostNonce: hello['nonce']! as String,
    );
    expect(hello['proof'], '${session.hostProof}');
    send({'proof': '${session.agentProof}'});
    return session;
  }
}

/// A program that passes everything on to [port] and back.
Future<ServerSocket> _between(int port, {void Function(List<int>)? fromAgent}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((agent) async {
    final app = await Socket.connect(InternetAddress.loopbackIPv4, port);
    agent.done.ignore();
    app.done.ignore();
    agent.listen((chunk) {
      fromAgent?.call(chunk);
      app.add(chunk);
    }, onDone: app.destroy);
    app.listen(agent.add, onDone: agent.destroy);
  });
  return server;
}
