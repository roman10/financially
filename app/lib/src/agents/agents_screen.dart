import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/key_list.dart';
import '../parts/sheet.dart';
import '../safety/allow.dart';
import '../screen.dart';
import 'agent_pane.dart';
import 'connect_sheet.dart';
import 'deed_pane.dart';
import 'use_picker.dart';
import 'use_start.dart';
import 'words.dart';

/// The AI apps that may ask about this ledger, what each may do, and the record of what they did.
class AgentsScreen extends StatefulWidget {
  const AgentsScreen(this.place, {super.key});
  final AgentsPlace place;

  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  late final App _app = App.of(context);
  late final _agents = _app.agents!;

  /// When the person last showed here that it is them, so that turning on three things doesn't ask three
  /// times.
  DateTime? _agreedAt;
  static const _countsFor = Duration(minutes: 2);

  Future<bool> _mayGiveMore({required String reason, required String action}) async {
    final since = _agreedAt == null ? null : _agents.now().difference(_agreedAt!);
    if (since != null && !since.isNegative && since < _countsFor) return true;
    final may = await mayGiveAway(
      context,
      reason: reason,
      risk: 'An AI app passes on what it gets, usually to the company behind it.',
      action: action,
      switcher: _app.switcher,
    );
    if (may) _agreedAt = _agents.now();
    return may;
  }

  /// Asks what for first, unless that is [chosen] already.
  Future<void> _connect([ChosenUses? chosen]) async {
    final agent = await connectAgent(
      context,
      chosen: chosen,
      mayGiveMore: () => _mayGiveMore(reason: 'connect an AI app', action: 'Connect it'),
    );
    if (agent != null && mounted) _app.places.replace(AgentsPlace(agentId: agent.id));
  }

  Future<void> _clear() async {
    final asking = showSheet<bool>(
      Navigator.of(context),
      (context) => Sheet(
        title: 'Clear the record?',
        text:
            'You can’t see any more what AI apps asked for, and it can’t be brought back. What they '
            'changed stays in your ledger.',
        actions: [
          const CancelButton(autofocus: true),
          Button('Clear it', onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    if (await (_app.switcher?.whileSheet(asking) ?? asking) ?? false) await _agents.clearRecord();
  }

  void _filter({required String? of, required AgentDeedKind? kind}) {
    final AgentsPlace(:agentId, :deed) = widget.place;
    _app.places.replace(AgentsPlace(agentId: agentId, deed: deed, of: of, kind: kind));
  }

  void _choose({String? agentId, int? deed}) {
    final AgentsPlace(:of, :kind, :count) = widget.place;
    _app.places.replace(
      AgentsPlace(agentId: agentId, deed: deed, of: of, kind: kind, count: count),
    );
  }

  void _showOlder() {
    final AgentsPlace(:agentId, :deed, :of, :kind, :count) = widget.place;
    _app.places.replace(
      AgentsPlace(
        agentId: agentId,
        deed: deed,
        of: of,
        kind: kind,
        count: count + AgentsPlace.more,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _agents,
    builder: (context, _) => LedgerBuilder(
      query: AgentsQuery(seen: _agents.seen),
      waiting: const Column(children: [TopBar('Agents')]),
      builder: (context, agents) => LedgerBuilder(
        query: AgentDeedsQuery(
          agentId: widget.place.of,
          kind: widget.place.kind,
          // One more tells whether there are older ones.
          limit: widget.place.count + 1,
          seen: _agents.seen,
        ),
        waiting: const Column(children: [TopBar('Agents')]),
        builder: (context, deeds) => _build(context, agents, deeds),
      ),
    ),
  );

  Widget _build(BuildContext context, List<Agent> agents, List<AgentDeed> deeds) {
    final AgentsPlace(:of, :kind) = widget.place;
    final isNew = agents.isEmpty && deeds.isEmpty && of == null && kind == null;
    return Column(
      children: [
        TopBar(
          'Agents',
          children: [
            if (agents.isNotEmpty)
              Button('Connect an AI app', isQuiet: true, onPressed: () => unawaited(_connect())),
          ],
        ),
        if (_agents.trouble case final trouble?)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sizes.edge, 16, Sizes.edge, 0),
            child: SizedBox(
              width: double.infinity,
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Semantics(liveRegion: true, child: Text(trouble)),
                    Button(
                      'Try again',
                      isQuiet: true,
                      onPressed: () => unawaited(_agents.tryAgain()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: isNew ? _nothingYet(autofocus: true) : _split(agents, deeds)),
      ],
    );
  }

  Widget _nothingYet({bool autofocus = false}) =>
      UseStart(autofocus: autofocus, onContinue: (chosen) => unawaited(_connect(chosen)));

  Widget _split(List<Agent> agents, List<AgentDeed> all) {
    final AgentsPlace(:agentId, deed: n, :count) = widget.place;
    final deeds = [...all.take(count)];
    final deed = n == null ? null : deeds.where((deed) => deed.n == n).firstOrNull;
    final agent = deed != null
        ? null
        : agents.where((agent) => agent.id == agentId).firstOrNull ?? agents.firstOrNull;
    return ResizableSplit(
      list: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _list(agents, deeds, agent, deed, hasOlder: all.length > count)),
          const Rule(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  'Pursefolk can’t see what an AI app or the company behind it does with an answer. '
                  'The names are those that you gave.',
                  style: Type.small.copyWith(color: context.tones.ink3),
                ),
                TextLink('Clear the record…', onPressed: () => unawaited(_clear())),
              ],
            ),
          ),
        ],
      ),
      detail: switch ((deed, agent)) {
        (final deed?, _) => DeedPane(
          deed,
          key: ValueKey(deed.n),
          agent: agents.where((agent) => agent.id == deed.agentId).firstOrNull,
          onShowAgent: () => _choose(agentId: deed.agentId),
        ),
        (_, final agent?) => AgentPane(
          agent,
          key: ValueKey(agent.id),
          mayGiveMore: () =>
              _mayGiveMore(reason: 'give ${agent.name} more access', action: 'Allow it'),
        ),
        _ => _nothingYet(),
      },
    );
  }

  Widget _list(
    List<Agent> agents,
    List<AgentDeed> deeds,
    Agent? agent,
    AgentDeed? deed, {
    required bool hasOlder,
  }) => KeyList(
    key: const PageStorageKey('agents'),
    label: 'AI apps and the record',
    autofocus: true,
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
    chosen: deed != null
        ? _deedRow(deed.n)
        : agent != null
        ? _agentRow(agent.id)
        : null,
    onChoose: (id) => switch (id.split(' ')) {
      ['deed', final n] => _choose(deed: int.parse(n)),
      [_, final id] => _choose(agentId: id),
      _ => null,
    },
    items: [
      if (agents.isNotEmpty) ...[
        const KeyHeading(28, _Heading('Connected')),
        for (final agent in agents) _row(agent),
      ],
      KeyHeading(agents.isEmpty ? 40 : 56, _recordHeading(agents, deeds)),
      if (deeds.isEmpty)
        KeyHeading(
          48,
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
            child: Text(
              widget.place.of == null && widget.place.kind == null
                  ? 'Nothing yet. Whatever an AI app asks for is written down here.'
                  : 'Nothing like that is in the record.',
              style: TextStyle(color: context.tones.ink2),
            ),
          ),
        ),
      for (final deed in deeds) _deed(deed),
      if (hasOlder)
        KeyHeading(
          40,
          Align(
            child: TextLink('Show older', sign: Glyph.down, onPressed: _showOlder),
          ),
        ),
    ],
  );

