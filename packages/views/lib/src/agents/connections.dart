import 'dart:convert';
import 'dart:math';

import 'package:agents/agents.dart';
import 'package:ledger/ledger.dart';

import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/words.dart' show listed;
import 'deeds.dart';

/// An AI app that the person let into this ledger, on this device only. Each ledger has its own.
class Agent {
  const Agent({
    required this.id,
    required this.name,
    required this.access,
    required this.accounts,
    required this.monthsBack,
    required this.until,
    required this.since,
    required this.changed,
    this.lastSeen,
  });
  final String id;

  /// What the person calls it. Nothing proves that it is that app.
  final String name;
  final Set<AgentAccess> access;

  /// The accounts it can see, as the ledger calls them now. Null is all, also those that come later.
  ///
  /// Names can go to other accounts, so what is kept is the permanent id of each.
  final Set<String>? accounts;

  /// How many months before today it can see. Null is all.
  final int? monthsBack;

  /// When its access ends. Null is never.
  final DateTime? until;

  /// When it was connected.
  final DateTime since;

  /// When the person last said what it may do.
  final DateTime changed;

  /// When it last asked for something. Null if it never did.
  final DateTime? lastSeen;

  bool isOver(DateTime now) => until != null && !now.isBefore(until!);

  /// Whether it sees everything, so that totals are those of the app.
  bool get isUnlimited => accounts == null && monthsBack == null;

  /// The first day that it can see. Null is all.
  Day? firstDay(Day today) => switch (monthsBack) {
    null => null,
    final months => _monthsBefore(today, months),
  };

  static Day _monthsBefore(Day day, int months) {
    final start = day.start;
    final all = start.year * 12 + start.month - 1 - months;
    final year = all ~/ 12, month = all % 12 + 1;
    return Day(year, month, min(start.day, DateTime.utc(year, month + 1, 0).day));
  }

  /// The same with something else allowed.
  Agent having({
    Set<AgentAccess>? access,
    (Set<String>?,)? accounts,
    (int?,)? monthsBack,
    (DateTime?,)? until,
  }) => Agent(
    id: id,
    name: name,
    access: access ?? this.access,
    accounts: accounts == null ? this.accounts : accounts.$1,
    monthsBack: monthsBack == null ? this.monthsBack : monthsBack.$1,
    until: until == null ? this.until : until.$1,
    since: since,
    changed: changed,
    lastSeen: lastSeen,
  );

  /// Whether this can see or do anything that [other] can't, which the device has to ask about first.
  bool isMoreThan(Agent other, DateTime now) =>
      !other.access.containsAll(access) ||
      (other.accounts != null && (accounts == null || !other.accounts!.containsAll(accounts!))) ||
      (other.monthsBack != null && (monthsBack == null || monthsBack! > other.monthsBack!)) ||
      (other.until != null && (until == null || until!.isAfter(other.until!))) ||
      (other.isOver(now) && !isOver(now));

  Map<String, Object?> _toFields(Ledger ledger, String key, DateTime changed) => {
    'name': name,
    'key': key,
    'access': [
      for (final one in AgentAccess.values)
        if (access.contains(one)) one.name,
    ],
    'accounts': accounts == null ? null : ledger.idsOfAccounts(accounts!).toList(),
    'monthsBack': monthsBack,
    'until': until?.millisecondsSinceEpoch,
    'since': since.millisecondsSinceEpoch,
    'changed': changed.millisecondsSinceEpoch,
  };

  static Agent _of(Ledger ledger, String id, Map<String, Object?> fields, {DateTime? lastSeen}) =>
      Agent(
        id: id,
        name: fields['name']! as String,
        access: {
          for (final name in fields['access']! as List)
            // A newer version can have kept one that isn't known here.
            ?AgentAccess.values.asNameMap()[name],
        },
        accounts: switch (fields['accounts']) {
          final List<Object?> ids => ledger.accountsWithIds(ids.cast<String>().toSet()),
          _ => null,
        },
        monthsBack: fields['monthsBack'] as int?,
        until: _time(fields['until']),
        since: _time(fields['since'])!,
        changed: _time(fields['changed'])!,
        lastSeen: lastSeen,
      );
  static DateTime? _time(Object? kept) =>
      kept == null ? null : DateTime.fromMillisecondsSinceEpoch(kept as int);
}

const _kind = 'agent';

/// The agent with this [id]. Null if it was disconnected.
Agent? agentOf(Ledger ledger, String id) => switch (ledger.local.get(_kind, id)) {
  null => null,
  final fields => Agent._of(ledger, id, fields),
};

/// Those that are connected, the first one first.
class AgentsQuery extends LedgerQuery<List<Agent>> {
  const AgentsQuery({this.seen = 0});

  /// Another number after each question of an agent, which is no change of the ledger.
  final int seen;
  @override
  Object? get given => seen;
  @override
  bool get isQuick => true;

  @override
  List<Agent> answer(LedgerNow now) => [
    for (final MapEntry(key: id, value: fields) in now.ledger.local.all(_kind).entries)
      Agent._of(now.ledger, id, fields, lastSeen: lastSeenOf(now.ledger, id)),
  ]..sort((a, b) => a.since.compareTo(b.since));
}

