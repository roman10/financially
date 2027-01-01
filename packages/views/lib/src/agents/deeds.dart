import 'dart:convert';

import 'package:agents/agents.dart';
import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../review/alike.dart' show monthsToAsk;
import '../shared/message.dart';
import '../shared/words.dart' show counted;
import 'connections.dart';
import 'suggestions.dart';

/// What an agent did, or what was done about it.
enum AgentDeedKind {
  read('Read'),
  write('Changed'),

  /// It suggested what a transaction was for, which files nothing.
  suggest('Suggested'),
  refused('Refused'),

  /// The person connected it, or changed what it may do.
  access('Access');

  const AgentDeedKind(this.title);
  final String title;
}

/// A line of the record.
class AgentDeed {
  const AgentDeed({
    required this.n,
    required this.time,
    required this.agentId,
    required this.agentName,
    required this.kind,
    required this.what,
    this.asked = '',
    this.given = '',
    this.needed,
    this.entryIds = const [],
    this.batchId,
    this.canUndo = false,
    this.wereHidden = false,
  });

  /// Its number. Newer ones are higher.
  final int n;
  final DateTime time;
  final String agentId;

  /// What the person called it then.
  final String agentName;
  final AgentDeedKind kind;

  /// In a few words, such as “Find transactions”.
  final String what;

  /// What exactly it asked for, such as “category: Eating out, from: 2026-11-01”. Can be empty.
  final String asked;

  /// Which data it got, such as “14 transactions: days, payees and amounts”. For something refused, why.
  final String given;

  /// What the person has to allow for that. Null if nothing.
  final AgentAccess? needed;

  /// The entries that it was given or that it changed.
  final List<String> entryIds;

  /// What it changed, and whether that can still be taken back.
  final String? batchId;
  final bool canUndo;

  /// Whether amounts were hidden on screen then, which doesn't hide them from agents.
  final bool wereHidden;
}

/// What goes into the record.
class AgentNote {
  const AgentNote(
    this.what, {
    this.kind = AgentDeedKind.access,
    this.asked = '',
    this.given = '',
    this.needed,
    this.entryIds = const [],
    this.batchId,
    this.wereHidden = false,
  });
  final AgentDeedKind kind;
  final String what, asked, given;
  final AgentAccess? needed;
  final List<String> entryIds;
  final String? batchId;
  final bool wereHidden;

  Map<String, Object?> _toFields(Agent agent) => {
    'name': agent.name,
    'what': what,
    if (asked.isNotEmpty) 'asked': asked,
    if (given.isNotEmpty) 'given': given,
    'needed': ?needed?.name,
    if (entryIds.isNotEmpty) 'entries': entryIds,
    'batch': ?batchId,
    if (wereHidden) 'hidden': true,
  };
}

/// Writes something down about [agent], and returns its number for [writeMore].
///
/// **It comes before anything leaves the ledger or changes in it.** If it throws, the agent gets nothing.
int writeDown(Ledger ledger, Agent agent, DateTime at, AgentNote note) {
  if (note.kind == AgentDeedKind.refused) return _writeRefusal(ledger, agent, at, note);
  final n = ledger.agentRecord.add(
    time: at,
    connection: agent.id,
    kind: note.kind.name,
    fields: note._toFields(agent),
  );
  // Not each time, because it looks at everything of that agent.
  if (n % 100 == 0) _keepSmall(ledger, agent, at);
  return n;
}

/// How often an agent can read and change something in a day. Nobody needs to read more often, and all that
/// is waiting in Review can be filed. Without a limit, one could fill the ledger's file, or ask until the
/// oldest things that it did have to go.
const mostInADay = {
  AgentDeedKind.read: 2000,
  AgentDeedKind.write: 10000,
  AgentDeedKind.suggest: 10000,
};

/// How often it can be refused in a day for different reasons before that is one line.
const _mostRefused = 1000;

/// How much the record keeps of what an agent read, and as much of what it was refused, in characters.
/// That is at least several days of nothing but the longest answers, and usually years.
const _mostKept = 32 << 20;