  static String _agentRow(String id) => 'agent $id';
  static String _deedRow(int n) => 'deed $n';

  Widget _recordHeading(List<Agent> agents, List<AgentDeed> deeds) {
    final AgentsPlace(:of, :kind) = widget.place;
    // Those that were disconnected are in it too, with the name they had last.
    final names = {
      for (final deed in deeds.reversed) deed.agentId: deed.agentName,
      for (final agent in agents) agent.id: agent.name,
    };
    if (of != null) names.putIfAbsent(of, () => 'One of before');
    return Align(
      alignment: Alignment.bottomLeft,
      child: Row(
        spacing: 4,
        children: [
          const GroupLabel('The record'),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 4,
              children: [
                ChoiceMenu(
                  label: 'What was done',
                  all: 'Everything',
                  chosen: kind,
                  choices: [for (final kind in AgentDeedKind.values) (kind, kind.title)],
                  onChosen: (kind) => _filter(of: of, kind: kind),
                ),
                Flexible(
                  child: ChoiceMenu(
                    label: 'By which app',
                    all: 'All apps',
                    chosen: of,
                    choices: [for (final MapEntry(:key, :value) in names.entries) (key, value)],
                    onChosen: (of) => _filter(of: of, kind: kind),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  KeyRow _row(Agent agent) {
    final now = _agents.now(), today = _app.today, isOver = agent.isOver(now);
    final asked = switch (agent.lastSeen) {
      null => 'Hasn’t asked anything yet',
      final at => 'Last asked ${whenInWords(at, today)}',
    };
    final ends = endsInWords(agent, now, today);
    return KeyRow(
      52,
      id: _agentRow(agent.id),
      label: '${agent.name}, $asked, $ends',
      builder: (context, isChosen) => _TwoLines(
        title: agent.name,
        text: asked,
        beside: ends,
        // Nobody gets what they ask for then.
        color: isOver ? context.tones.gap : null,
      ),
    );
  }

  KeyRow _deed(AgentDeed deed) {
    final what = hideAmountsIn(deed.what), by = deedBy(deed);
    final time = whenInWords(deed.time, _app.today);
    return KeyRow(
      52,
      id: _deedRow(deed.n),
      label: '$what, $by, $time',
      builder: (context, isChosen) => _TwoLines(title: what, text: by, beside: capital(time)),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.bottomLeft, child: GroupLabel(text));
}

class _TwoLines extends StatelessWidget {
  const _TwoLines({required this.title, required this.text, required this.beside, this.color});
  final String title, text, beside;

  /// Of [beside]. Null is a quiet one.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.label),
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.small.copyWith(color: tones.ink2),
                ),
              ],
            ),
          ),
          Text(beside, style: Type.small.copyWith(color: color ?? tones.ink3)),
        ],
      ),
    );
  }
}
