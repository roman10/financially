import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'host.dart';
import 'lines.dart';
import 'tools.dart';

/// The Model Context Protocol, with which AI apps ask for things: JSON-RPC, a line for each message.
///
/// It has only what these tools need. Since [current] each request says by itself which version it is in.
/// Before that, apps opened with `initialize` and agreed on one of [older] for all that followed. It
/// speaks both, and tells them apart by what a request has.
class McpServer {
  McpServer({required this.version, required this.ask, required this.send});

  /// Of this program.
  final String version;

  /// Gets the answer to a tool. It can stop once `cancelled` is done, because nobody wants it any more.
  final Future<AgentReply> Function(
    AgentTool tool,
    Map<String, Object?> arguments,
    Future<void> cancelled,
  )
  ask;

  /// Sends a message, which has no line break in it.
  final void Function(String message) send;

  static const current = '2026-07-28';
  static const older = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];

  /// The only version in which several messages can come together.
  static const _withBatches = '2025-03-26';

  /// The longest message that it reads.
  static const longestMessage = 4 << 20;

  /// Which of [older] was agreed on. Null if the app didn't ask for one.
  String? _agreed;

  /// The tools that it is waiting for, by the id of the request.
  final _asked = <Object, Completer<void>>{};

  /// Answers all that comes, several at once, until nothing comes any more. Then it drops what isn't
  /// answered yet.
  Future<void> serve(Stream<List<int>> input) async {
    final lines = Lines(input);
    while (true) {
      final Uint8List? line;
      try {
        line = await lines.next(limit: longestMessage);
      } on LineTooLong {
        _sendError(null, const _Trouble(_invalidRequest, 'The message is too long.'));
        continue;
      }
      if (line == null) break;
      _take(line);
    }
    for (final cancelled in [..._asked.values]) {
      cancelled.complete();
    }
    _asked.clear();
  }

  void _take(Uint8List line) {
    final Object? message;
    try {
      final text = utf8.decode(line);
      if (text.trim().isEmpty) return;
      message = jsonDecode(text);
    } on FormatException {
      _sendError(null, const _Trouble(_parseError, 'That isn’t JSON.'));
      return;
    }
    if (message is! List) {
      unawaited(_answer(message).then(_send));
    } else if (_agreed != _withBatches) {
      _sendError(null, const _Trouble(_invalidRequest, 'Send one message at a time.'));
    } else if (message.isEmpty) {
      _sendError(null, const _Trouble(_invalidRequest, 'There is no message in it.'));
    } else {
      unawaited(
        message.map(_answer).wait.then((answers) {
          final all = [for (final answer in answers) ?answer];
          if (all.isNotEmpty) send(jsonEncode(all));
        }),
      );
    }
  }

  void _send(Map<String, Object?>? message) {
    if (message != null) send(jsonEncode(message));
  }

  void _sendError(Object? id, _Trouble trouble) => _send(_errorOf(id, trouble));

  static Map<String, Object?> _errorOf(Object? id, _Trouble trouble) => {
    'jsonrpc': '2.0',
    // MCP leaves it out where JSON-RPC would have null.
    'id': ?id,
    'error': {'code': trouble.code, 'message': trouble.message, 'data': ?trouble.data},
  };

  /// What goes back for one message. Null if nothing does.
  Future<Map<String, Object?>?> _answer(Object? message) async {
    if (message is! Map<String, Object?>) {
      return _errorOf(null, const _Trouble(_invalidRequest, 'A message has to be an object.'));
    }
    final id = message['id'], isRequest = message.containsKey('id');
    final knownId = id is String || id is num ? id : null;
    try {
      final method = message['method'];
      // Nothing is asked of the app, so an answer from it is to nothing.
      if (method == null && (message.containsKey('result') || message.containsKey('error'))) {
        return null;
      }
      if (message['jsonrpc'] != '2.0' || method is! String || (isRequest && knownId == null)) {
        throw const _Trouble(_invalidRequest, 'That isn’t a request.');
      }
      final params = message['params'] ?? const <String, Object?>{};
      if (!isRequest) {
        if (method == 'notifications/cancelled' && params is Map<String, Object?>) {
          _asked.remove(params['requestId'])?.complete();
        }
        return null;
      }
      if (params is! Map<String, Object?>) {
        throw const _Trouble(_invalidParams, 'params has to be an object.');
      }
      final result = await _resultOf(knownId!, method, params);
      return result == null ? null : {'jsonrpc': '2.0', 'id': knownId, 'result': result};
    } on _Trouble catch (trouble) {
      return isRequest || knownId != null || message['method'] is! String
          ? _errorOf(knownId, trouble)
          : null;
    } catch (_) {
      return isRequest ? _errorOf(knownId, const _Trouble(_internalError, 'That failed.')) : null;
    }
  }

  /// Null if the app has cancelled it.
  Future<Map<String, Object?>?> _resultOf(
    Object id,
    String method,
    Map<String, Object?> params,
  ) async {
    final meta = params['_meta'];
    if (method != 'initialize' && meta is Map<String, Object?> && meta.containsKey(_versionKey)) {
      _checkMeta(meta);
      final result = switch (method) {
        'server/discover' => {
          'supportedVersions': const [current],
          'capabilities': _capabilities,
          'instructions': agentInstructions,
          ..._sameForAll,
        },
        'tools/list' => {'tools': _tools, ..._sameForAll},
        'tools/call' => await _call(id, params),
        _ => throw _unknown(method),
      };
      if (result == null) return null;
      return {
        'resultType': 'complete',
        ...result,
        '_meta': {'io.modelcontextprotocol/serverInfo': _info},
      };
    }
    // An app may ask for that at any time.
    if (method == 'ping') return const {};
    if (method == 'initialize') return _initialize(params);
    if (_agreed == null) {
      throw const _Trouble(
        _invalidParams,
        '_meta has to have $_versionKey, or initialize has to come first.',
      );
    }
    return switch (method) {
      'tools/list' => {'tools': _tools},
      'tools/call' => await _call(id, params),
      _ => throw _unknown(method),
    };
  }

  static _Trouble _unknown(String method) =>
      _Trouble(_methodNotFound, 'There is no method $method here.');

  static void _checkMeta(Map<String, Object?> meta) {
    final asked = meta[_versionKey];
    if (asked is! String) {
      throw const _Trouble(_invalidParams, '$_versionKey has to be text.');
    }
    if (asked != current) {
      throw _Trouble(
        _unsupportedVersion,
        'Unsupported protocol version',
        // Only those that a request can have in its _meta. The older ones begin with initialize.
        data: {
          'supported': const [current],
          'requested': asked,
        },
      );
    }
    if (meta[_capabilitiesKey] is! Map) {
      throw const _Trouble(_invalidParams, '_meta has to have $_capabilitiesKey.');
    }
  }

  Map<String, Object?> _initialize(Map<String, Object?> params) {
    final asked = params['protocolVersion'];
    if (asked is! String) {
      throw const _Trouble(_invalidParams, 'protocolVersion has to be text.');
    }
    return {
      'protocolVersion': _agreed = older.contains(asked) ? asked : older.first,
      'capabilities': _capabilities,
      'serverInfo': _info,
      'instructions': agentInstructions,
    };
  }

  Future<Map<String, Object?>?> _call(Object id, Map<String, Object?> params) async {
    final name = params['name'], arguments = params['arguments'] ?? const <String, Object?>{};
    if (name is! String) throw const _Trouble(_invalidParams, 'name has to be text.');
    final tool = AgentTool.of(name);
    if (tool == null) throw _Trouble(_invalidParams, 'Unknown tool: $name');
    if (arguments is! Map<String, Object?>) {
      throw const _Trouble(_invalidParams, 'arguments has to be an object.');
    }
    if (_asked.containsKey(id)) {
      throw const _Trouble(_invalidRequest, 'Another request with this id isn’t answered yet.');
    }
    final cancelled = _asked[id] = Completer<void>();
    final AgentReply reply;
    try {
      reply = await ask(tool, arguments, cancelled.future);
    } finally {
      if (identical(_asked[id], cancelled)) _asked.remove(id);
    }
    if (cancelled.isCompleted) return null;
    return {
      'content': [
        {'type': 'text', 'text': reply.text},
      ],
      'structuredContent': ?(reply.isError ? null : _objectIn(reply.text)),
      'isError': reply.isError,
    };
  }

  static Map<String, Object?>? _objectIn(String text) {
    try {
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  static const _capabilities = {'tools': <String, Object?>{}};

  /// The tools are the same whatever an agent may do, so an app can keep them. What isn't allowed says so
  /// when it is asked for.
  static const _sameForAll = {'ttlMs': 3600000, 'cacheScope': 'public'};

  Map<String, Object?> get _info => {'name': 'pursefolk', 'title': 'Pursefolk', 'version': version};

  static final _tools = [
    for (final tool in AgentTool.values)
      {
        'name': tool.id,
        'title': tool.title,
        'description': tool.about,
        'inputSchema': tool.inputSchema,
        'annotations': {
          // Older apps look for it here.
          'title': tool.title,
          'readOnlyHint': !tool.isChange,
          'destructiveHint': false,
          'openWorldHint': false,
        },
      },
  ];

  static const _versionKey = 'io.modelcontextprotocol/protocolVersion';
  static const _capabilitiesKey = 'io.modelcontextprotocol/clientCapabilities';
}

const _parseError = -32700, _invalidRequest = -32600, _methodNotFound = -32601;
const _invalidParams = -32602, _internalError = -32603, _unsupportedVersion = -32022;

/// Something that is wrong with a request. What goes wrong with a tool is an answer instead.
class _Trouble implements Exception {
  const _Trouble(this.code, this.message, {this.data});
  final int code;
  final String message;
  final Map<String, Object?>? data;
}