/// The secret of each agent by its id, with which it and the app show each other who they are.
/// Nothing on screen has them.
class AgentKeysQuery extends LedgerQuery<Map<String, String>> {
  const AgentKeysQuery();
  @override
  Map<String, String> answer(LedgerNow now) => {
    for (final MapEntry(key: id, value: fields) in now.ledger.local.all(_kind).entries)
      id: fields['key']! as String,
  };
}

/// A new agent, and the [key] that it has to be given. The app shows that only once.
typedef AgentConnected = ({Agent agent, String key});

/// Lets an agent in, to what is in [access]. It sees the last [monthsBack] months until the person allows
/// it more.
class ConnectAgent extends LedgerChange<AgentConnected> {
  const ConnectAgent(
    this.name, {
    required this.at,
    this.access = const {AgentAccess.totals},
    this.accounts,
    this.days = 30,
  });
  final String name;
  final DateTime at;
  final Set<AgentAccess> access;

  /// As in [Agent.accounts].
  final Set<String>? accounts;

  /// When its access ends, from [at] on.
  final int days;
  static const monthsBack = 12;

  @override
  AgentConnected make(LedgerNow now, void Function(Object) tell) {
    final name = this.name.trim();
    if (!isAgentName(name)) {
      throw const LedgerTrouble('Give it a name of up to $longestAgentName letters.');
    }
    final all = now.ledger.local.all(_kind).values;
    if (all.any((other) => (other['name']! as String).toLowerCase() == name.toLowerCase())) {
      throw LedgerTrouble('Another one is called $name already, so give it another name.');
    }
    final agent = Agent(
      id: IdMaker().next(),
      name: name,
      access: access,
      accounts: accounts,
      monthsBack: monthsBack,
      until: at.add(Duration(days: days)),
      since: at,
      changed: at,
    );
    final random = Random.secure();
    final key = base64Url
        .encode([for (var i = 0; i < 32; i++) random.nextInt(256)])
        .replaceAll('=', '');
    writeDown(now.ledger, agent, at, AgentNote('You connected it', given: _allowedIn(now, agent)));
    now.ledger.local.put(_kind, {agent.id: agent._toFields(now.ledger, key, at)});
    return (agent: agent, key: key);
  }

  /// Such as “Totals and Add entries, in all accounts, for the last 12 months and until 2031-01-15”.
  static String _allowedIn(LedgerNow now, Agent agent) {
    final Agent(:access, :accounts, :until!) = agent;
    final what = [
      for (final one in AgentAccess.values)
        if (access.contains(one)) '“${one.title}”',
    ];
    return '${what.isEmpty ? 'Nothing' : listed(what)}, in '
        '${accounts == null ? 'all accounts' : listed([for (final one in accounts) now.names.of(one)])}, '
        'for the last $monthsBack months and until ${Day(until.year, until.month, until.day).iso}';
  }
}

/// Allows an agent what [agent] has, instead of what it had. The app asks the person who they are first
/// if that is more: see [Agent.isMoreThan].
class ChangeAgent extends LedgerChange<Agent> {
  const ChangeAgent(this.agent, {required this.at});
  final Agent agent;
  final DateTime at;

  @override
  Agent make(LedgerNow now, void Function(Object) tell) {
    final local = now.ledger.local, kept = local.get(_kind, agent.id);
    if (kept == null) throw _gone;
    final before = Agent._of(now.ledger, agent.id, kept);
    for (final what in _differences(before, agent, now)) {
      writeDown(now.ledger, before, at, AgentNote(what));
    }
    local.put(_kind, {agent.id: agent._toFields(now.ledger, kept['key']! as String, at)});
    return agent;
  }

  static Iterable<String> _differences(Agent before, Agent after, LedgerNow now) sync* {
    for (final one in AgentAccess.values) {
      final isOn = after.access.contains(one);
      if (isOn != before.access.contains(one)) {
        yield 'You turned ${isOn ? 'on' : 'off'} “${one.title}”';
      }
    }
    final (accounts, accountsBefore) = (after.accounts, before.accounts);
    if ((accounts == null) != (accountsBefore == null) ||
        (accounts != null &&
            (accounts.length != accountsBefore!.length || !accounts.containsAll(accountsBefore)))) {
      yield accounts == null
          ? 'You let it see all accounts'
          : accounts.isEmpty
          ? 'You let it see no account'
          : 'You let it see only ${[for (final one in accounts) now.names.of(one)].join(', ')}';
    }
    if (after.monthsBack != before.monthsBack) {
      yield switch (after.monthsBack) {
        null => 'You let it see all years',
        final months => 'You let it see the last $months months',
      };
    }
    if (after.until != before.until) {
      yield switch (after.until) {
        null => 'You let it in until you disconnect it',
        final until => 'You let it in until ${Day(until.year, until.month, until.day).iso}',
      };
    }
  }
}

/// Lets an agent in no more. What it did stays in the record.
class DisconnectAgent extends LedgerChange<void> {
  const DisconnectAgent(this.id, {required this.at});
  final String id;
  final DateTime at;

  @override
  void make(LedgerNow now, void Function(Object) tell) {
    final agent = agentOf(now.ledger, id);
    if (agent == null) return;
    // The other way round it could stay connected because the record can't be written.
    now.ledger.local.put(_kind, {id: null});
    writeDown(now.ledger, agent, at, const AgentNote('You disconnected it'));
  }
}

const _gone = LedgerTrouble('It isn’t connected any more.');
