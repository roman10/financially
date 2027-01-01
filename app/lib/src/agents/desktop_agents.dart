import 'dart:async';
import 'dart:io';

import 'package:agents/agents.dart';
import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../ledger/ledger_model.dart';
import '../parts/this_device.dart';
import '../safety/safety.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import 'agent_toasts.dart';
import 'names.dart';

/// Asks the person whether the agent with this name gets the whole ledger.
typedef MayExport = Future<bool> Function(String name);

/// Starts an [AgentHost], or what a test has in its place.
typedef StartHost = Future<AgentHost> Function({
  required int port,
  required String? Function(String agentId) keyOf,
  required Future<AgentReply> Function(
    String agentId,
    AgentTool tool,
    Map<String, Object?> arguments,
  )
  answer,
});

/// Lets the AI apps on this computer ask the ledger that is open.
///
/// Nothing listens while none is connected to that ledger. What each may have is decided by
/// [AnswerAgent] alone, which also writes it down. This only passes on the questions, with what the
/// ledger can't know: whether the app is locked, and what the person says on screen.
class DesktopAgents extends ChangeNotifier {
  DesktopAgents(
    this._ledger,
    Toasts toasts,
    Places places, {
    required this._safety,
    required this.today,
    required this._mayExport,
    this._port = agentsPort,
    this.now = DateTime.now,
    this._start = AgentHost.start,
  }) {
    _toasts = AgentToasts(_ledger, toasts, places, today: today);
  }
  final LedgerModel _ledger;
  final Safety _safety;
  final Day Function() today;
  final DateTime Function() now;
  final MayExport _mayExport;
  final StartHost _start;
  final int _port;
  late final AgentToasts _toasts;

  AgentHost? _host;
  Map<String, String> _keys = const {};
  StreamSubscription<void>? _changes;
  bool _isClosed = false;
  final _closing = Completer<bool>();

  /// Whether an AI app is connected to this ledger, also if its access is over.
  bool get isConnected => _keys.isNotEmpty;

  /// Whether AI apps can reach the app now.
  bool get isListening => _host != null;

  /// What an AI app has to be told.
  int get port => _host?.port ?? _port;

  /// Why none can reach the app though one is connected. Null if all is well.
  String? get trouble => _trouble;
  String? _trouble;

  /// How many questions there were, for what is about agents only. A question that changes nothing leaves
  /// all other answers of the ledger as they are, so nothing else is asked again because of it.
  int get seen => _seen;
  int _seen = 0;

  Future<void> start() {
    _changes = _ledger.changed.listen((_) => unawaited(refresh()));
    return refresh();
  }

  /// Asks for the secrets again, which are other ones after an agent came or went, and listens if there
  /// are any. It is done once what is so now has been seen.
  Future<void> refresh() {
    if (_isClosed) return Future.value();
    _isOld = true;
    return _checking ??= _check().whenComplete(() => _checking = null);
  }

  bool _isOld = false;
  Future<void>? _checking;

  Future<void> _check() async {
    while (_isOld && !_isClosed) {
      _isOld = false;
      final Map<String, String> keys;
      try {
        keys = await _ledger.ask(const AgentKeysQuery());
      } on LedgerTrouble catch (trouble) {
        return logDetails(trouble);
      }
      if (_isClosed) return;
      final before = (isConnected, isListening, _trouble);
      _keys = keys;
      if (keys.isEmpty) {
        await _stop();
      } else if (_host == null && _trouble == null) {
        await _listen();
      }
      if (before != (isConnected, isListening, _trouble)) _tell();
    }
  }

  Future<void> _listen() async {
    try {
      final host = await _start(port: _port, keyOf: (id) => _keys[id], answer: _answer);
      if (_isClosed) return await host.close();
      _host = host;
    } on SocketException {
      _trouble =
          'Another program on this ${ThisDevice.name} uses port $_port, so AI apps can’t reach '
          'Pursefolk. If Pursefolk is open twice, close one of them.';
    } catch (e, stack) {
      logDetails(LedgerTrouble.bug(e, stack));
      _trouble = 'AI apps can’t reach Pursefolk now, because something went wrong in it.';
    }
  }

  Future<void> _stop() async {
    _trouble = null;
    final host = _host;
    _host = null;
    await host?.close();
  }

  /// Listens now if it couldn't before.
  Future<void> tryAgain() async {
    if (_trouble == null) return;
    // The one that goes on would leave it.
    await _checking;
    _trouble = null;
    await refresh();
    // The same trouble again is no news to [_check].
    _tell();
  }

  /// Takes the record away, which the ledger doesn't count as a change.
  Future<void> clearRecord() async {
    await _ledger.change(const ClearAgentRecord());
    _onSeen();
  }

  // ---- Questions

  Future<AgentReply> _answer(String id, AgentTool tool, Map<String, Object?> arguments) async {
    if (_isClosed) return _closed;
    try {
      final at = now();
      var answer = await _ask(id, tool, arguments, at);
      if (answer.asksPerson) {
        final isAgreed = await _agrees(id);
        if (_isClosed) return _closed;
        answer = await _ask(id, tool, arguments, now(), isAgreed: isAgreed);
      }
      if (tool.isChange && !answer.isRefused) unawaited(_toasts.onChange(id, since: at));
      return (text: answer.text, isError: answer.isRefused || answer.asksPerson);
    } on LedgerTrouble catch (trouble) {
      logDetails(trouble);
      return (text: trouble.message, isError: true);
    } catch (e, stack) {
      logDetails(LedgerTrouble.bug(e, stack));
      return (text: 'Something went wrong in Pursefolk, so there is no answer.', isError: true);
    } finally {
      _onSeen();
    }
  }

  static const AgentReply _closed = (
    text: 'This ledger isn’t open in Pursefolk any more.',
    isError: true,
  );

  Future<AgentAnswer> _ask(
    String id,
    AgentTool tool,
    Map<String, Object?> arguments,
    DateTime at, {
    bool? isAgreed,
  }) => _ledger.make(
    AnswerAgent(
      id,
      tool,
      arguments,
      at: at,
      today: today(),
      isLocked: _safety.isLocked,
      areHidden: _safety.hidesAmounts,
      isAgreed: isAgreed,
    ),
  );

  bool _isAsking = false;

  /// Whether the person agrees on screen. They don't while nobody can see that they are asked, or while
  /// they are asked for another agent.
  Future<bool> _agrees(String id) async {
    if (_isAsking || _safety.isLocked) return false;
    _isAsking = true;
    try {
      final agents = await _ledger.ask(AgentsQuery(seen: _seen));
      final agent = agents.where((agent) => agent.id == id).firstOrNull;
      if (agent == null || _isClosed || _safety.isLocked) return false;
      // Whoever closes the ledger didn't agree.
      final agrees = await Future.any([_mayExport(agent.name), _closing.future]);
      return agrees && !_safety.isLocked;
    } finally {
      _isAsking = false;
    }
  }

  void _onSeen() {
    _seen++;
    _tell();
  }

  void _tell() {
    if (!_isClosed) notifyListeners();
  }

  /// Call it before the ledger is closed. No question is taken after that.
  ///
  /// It isn't disposed, because the window of that ledger can still be on screen and listen.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _closing.complete(false);
    _toasts.close();
    await _changes?.cancel();
    await _checking;
    final host = _host;
    _host = null;
    await host?.close();
  }
}