/// Whether an agent has asked too often, so that it gets nothing now. The person can let it go on by
/// changing what it may do.
bool isTooMuch(Ledger ledger, Agent agent, DateTime at) => mostInADay.entries.any(
  (most) => ledger.agentRecord.hasBetween(
    _dayBefore(agent, at),
    at,
    most.value,
    connection: agent.id,
    kind: most.key.name,
  ),
);

DateTime _dayBefore(Agent agent, DateTime at) {
  final day = at.subtract(const Duration(days: 1)), changed = agent.changed;
  return changed.isAfter(day) && !changed.isAfter(at) ? changed : day;
}

/// The note about an agent for which [isTooMuch] is true.
const tooMuch = AgentNote(
  'Too many questions',
  kind: AgentDeedKind.refused,
  given: 'It asked too often in one day, so it got nothing.',
);

/// Writes down that an agent got nothing. An agent can try the same again and again, for example while
/// the app is locked, so what it was refused before for the same reason is one line with it.
int _writeRefusal(Ledger ledger, Agent agent, DateTime at, AgentNote note) {
  final record = ledger.agentRecord, kind = AgentDeedKind.refused.name;
  final last = record.latest(limit: 1, connection: agent.id, kind: kind).firstOrNull;
  final isMany = record.hasBetween(
    _dayBefore(agent, at),
    at,
    _mostRefused,
    connection: agent.id,
    kind: kind,
  );
  final fields = (isMany ? tooMuch : note)._toFields(agent);
  if (last != null && !last.time.isAfter(at)) {
    final before = {...last.fields}..removeWhere((key, _) => key == 'times' || key == 'last');
    if (jsonEncode(before) == jsonEncode(fields)) {
      record.complete(last.n, {
        ...fields,
        'times': (last.fields['times'] as int? ?? 1) + 1,
        'last': at.millisecondsSinceEpoch,
      });
      return last.n;
    }
  }
  return record.add(time: at, connection: agent.id, kind: kind, fields: fields);
}

/// Takes the oldest things that an agent read or was refused out of the record if they are too much, and
/// says so there. What it changed, what it was allowed and that it got the whole ledger always stays.
void _keepSmall(Ledger ledger, Agent agent, DateTime at) {
  for (final (kind, what) in [
    (AgentDeedKind.read, 'things that it read'),
    (AgentDeedKind.suggest, 'things that it suggested'),
    (AgentDeedKind.refused, 'things that it was refused'),
  ]) {
    final gone = ledger.agentRecord.trim(connection: agent.id, kind: kind.name, most: _mostKept);
    if (gone case (:final count, :final last)?) {
      final day = Day(last.year, last.month, last.day).iso;
      writeDown(
        ledger,
        agent,
        at,
        AgentNote(
          'The $count oldest $what, up to $day, were taken out of the record to save space',
        ),
      );
    }
  }
}

/// Puts [note] in place of what [writeDown] wrote, once it is known what came of it.
void writeMore(Ledger ledger, Agent agent, int n, AgentNote note) =>
    ledger.agentRecord.complete(n, note._toFields(agent));

/// When the agent with this id last asked for something.
DateTime? lastSeenOf(Ledger ledger, String id) =>
    [
          for (final kind in AgentDeedKind.values)
            if (kind != AgentDeedKind.access)
              ...ledger.agentRecord.latest(limit: 1, connection: id, kind: kind.name),
        ]
        .map((one) => _again(one.fields)?.last ?? one.time)
        .fold(null, (last, time) => last == null || time.isAfter(last) ? time : last);

/// How often the same was refused, and when for the last time. Null if it was only once.
({int times, DateTime last})? _again(Map<String, Object?> fields) => switch (fields) {
  {'times': final int times, 'last': final int last} => (
    times: times,
    last: DateTime.fromMillisecondsSinceEpoch(last),
  ),
  _ => null,
};

/// The record, newest first, as far as the filter goes.
class AgentDeedsQuery extends LedgerQuery<List<AgentDeed>> {
  const AgentDeedsQuery({this.agentId, this.kind, this.limit = 100, this.seen = 0});
  final String? agentId;
  final AgentDeedKind? kind;
  final int limit;

