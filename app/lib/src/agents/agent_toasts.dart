import 'dart:async';

import 'package:views/views.dart';

import '../ledger/ledger_model.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import 'words.dart';

/// Says what agents changed, with an Undo. It waits until whatever else is said is gone, and says several
/// changes together, because an agent can make many in a row.
class AgentToasts {
  AgentToasts(this._ledger, this._toasts, this._places, {required this.today}) {
    _toasts.addListener(_onToast);
  }
  final LedgerModel _ledger;
  final Toasts _toasts;
  final Places _places;
  final Day Function() today;

  /// Those that the person hasn't been told of, or is being told of now, the oldest first.
  final _deeds = <AgentDeed>[];

  /// The message that is from here, and how many of [_deeds] it is about.
  Toast? _own;
  int _told = 0;
  bool _isClosed = false;

  /// An agent may have changed something [since] then.
  Future<void> onChange(String agentId, {required DateTime since}) async {
    try {
      final deed = (await _ledger.ask(
        AgentDeedsQuery(agentId: agentId, kind: AgentDeedKind.write, limit: 1, seen: _asked++),
      )).firstOrNull;
      // Nothing was different after it, so the last one is of before.
      if (deed == null || !deed.canUndo) return;
      if (deed.time.millisecondsSinceEpoch < since.millisecondsSinceEpoch) return;
      if (_deeds.any((told) => told.n == deed.n)) return;
      _deeds.add(deed);
      await _say();
    } on LedgerTrouble catch (trouble) {
      // The record has it all the same.
      logDetails(trouble);
    }
  }

  int _asked = 0;

  bool get _isBusy => _toasts.shown != null && _toasts.shown != _own;

  Future<void> _say() async {
    if (_isClosed || _isBusy || _deeds.length == _told) return;
    final deed = _deeds.last;
    final count = _deeds.length;
    final said = count == 1 ? await _sentence(deed) : null;
    // What came meanwhile says it with this one.
    if (_isClosed || _isBusy || _deeds.length != count) return;
    // Before the listener below hears of it.
    _told = count;
    _own = null;
    _isSaying = true;
    if (said != null) {
      _toasts.show(said, [('Undo', () => unawaited(_ledger.change(TakeBack(deed.batchId!))))]);
    } else {
      final names = {for (final deed in _deeds) deed.agentName};
      final ids = {for (final deed in _deeds) deed.agentId};
      _toasts.show('${listed([...names])} made ${counted(count, 'change')}', [
        (
          'Show them',
          () => _places.open(AgentsPlace(kind: AgentDeedKind.write, of: ids.singleOrNull)),
        ),
      ]);
    }
    _isSaying = false;
    _own = _toasts.shown;
  }

  bool _isSaying = false;

  void _onToast() {
    if (_isSaying || _toasts.shown == _own && _own != null) return;
    if (_own != null) {
      _own = null;
      _deeds.removeRange(0, _told);
      _told = 0;
    }
    // Whoever took the last one away may say something at once.
    if (_toasts.shown == null && _deeds.isNotEmpty) scheduleMicrotask(() => unawaited(_say()));
  }

  /// What it did to a transaction, in words.
  Future<String> _sentence(AgentDeed deed) async {
    final AgentDeed(:agentName, :entryIds, :batchId) = deed;
    if (entryIds.isNotEmpty) {
      final detail = await _ledger.ask(TransactionDetailQuery(entryIds.first, today: today()));
      if (detail?.byAgent case final change? when change.batchId == batchId) {
        return byAgentInWords(change);
      }
    }
    return '$agentName made a change';
  }

  void close() {
    _isClosed = true;
    _toasts.removeListener(_onToast);
  }
}
