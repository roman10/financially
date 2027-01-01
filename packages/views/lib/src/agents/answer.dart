import 'dart:convert';

import 'package:agents/agents.dart';
import 'package:ledger/ledger.dart';

import '../ledger/export.dart';
import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'arguments.dart';
import 'bank_files.dart';
import 'changes.dart';
import 'connections.dart';
import 'deeds.dart';
import 'given.dart';
import 'refused.dart';
import 'sight.dart';
import 'totals.dart';
import 'transactions.dart';

/// What an agent gets.
class AgentAnswer {
  const AgentAnswer(this.text, {this.isRefused = false, this.asksPerson = false});

  /// JSON, or a plain sentence if [isRefused], which the agent passes on to the person.
  final String text;
  final bool isRefused;

  /// Nothing was given yet, because the person has to agree on their screen. Then ask once more with
  /// [AnswerAgent.isAgreed].
  final bool asksPerson;
}

/// Does what an agent asks for, if the person allows that, and writes it down first.
///
/// It is a change also if it only reads, because of the record.
class AnswerAgent extends LedgerChange<AgentAnswer> {
  const AnswerAgent(
    this.agentId,
    this.tool,
    this.arguments, {
    required this.at,
    required this.today,
    required this.isLocked,
    required this.areHidden,
    this.isAgreed,
  });
  final String agentId;
  final AgentTool tool;

  /// As the agent sent them, so nothing about them is sure.
  final Map<String, Object?> arguments;
  final DateTime at;
  final Day today;

  /// Whether the app is locked, and whether it hides amounts on screen. Only the first keeps
  /// anything from agents.
  final bool isLocked, areHidden;

  /// What the person said to [AgentAnswer.asksPerson]. Null if they weren't asked.
  final bool? isAgreed;

  /// How long the person has agreed for once they did, so that an agent can get all parts of an export.
  static const agreedFor = Duration(minutes: 10);

  /// Amounts are exact, whatever a screen hides.
  @override
  AgentAnswer make(LedgerNow now, void Function(Object) tell) => Money.exactly(() => _answer(now));

  AgentAnswer _answer(LedgerNow now) {
    final agent = agentOf(now.ledger, agentId);
    if (agent == null) {
      throw const LedgerTrouble('This app isn’t connected to Pursefolk any more.');
    }
    _endFalseAgreement(now.ledger, agent);
    if (isTooMuch(now.ledger, agent, at)) {
      writeDown(now.ledger, agent, at, tooMuch);
      return const AgentAnswer(
        'That was too much for one day, so ask again tomorrow. The person can also let you go on by '
        'changing what you may do in Pursefolk.',
        isRefused: true,
      );
    }
    final Wanted wanted;
    try {
      _checkAccess(agent);
      final asked = Arguments.checked(tool, arguments), sight = Sight.of(now, agent, today);
      if (tool == AgentTool.suggestCategory) {
        final suggestion = suggestCategory(sight, asked, agent);
        return now.ledger.together(() => _suggest(now, agent, suggestion));
      }
      if (!tool.isChange) {
        if (tool == AgentTool.exportLedger && !_mayExport(now, agent)) {
          return const AgentAnswer(
            'The person has to agree to this on their screen first.',
            asksPerson: true,
          );
        }
        final Given(:text, :what, :entryIds) = _read(agent, sight, asked);
        writeDown(
          now.ledger,
          agent,
          at,
          _note(now, AgentDeedKind.read, what, needed: _neededBy(agent), entryIds: entryIds),
        );
        return AgentAnswer(text);
      }
      wanted = switch (tool) {
        AgentTool.fileTransaction => fileTransaction(sight, asked, agent),
        _ => addEntry(sight, asked),
      };
    } on Refused catch (refused) {
      final Refused(:why, :tell, :needed) = refused;
      writeDown(now.ledger, agent, at, _note(now, AgentDeedKind.refused, why, needed: needed));
      return AgentAnswer(tell, isRefused: true);
    } catch (_) {
      const why = 'Something went wrong in Pursefolk, so it got nothing.';
      writeDown(now.ledger, agent, at, _note(now, AgentDeedKind.refused, why));
      rethrow;
    }
    return _change(now, agent, wanted);
  }