  /// As in [AgentsQuery].
  final int seen;
  @override
  Object? get given => (agentId, kind, limit, seen);

  @override
  List<AgentDeed> answer(LedgerNow now) {
    final all = now.ledger.agentRecord.latest(limit: limit, connection: agentId, kind: kind?.name);
    final undone = all.any((one) => one.fields['batch'] != null)
        ? undoneBatches(now.ledger)
        : const <String>{};
    return [
      for (final AgentRecorded(:n, :time, :connection, :kind, :fields) in all)
        AgentDeed(
          n: n,
          time: time,
          agentId: connection,
          agentName: fields['name']! as String,
          kind: AgentDeedKind.values.byName(kind),
          what: fields['what']! as String,
          asked: fields['asked'] as String? ?? '',
          given: [
            ?fields['given'] as String?,
            if (_again(fields) case (:final times, :final last)?)
              'It asked for this $times times, the last on ${Day(last.year, last.month, last.day).iso}.',
          ].join(' '),
          needed: AgentAccess.values.asNameMap()[fields['needed']],
          entryIds: [...?(fields['entries'] as List?)?.cast<String>()],
          batchId: fields['batch'] as String?,
          canUndo: fields['batch'] != null && !undone.contains(fields['batch']),
          wereHidden: fields['hidden'] == true,
        ),
    ];
  }
}

/// The batches that were taken back and not brought back since.
Set<String> undoneBatches(Ledger ledger) {
  final undone = <String>{};
  for (final Batch(:id, :undoes) in ledger.changes.log(withChanges: false)) {
    if (undoes != null && !undone.contains(id)) undone.add(undoes);
  }
  return undone;
}

/// The batches in which an agent changed something that no person has changed since, the newest first.
List<String> _stillBy(Ledger ledger, String agentId) {
  final all = ledger.agentRecord.latest(
    limit: _all,
    connection: agentId,
    kind: AgentDeedKind.write.name,
  );
  if (all.isEmpty) return const [];
  final undone = undoneBatches(ledger), left = ledger.changes.leftByAgents('entry');
  return [
    for (final AgentRecorded(:fields) in all)
      if (fields['batch'] case final String batch when !undone.contains(batch))
        if ((fields['entries'] as List?)?.any(left.contains) ?? false) batch,
  ];
}

const _all = 1 << 40;

/// How many suggestions of an agent wait in Review, and how many of its changes are still as it made
/// them, so that [TakeBackAll] would undo them.
typedef AgentWork = ({int suggested, int changed});

class AgentWorkQuery extends LedgerQuery<AgentWork> {
  const AgentWorkQuery(this.agentId, {this.seen = 0});
  final String agentId;

  /// As in [AgentsQuery].
  final int seen;
  @override
  Object? get given => (agentId, seen);

  @override
  AgentWork answer(LedgerNow now) {
    final all = Suggested.of(now);
    return (
      suggested: all.isEmpty
          ? 0
          : [
              for (final toAsk in monthsToAsk(now).values)
                for (final group in toAsk.alike)
                  if (group.by != null)
                    for (final question in group.questions)
                      if (all[question.about.entry.id]?.agentId == agentId) question,
            ].length,
      changed: _stillBy(now.ledger, agentId).length,
    );
  }
}

/// Takes back all that an agent changed, but for what a person has changed since.
class TakeBackAll extends LedgerChange<Message> {
  const TakeBackAll(this.agentId);
  final String agentId;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger) = now;
    final batches = _stillBy(ledger, agentId);
    if (batches.isEmpty) return const Message('There was nothing left to take back');
    ledger.together(() {
      batches.forEach(ledger.undo);
      ledger.settle();
    });
    return Message('Took back ${counted(batches.length, 'change')}');
  }
}

/// Empties the record of this device. What agents changed stays in the history of the ledger.
class ClearAgentRecord extends LedgerChange<void> {
  const ClearAgentRecord();
  @override
  void make(LedgerNow now, void Function(Object) tell) => now.ledger.agentRecord.clear();
}
