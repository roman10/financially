import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// What the app and the MCP server of an agent say to each other: lines of JSON, over the loopback address.
/// Each question has a connection of its own.
///
/// 1. The agent says its id and a nonce.
/// 2. The app sends a nonce, and proves that it knows the secret of that agent.
/// 3. The agent has checked that. It proves the same, and sends its question.
/// 4. The app has checked that, and sends the answer.
///
/// The question and the answer are signed with keys that count only for this connection and only in
/// one direction. So nothing in between can put in, change or repeat anything. It isn't encrypted: only
/// an administrator can read what goes over the loopback address.
const wireVersion = 1;

/// The most that a line may have: of the handshake, the question and the answer.
const longestHandshake = 1024, longestQuestion = 1 << 20, longestAnswer = 32 << 20;

/// The longest that the other side may take for its part of the handshake.
const wirePatience = Duration(seconds: 10);

String newNonce() {
  final random = Random.secure();
  return base64Url.encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
}

/// Whether [nonce] looks like one of [newNonce].
bool isNonce(Object? nonce) => nonce is String && _nonce.hasMatch(nonce);
final _nonce = RegExp(r'^[0-9A-Za-z_-]{43}=$');

/// What both sides work out for one connection. They agree only if they have the same [key], and mean
/// the same agent and the same port. Because of the port, a program that waits at another one can't
/// pass everything on to the app and read along.
class WireSession {
  WireSession({
    required String key,
    required int port,
    required String agentId,
    required String agentNonce,
    required String hostNonce,
  }) : _key = Hmac(sha256, utf8.encode(key)),
       _about = ['$port', agentId, agentNonce, hostNonce];
  final Hmac _key;
  final List<String> _about;

  late final hostProof = _signed('host proof'), agentProof = _signed('agent proof');
  late final _question = Hmac(sha256, _signed('question').bytes);
  late final _answer = Hmac(sha256, _signed('answer').bytes);

  /// Each part comes after its length, so that no two of them look the same together.
  Digest _signed(String purpose) {
    final all = BytesBuilder();
    for (final part in ['pursefolk agents', '$wireVersion', purpose, ..._about]) {
      final bytes = utf8.encode(part);
      all
        ..add(Uint8List(4)..buffer.asByteData().setUint32(0, bytes.length))
        ..add(bytes);
    }
    return _key.convert(all.takeBytes());
  }

  Uint8List signQuestion(Object? json) => _sign(_question, json);
  Uint8List signAnswer(Object? json) => _sign(_answer, json);
  Object? checkQuestion(Uint8List line) => _check(_question, line);
  Object? checkAnswer(Uint8List line) => _check(_answer, line);

  static Uint8List _sign(Hmac key, Object? json) {
    final body = utf8.encode(jsonEncode(json));
    return (BytesBuilder(copy: false)
          ..add(ascii.encode('${key.convert(body)} '))
          ..add(body)
          ..addByte(_end))
        .takeBytes();
  }

  /// What was signed. Throws a [FormatException] if it wasn't with [key].
  static Object? _check(Hmac key, Uint8List line) {
    if (line.length < _start) throw const FormatException('It isn’t signed.');
    final body = Uint8List.sublistView(line, _start);
    if (!isProof(utf8.decode(line.sublist(0, _start - 1)), key.convert(body))) {
      throw const FormatException('It isn’t from the other side.');
    }
    return jsonDecode(utf8.decode(body));
  }

  static const _start = 65, _end = 0x0a;
}

/// Whether [text] is [proof], which takes as long whatever is different.
bool isProof(Object? text, Digest proof) {
  if (text is! String || !_proof.hasMatch(text)) return false;
  return proof ==
      Digest([for (var i = 0; i < 64; i += 2) int.parse(text.substring(i, i + 2), radix: 16)]);
}

final _proof = RegExp(r'^[0-9a-f]{64}$');

Uint8List lineOf(Map<String, Object?> json) => utf8.encode('${jsonEncode(json)}\n');

/// The JSON object on a [line]. Throws a [FormatException] if it isn't one.
Map<String, Object?> objectOn(Uint8List? line) => switch (line) {
  null => throw const FormatException('There is no line.'),
  _ => switch (jsonDecode(utf8.decode(line))) {
    final Map<String, Object?> json => json,
    _ => throw const FormatException('It isn’t an object.'),
  },
};