  void _checkAccess(Agent agent) {
    if (agent.isOver(at)) {
      throw const Refused(
        'Its time is over.',
        tell: 'Your time with this ledger is over. The person can let you in for longer in Pursefolk.',
      );
    }
    if (isLocked && !agent.access.contains(AgentAccess.whileLocked)) {
      throw Refused(
        'Pursefolk was locked.',
        tell:
            'Pursefolk is locked. The person has to unlock it, or turn on '
            '“${AgentAccess.whileLocked.title}” for you there.',
        needed: AgentAccess.whileLocked,
      );
    }
    if (!tool.isAllowedBy(agent.access)) {
      final needed = _neededBy(agent)!;
      throw Refused(
        '“${needed.title}” is off for it.',
        tell:
            'The person hasn’t allowed this. They would have to turn on “${needed.title}” for you in '
            'Pursefolk.',
        needed: needed,
      );
    }
  }

  AgentAccess? _neededBy(Agent agent) => tool.neededOf(agent.access);

  Given _read(Agent agent, Sight sight, Arguments asked) {
    final withFiles = agent.access.contains(AgentAccess.files);
    return switch (tool) {
      AgentTool.getAccess => _access(agent, sight),
      AgentTool.getNetWorth => netWorth(sight, asked),
      AgentTool.getCashFlow => cashFlow(sight, asked),
      AgentTool.getInvestments => investments(sight),
      AgentTool.listCategories => namesOfAll(sight),
      AgentTool.findTransactions => findTransactions(
        sight,
        asked,
        withFiles: withFiles,
        agentId: agent.id,
      ),
      AgentTool.getTransaction => oneTransaction(
        sight,
        asked,
        withFiles: withFiles,
        agentId: agent.id,
      ),
      AgentTool.listFiles => listFiles(sight),
      AgentTool.readFile => readFile(sight, asked),
      AgentTool.exportLedger => _export(sight, asked),
      AgentTool.suggestCategory ||
      AgentTool.fileTransaction ||
      AgentTool.addEntry => throw StateError('It isn’t only read.'),
    };
  }

  AgentNote _note(
    LedgerNow now,
    AgentDeedKind kind,
    String given, {
    AgentAccess? needed,
    List<String> entryIds = const [],
    String? batchId,
  }) => AgentNote(
    tool.title,
    kind: kind,
    asked: askedIn(tool, arguments, called: (id) => _called(now, id)),
    given: given,
    needed: needed,
    entryIds: entryIds,
    batchId: batchId,
    wereHidden: areHidden,
  );

  /// What the person knows a transaction or a file by. It is only for the record: the agent doesn't hear
  /// whether there is one.
  static String? _called(LedgerNow now, String id) => switch (now.ledger.entry(id)) {
    final Transaction entry when now.titleOf(entry).isNotEmpty =>
      '${now.titleOf(entry)} on ${entry.day.iso}',
    _ => switch (now.ledger.changes.get('file', id)?.fields['name']) {
      final String name => name.split('/').last,
      _ => null,
    },
  };

  // ---- Suggestions

  /// It is written down first here too, and neither stays without the other.
  AgentAnswer _suggest(LedgerNow now, Agent agent, Wanted suggestion) {
    AgentNote note(String given) => _note(
      now,
      AgentDeedKind.suggest,
      given,
      needed: _neededBy(agent),
      entryIds: suggestion.entryIds,
    );
    final n = writeDown(now.ledger, agent, at, note('Not finished'));
    final Given(:text, :what) = suggestion.make();
    writeMore(now.ledger, agent, n, note(what));
    return AgentAnswer(text);
  }

  // ---- Changes

  AgentAnswer _change(LedgerNow now, Agent agent, Wanted wanted) {
    final Wanted(:make, :entryIds) = wanted;
    AgentNote note(String given, {List<String>? ids, String? batchId}) => _note(
      now,
      AgentDeedKind.write,
      given,
      needed: _neededBy(agent),
      entryIds: ids ?? entryIds,
      batchId: batchId,
    );
    final n = writeDown(now.ledger, agent, at, note('Not finished'));
    final Given done;
    try {
      // Without what the record says about it, it can't stay changed.
      done = now.ledger.together(() {
        final done = now.ledger.changes.byAgent(agent.name, make);
        writeMore(now.ledger, agent, n, note(done.what, ids: done.entryIds, batchId: done.batchId));
        return done;
      });
    } catch (e, stack) {
      writeMore(
        now.ledger,
        agent,
        n,
        note('It wasn’t done: ${LedgerTrouble.from(e, stack).message}'),
      );
      return const AgentAnswer(
        'Pursefolk couldn’t do that, so nothing was changed.',
        isRefused: true,
      );
    }
    return AgentAnswer(done.text);
  }

  // ---- What it may do

