import 'dart:async';
import 'dart:io';

import 'connection.dart';
import 'host.dart';
import 'lines.dart';
import 'tools.dart';
import 'wire.dart';

/// Asks the app that [code] leads to, and gives what it answers. If it can't be asked, that is a sentence
/// that says what the person can do. It gives up without an answer when [cancelled] is done.
Future<AgentReply> askHost(
  ConnectionCode code,
  AgentTool tool,
  Map<String, Object?> arguments, {
  Future<void>? cancelled,
  Duration patience = wirePatience,
}) async {
  final Socket socket;
  try {
    socket = await Socket.connect(InternetAddress.loopbackIPv4, code.port, timeout: patience);
  } on SocketException {
    return _notOpen;
  }
  socket.done.ignore();
  unawaited(cancelled?.then((_) => socket.destroy()));
  try {
    final lines = Lines(socket), nonce = newNonce();
    socket.add(lineOf({'pursefolk': wireVersion, 'agent': code.id, 'nonce': nonce}));
    final WireSession session;
    final Object? proof;
    try {
      final hello = objectOn(await lines.next(limit: longestHandshake).timeout(patience));
      final hostNonce = hello['nonce'];
      if (!isNonce(hostNonce)) return _somethingElse;
      session = WireSession(
        key: code.key,
        port: code.port,
        agentId: code.id,
        agentNonce: nonce,
        hostNonce: hostNonce! as String,
      );
      proof = hello['proof'];
    } catch (_) {
      return _somethingElse;
    }
    // Before that it learns only the id. So a program that has taken the port can't get anything.
    if (!isProof(proof, session.hostProof)) return _notKnown;
    final question = session.signQuestion({'tool': tool.id, 'arguments': arguments});
    if (question.length > longestQuestion) {
      return (text: 'That is too much to ask for at once.', isError: true);
    }
    socket
      ..add(lineOf({'proof': '${session.agentProof}'}))
      ..add(question);
    // The person may have to agree first, so this can take as long as it wants.
    if (await lines.next(limit: longestAnswer) case final line?) {
      if (session.checkAnswer(line) case {
        'text': final String text,
        'isError': final bool isError,
      }) {
        return (text: text, isError: isError);
      }
    }
  } catch (_) {
    // The same as if it had said nothing.
  } finally {
    socket.destroy();
  }
  return tool.isChange ? _lostChange : _lost;
}

const AgentReply _notOpen = (
  text:
      'Pursefolk isn’t open on this computer. Ask the person to open it, with the ledger that this '
      'app is connected to. Then try again.',
  isError: true,
);
const AgentReply _somethingElse = (
  text:
      'Pursefolk doesn’t answer. Ask the person to close it and open it again, with the ledger that '
      'this app is connected to. If that doesn’t help, they have to connect this app again in Pursefolk.',
  isError: true,
);
const AgentReply _notKnown = (
  text:
      'Pursefolk doesn’t know this app. Ask the person to open the ledger there that this app is '
      'connected to. If it is open already, they have disconnected this app, and have to connect it again '
      'in Pursefolk if they still want it.',
  isError: true,
);
const AgentReply _lost = (
  text:
      'Pursefolk stopped before it answered. It may have been closed, or the person may have '
      'disconnected this app. Try again.',
  isError: true,
);
const AgentReply _lostChange = (
  text:
      'Pursefolk stopped before it answered, so it isn’t sure whether it made the change. Look '
      'whether it is there before you ask for it again.',
  isError: true,
);
