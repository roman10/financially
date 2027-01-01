import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/ledger_part.dart' show DetailHeading;
import 'words.dart';

/// Who did it, as in “Read by Claude Desktop”.
String deedBy(AgentDeed deed) => switch (deed.kind) {
  AgentDeedKind.read => 'Read by ${deed.agentName}',
  AgentDeedKind.write => 'Changed by ${deed.agentName}',
  AgentDeedKind.suggest => 'Suggested by ${deed.agentName}',
  AgentDeedKind.refused => 'Refused to ${deed.agentName}',
  AgentDeedKind.access => 'Access of ${deed.agentName}',
};

/// What the person had to allow for that. Null if nothing, or if [AgentDeed.given] says it already.
AgentAccess? _neededFor(AgentDeed deed) {
  final needed = deed.needed;
  return deed.given.contains('“${needed?.title}”') ? null : needed;
}

/// All about one line of the record.
class DeedPane extends StatefulWidget {
  const DeedPane(this.deed, {required this.agent, required this.onShowAgent, super.key});
  final AgentDeed deed;

  /// Who did it, as it is now. Null if it was disconnected.
  final Agent? agent;
  final VoidCallback onShowAgent;

  @override
  State<DeedPane> createState() => _DeedPaneState();
}

class _DeedPaneState extends State<DeedPane> {
  /// An agent can get hundreds of entries at once, and each has to be asked for.
  int _shown = _few;
  static const _few = 8;

  @override
  Widget build(BuildContext context) {
    final deed = widget.deed, tones = context.tones, app = App.of(context);
    final AgentDeed(:kind, :asked, :given, :entryIds, :batchId) = deed;
    final needed = _neededFor(deed);
    final isRefused = kind == AgentDeedKind.refused;
    final ink2 = TextStyle(color: tones.ink2);
    return ListView(
      key: PageStorageKey('deed ${deed.n}'),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 90),
      children: [
        Semantics(
          header: true,
          child: Text(hideAmountsIn(deed.what), style: type(19, weight: 600, height: 1.2)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${deedBy(deed)}, ${whenInWords(deed.time, app.today)}',
            style: TextStyle(color: tones.ink3),
          ),
        ),
        if (asked.isNotEmpty) ...[
          const DetailHeading('What it asked for'),
          Text(hideAskedIn(asked)),
        ],
        if (given.isNotEmpty) ...[
          DetailHeading(switch (kind) {
            AgentDeedKind.refused => 'Why it got nothing',
            AgentDeedKind.write => 'What it did',
            AgentDeedKind.suggest => 'What it suggested',
            AgentDeedKind.access => 'What you allowed',
            AgentDeedKind.read => 'What it got',
          }),
          Text(hideAmountsIn(given)),
        ],
        if (needed != null) ...[
          DetailHeading(isRefused ? 'What it would need' : 'What allowed it'),
          Text('“${needed.title}”'),
        ],
        if (widget.agent != null && kind != AgentDeedKind.access)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                'See what it may do now',
                sign: Glyph.forward,
                onPressed: widget.onShowAgent,
              ),
            ),
          ),
        if (deed.wereHidden)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'Amounts were hidden on your screen then. That doesn’t hide them from AI apps.',
              style: ink2,
            ),
          ),
        if (batchId != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: deed.canUndo
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Button(
                      'Undo',
                      says: 'Undo what ${deed.agentName} changed',
                      isQuiet: true,
                      onPressed: () => unawaited(app.ledger.change(TakeBack(batchId))),
                    ),
                  )
                : Text('This was taken back.', style: ink2),
          ),
        if (entryIds.isNotEmpty) ...[
          DetailHeading(counted(entryIds.length, 'transaction')),
          for (final id in entryIds.take(_shown)) _EntryRow(id, key: ValueKey(id)),
          if (entryIds.length > _shown)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextLink(
                  'Show more',
                  sign: Glyph.down,
                  onPressed: () => setState(() => _shown += 20),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// A transaction that the agent saw or changed, as it is now.
class _EntryRow extends StatelessWidget {
  const _EntryRow(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context);
    return LedgerBuilder(
      query: TransactionDetailQuery(id, today: app.today),
      waiting: const SizedBox(height: 40),
      builder: (context, detail) => detail == null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'One that isn’t in the ledger any more',
                style: TextStyle(color: context.tones.ink2),
              ),
            )
          : _build(context, app, detail),
    );
  }

  Widget _build(BuildContext context, App app, TransactionDetail detail) {
    final title = detail.title.isEmpty ? 'No name' : detail.title;
    return ListRow.built(
      onPressed: () => app.places.open(TransactionsPlace(entryId: id)),
      label: '$title, ${detail.amount}, ${detail.where}',
      padding: const EdgeInsets.symmetric(vertical: 7),
      builder: (state) => Row(
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.name),
                Text(
                  detail.where,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.small.copyWith(color: context.tones.ink3),
                ),
              ],
            ),
          ),
          Text(detail.amount),
          PressSign.ofRow(context, state),
        ],
      ),
    );
  }
}

/// [asked] with dots for its amounts while they are hidden. An agent writes them without a currency, so
/// what they are for has to tell.
String hideAskedIn(String asked) => !Money.isHidden
    ? asked
    : hideAmountsIn(asked).replaceAllMapped(_amount, (match) => '${match[1]}${Money.dots}');
final _amount = RegExp(r'((?:amount|at least|at most): )[^,\s]+');