  Given _access(Agent agent, Sight sight) {
    final Agent(:access, :accounts, :until) = agent;
    return Given({
      'connected_as': agent.name,
      'allowed': [
        for (final one in AgentAccess.values)
          if (access.contains(one)) {'what': one.title, 'about': one.about},
      ],
      'not_allowed': [
        for (final one in AgentAccess.values)
          if (!access.contains(one)) {'what': one.title, 'about': one.about},
      ],
      'tools': [
        for (final tool in AgentTool.values)
          if (tool.isAllowedBy(access)) tool.id,
      ],
      'accounts': accounts == null
          ? 'all'
          : [
              for (final account in sight.namedAccounts)
                if (accounts.contains(account)) sight.names.of(account),
            ],
      'since': agent.firstDay(today)?.iso ?? 'the start',
      'until': until?.toIso8601String() ?? 'the person disconnects you',
      'today': today.iso,
      'notes': [
        'Only the person can change this, in Pursefolk.',
        if (access.contains(AgentAccess.export) && !agent.isUnlimited) _notWhole,
      ],
    }, 'What it may do, and until when');
  }

  // ---- The whole ledger

  static const _notWhole =
      'The whole ledger is only for an app that may see all accounts and all years. The person can '
      'change that in Pursefolk.';

  /// Whether the person agreed, now or a moment ago. False if they have to be asked.
  ///
  /// Throws a [Refused] if they said no, or if what they allowed wouldn't let it have the whole ledger
  /// anyway.
  bool _mayExport(LedgerNow now, Agent agent) {
    if (!agent.isUnlimited) {
      throw const Refused(
        'It doesn’t see all accounts and all years, and the export has all of them.',
        tell: _notWhole,
      );
    }
    switch (isAgreed) {
      case true:
        // It always stays in the record, whatever the agent reads after it.
        writeDown(now.ledger, agent, at, const AgentNote(_agreed));
        return true;
      case false:
        writeDown(now.ledger, agent, at, const AgentNote(_declined));
        throw _notAgreed;
      case null:
        return _hasAgreed(now.ledger);
    }
  }

  static const _agreed = 'You agreed that it gets the whole ledger';

  /// Also if they were away, or the app was locked.
  static const _declined = 'You didn’t agree that it gets the whole ledger';
  static const _notAgreed = Refused(
    'Nobody agreed to it on screen.',
    tell: 'The person didn’t agree on their screen. Don’t ask again unless they tell you to.',
  );

  /// How long the person isn’t asked again after that, so that no agent can wear them down.
  static const quietFor = Duration(minutes: 2);

  /// Whether the last thing that the person did about this agent was to agree, not long ago. The record
  /// says so, which no agent can write in. Throws a [Refused] if they just didn’t.
  bool _hasAgreed(Ledger ledger) {
    final last = ledger.agentRecord
        .latest(limit: 1, connection: agentId, kind: AgentDeedKind.access.name)
        .firstOrNull;
    if (last == null) return false;
    if (last.fields['what'] == _declined) {
      if (last.time.isAfter(at.subtract(quietFor)) && !last.time.isAfter(at)) throw _notAgreed;
      return false;
    }
    if (last.fields['what'] != _agreed) return false;
    return !last.time.isBefore(at.subtract(agreedFor));
  }

  /// Ends what the person agreed to at a time that hasn’t come yet. Somebody has put the clock back since,
  /// and it would count again once that time comes.
  void _endFalseAgreement(Ledger ledger, Agent agent) {
    final last = ledger.agentRecord
        .latest(limit: 1, connection: agentId, kind: AgentDeedKind.access.name)
        .firstOrNull;
    if (last == null || last.fields['what'] != _agreed || !last.time.isAfter(at)) return;
    writeDown(ledger, agent, at, const AgentNote('What you agreed to ended, as the clock changed'));
  }

  Given _export(Sight sight, Arguments asked) {
    final lines = const LineSplitter().convert(const ExportQuery().answer(sight.app));
    final from = asked.number('from_line');
    if (from > lines.length) throw Refused('It only has ${counted(lines.length, 'line')}.');
    final some = lines.skip(from - 1).take(asked.number('lines')).toList();
    final to = from + some.length - 1;
    return Given({
      'lines': {'from': from, 'to': to, 'of': lines.length},
      if (to < lines.length) 'next': 'There is more. Ask again with from_line ${to + 1}.',
      'beancount': some.join('\n'),
    }, 'Lines $from to $to of ${lines.length} of the whole ledger');
  }
}
