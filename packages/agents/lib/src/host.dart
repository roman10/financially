import 'dart:async';
import 'dart:io';

import 'lines.dart';
import 'tools.dart';
import 'wire.dart';

/// What an agent gets: JSON, or a sentence if it is an error.
typedef AgentReply = ({String text, bool isError});

/// Where the MCP servers of agents reach the app: a port that only this computer can reach.
///
/// Any program on the computer can connect to it, also one of another person who uses it. So nobody
/// hears anything before they have shown that they know the secret of an agent, and an id that isn't
/// known looks the same to them as a secret that is wrong. See [WireSession] for how that works.
class AgentHost {
  AgentHost._(this._server, this._keyOf, this._answer, this._patience) {
    _server.listen((socket) => unawaited(_serve(socket)), onError: (_) {});
  }
  final ServerSocket _server;
  final String? Function(String agentId) _keyOf;
  final Future<AgentReply> Function(String, AgentTool, Map<String, Object?>) _answer;
  final Duration _patience;

  /// Listens on [port] of the loopback address, or on any that is free if it is 0. Throws a
  /// `SocketException` if another program has it.
  ///
  /// [keyOf] gives the secret of an agent by its id, or null if it isn't connected (any more). It is asked
  /// again for each question. [answer] is only asked for agents that have shown that they know theirs, one
  /// question of each after the other.
  ///
  /// [patience] is the longest that one can take to say who it is and what it wants.
  static Future<AgentHost> start({
    required int port,
    required String? Function(String agentId) keyOf,
    required Future<AgentReply> Function(
      String agentId,
      AgentTool tool,
      Map<String, Object?> arguments,
    )
    answer,
    Duration patience = wirePatience,
  }) async => AgentHost._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, port),
    keyOf,
    answer,
    patience,
  );

  /// How many can be connected without having shown yet who they are, and how many questions of one agent
  /// can wait.
  static const mostUnknown = 32, mostWaiting = 16;

  int get port => _server.port;

  /// All that are connected, and those of them that haven't shown who they are, the oldest first.
  final _open = <Socket>{}, _unknown = <Socket>{};

  /// By agent, how many connections it has, with those whose question hasn't come yet.
  final _connected = <String, int>{};

  /// By agent, how many of its questions aren't answered yet, and when the last one is.
  final _waiting = <String, ({int count, Future<void> last})>{};

  /// Ends all that is open.
  Future<void> close() async {
    final closed = _server.close();
    for (final socket in [..._open]) {
      socket.destroy();
    }
    await closed;
  }

  Future<void> _serve(Socket socket) async {
    // Otherwise somebody who only connects, again and again, could keep the agents out.
    if (_unknown.length >= mostUnknown) _unknown.first.destroy();
    _open.add(socket);
    _unknown.add(socket);
    // What goes wrong with it is seen where something is read or written.
    socket.done.ignore();
    final late = Timer(_patience, socket.destroy);
    String? known;
    try {
      final lines = Lines(socket);
      final (id, key, session) = await _meet(lines, socket);
      _unknown.remove(socket);
      final connected = (_connected[id] ?? 0) + 1;
      _connected[known = id] = connected;
      // Each can hold a long question that never ends.
      if (connected > mostWaiting * 2) return;
      final question = await lines.next(limit: longestQuestion);
      if (question == null) return;
      final asked = session.checkQuestion(question);
      late.cancel();
      // Nothing comes after the question, so this ends when the agent doesn't want the answer any more.
      var isGone = false;
      unawaited(
        lines
            .next(limit: longestHandshake)
            .then((_) => isGone = true, onError: (_) => isGone = true)
            .whenComplete(socket.destroy),
      );
      final reply = await _inTurn(id, () async {
        // It may have waited for long, and the person may have disconnected it since.
        if (isGone || _keyOf(id) != key) return null;
        return _reply(id, asked);
      });
      if (reply == null) return;
      socket.add(session.signAnswer({'text': reply.text, 'isError': reply.isError}));
      await socket.flush().timeout(_patience);
      await socket.close().timeout(_patience);
    } catch (_) {
      // Whoever it was isn't told why, and there is nobody here to tell.
    } finally {
      late.cancel();
      socket.destroy();
      _open.remove(socket);
      if (known != null) {
        final left = _connected[known]! - 1;
        left == 0 ? _connected.remove(known) : _connected[known] = left;
      }
      _unknown.remove(socket);
    }
  }

  /// Finds out which agent it is. Throws if it can't show that.
  Future<(String, String, WireSession)> _meet(Lines lines, Socket socket) async {
    final hello = objectOn(await lines.next(limit: longestHandshake));
    final id = hello['agent'], nonce = hello['nonce'];
    if (hello['pursefolk'] != wireVersion || id is! String || !isNonce(nonce)) {
      throw const FormatException('It isn’t an agent.');
    }
    final key = _keyOf(id), hostNonce = newNonce();
    final session = WireSession(
      // An agent that isn't known gets as far as one with the wrong secret.
      key: key ?? newNonce(),
      port: port,
      agentId: id,
      agentNonce: nonce! as String,
      hostNonce: hostNonce,
    );
    socket.add(lineOf({'nonce': hostNonce, 'proof': '${session.hostProof}'}));
    final proof = objectOn(await lines.next(limit: longestHandshake))['proof'];
    if (!isProof(proof, session.agentProof) || key == null) {
      throw const FormatException('It doesn’t know the secret.');
    }
    return (id, key, session);
  }

  /// Runs [answer] once all questions before it that the same agent asked are answered.
  Future<AgentReply?> _inTurn(String id, Future<AgentReply?> Function() answer) async {
    final before = _waiting[id];
    if (before != null && before.count >= mostWaiting) {
      return (
        text: 'That is too much at once. Ask again after the others are done.',
        isError: true,
      );
    }
    final done = Completer<void>();
    _waiting[id] = (count: (before?.count ?? 0) + 1, last: done.future);
    try {
      await before?.last;
      return await answer();
    } finally {
      done.complete();
      final (:count, :last) = _waiting[id]!;
      if (count == 1) {
        _waiting.remove(id);
      } else {
        _waiting[id] = (count: count - 1, last: last);
      }
    }
  }

  Future<AgentReply> _reply(String id, Object? asked) async {
    if (asked case {'tool': final String name, 'arguments': final Map<String, Object?> arguments}) {
      final tool = AgentTool.of(name);
      if (tool == null) {
        return (text: 'This version of Pursefolk doesn’t have $name.', isError: true);
      }
      try {
        return await _answer(id, tool, arguments);
      } catch (_) {
        // What went wrong could say more than the agent may know.
        return (text: 'Pursefolk couldn’t answer that.', isError: true);
      }
    }
    return (text: 'Pursefolk doesn’t understand the question.', isError: true);
  }
}
