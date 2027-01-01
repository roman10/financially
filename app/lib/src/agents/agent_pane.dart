import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../parts/sheet.dart';
import '../parts/switch_mark.dart';
import '../screen.dart';
import '../transactions/ledger_part.dart' show DetailHeading;
import 'words.dart';

/// Such as “Until 15 Jan 2031”.
String endsInWords(Agent agent, DateTime now, Day today) => switch (agent.until) {
  null => 'Until you disconnect it',
  final until when agent.isOver(now) => 'Ended ${whenInWords(until, today)}',
  final until => 'Until ${Day(until.year, until.month, until.day).near(today)}',
};

/// What an agent may do, which can be changed here. Each change shows at once, is saved without a button,
/// and goes back if it can't be saved.
class AgentPane extends StatefulWidget {
  const AgentPane(this.agent, {required this.mayGiveMore, super.key});
  final Agent agent;

  /// Asks who the person is, before the agent gets more. Less is never asked about.
  final Future<bool> Function() mayGiveMore;

  @override
  State<AgentPane> createState() => _AgentPaneState();
}

class _AgentPaneState extends State<AgentPane> {
  late final App _app = App.of(context);

  /// What the person just chose. Null once the ledger has it.
  Agent? _chosen;
  int _saving = 0;

  Agent get _agent => _chosen ?? widget.agent;
  DateTime get _now => _app.agents!.now();

  Future<void> _allow(Agent Function(Agent agent) change) async {
    if (change(_agent).isMoreThan(_agent, _now)) {
      if (!await widget.mayGiveMore() || !mounted) return;
    }
    // It can have been given less while the device asked.
    final next = change(_agent);
    setState(() => _chosen = next);
    _saving++;
    final isSaved = await _app.ledger.change(ChangeAgent(next, at: _now)) != null;
    _saving--;
    if (!mounted) return;
    // One after it that is still on its way has this in it too.
    if (!isSaved || _saving == 0) setState(() => _chosen = null);
  }

  Future<void> _disconnect() async {
    final asking = showSheet<bool>(
      Navigator.of(context),
      (context) => Sheet(
        title: 'Disconnect ${_agent.name}?',
        text:
            'It gets nothing from then on. What it did stays in the record. To let it in again, you '
            'have to connect it anew.',
        actions: [
          const CancelButton(autofocus: true),
          Button('Disconnect', onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    if (await (_app.switcher?.whileSheet(asking) ?? asking) ?? false) {
      await _app.ledger.change(DisconnectAgent(_agent.id, at: _now));
    }
  }

  @override
  Widget build(BuildContext context) {
    final agent = _agent, now = _now, today = _app.today, tones = context.tones;
    final quiet = TextStyle(color: tones.ink3), small = Type.small.copyWith(color: tones.ink2);
    return ListView(
      key: PageStorageKey('agent ${agent.id}'),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 90),
      children: [
        Semantics(header: true, child: Text(agent.name, style: type(19, weight: 600, height: 1.2))),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Connected ${whenInWords(agent.since, today)}', style: quiet),
        ),
        if (agent.isOver(now))
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  const Text('Its access has ended, so it gets nothing.'),
                  Button(
                    'Allow it for 30 days',
                    isQuiet: true,
                    onPressed: () => unawaited(_end(_Ends.month)),
                  ),
                ],
              ),
            ),
          ),
        LedgerBuilder(
          query: AgentWorkQuery(agent.id, seen: _app.agents!.seen),
          builder: (context, work) => _work(work),
        ),
        const DetailHeading('What it may do'),
        for (final access in AgentAccess.values)
          _SwitchRow(
            access.title,
            access.about,
            isOn: agent.access.contains(access),
            onChanged: (isOn) => unawaited(
              _allow(
                (agent) => agent.having(
                  access: isOn
                      ? AgentAccess.turningOn(agent.access, access)
                      : ({...agent.access}..remove(access)),
                ),
              ),
            ),
          ),
        if (agent.access.any(AgentAccess.sortTransactions.contains) &&
            !agent.access.any(AgentAccess.showTransactions.contains))
          Text('It can’t sort anything, because it may not see any transactions.', style: small),
        if (agent.access.contains(AgentAccess.export) && !agent.isUnlimited)
          Text(
            'Only with all accounts and all years below can it get the whole ledger.',
            style: small,
          ),
        const DetailHeading('How much it sees'),
        _Line(
          'How far back',
          ChoiceMenu(
            label: 'How far back',
            all: 'All years',
            chosen: agent.monthsBack,
            choices: const [(3, '3 months'), (12, '12 months'), (60, '5 years')],
            onChosen: (months) => unawaited(_allow((agent) => agent.having(monthsBack: (months,)))),
          ),
        ),
        _Line(
          'Access ends',
          ChoiceMenu(
            label: 'Access ends',
            all: 'Never',
            chosen: agent.until == null ? null : _Ends.chosen,
            choices: [
              if (agent.until case final until?) (_Ends.chosen, capital(whenInWords(until, today))),
              for (final ends in _Ends.values)
                if (ends != _Ends.chosen) (ends, ends.title),
            ],
            onChosen: (ends) => unawaited(_end(ends)),
          ),
        ),
        const SizedBox(height: 6),
        LedgerBuilder(
          query: const AllOwnersQuery(),
          builder: (context, accounts) => _accounts(agent, accounts),
        ),
        const SizedBox(height: 16),
        Text(
          'Hiding amounts only hides them on your screen. ${agent.name} still gets them.',
          style: small,
        ),
        const SizedBox(height: 8),
        Text(
          'No AI app ever gets your recovery key, the passwords of your bank files, a code for a '
          'phone, these settings or the record.',
          style: small,
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: Button('Disconnect…', isQuiet: true, onPressed: () => unawaited(_disconnect())),
        ),
      ],
    );
  }

  /// What there is of it now, in one place: what waits for the person, and what can be taken back.
  Widget _work(AgentWork work) {
    final (:suggested, :changed) = work;
    if (suggested == 0 && changed == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DetailHeading('What it did'),
        if (suggested > 0) ...[
          Text(
            '${counted(suggested, 'suggestion')} '
            '${suggested == 1 ? 'waits' : 'wait'} for you. Nothing is filed until you accept.',
          ),
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: changed > 0 ? 14 : 0),
            child: TextLink(
              'See ${suggested == 1 ? 'it' : 'them'} in Review',
              sign: Glyph.forward,
              onPressed: () => _app.places.open(const ReviewPlace.everywhere()),
            ),
          ),
        ],
        if (changed > 0) ...[
          Text(
            '${counted(changed, 'change')} of its own '
            '${changed == 1 ? 'is' : 'are'} in your ledger now.',
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Button(
                  changed == 1 ? 'Undo it…' : 'Undo all $changed…',
                  isQuiet: true,
                  onPressed: () => unawaited(_undoAll(changed)),
                ),
                TextLink(
                  'See ${changed == 1 ? 'it' : 'them'} in the record',
                  sign: Glyph.forward,
                  onPressed: () =>
                      _app.places.open(AgentsPlace(kind: AgentDeedKind.write, of: _agent.id)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _undoAll(int count) async {
    final asking = showSheet<bool>(
      Navigator.of(context),
      (context) => Sheet(
        title: 'Undo ${counted(count, 'change')} of ${_agent.name}?',
        text:
            'What it filed is unsorted again, and what it added goes. What you have changed since stays '
            'as it is.',
        actions: [
          const CancelButton(autofocus: true),
          Button(
            'Undo ${count == 1 ? 'it' : 'them'}',
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (await (_app.switcher?.whileSheet(asking) ?? asking) ?? false) {
      await _app.ledger.change(TakeBackAll(_agent.id));
    }
  }

  Future<void> _end(_Ends? ends) async {
    if (ends == _Ends.chosen) return;
    await _allow(
      (agent) => agent.having(until: (ends == null ? null : _now.add(Duration(days: ends.days)),)),
    );
  }

  Widget _accounts(Agent agent, List<OwnedAccount> accounts) {
    final all = {for (final account in accounts) account.account}, seen = agent.accounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SwitchRow(
          'All accounts',
          'Also those that you add later',
          isOn: seen == null,
          // All stay chosen, so that this alone takes nothing away.
          onChanged: (isOn) =>
              unawaited(_allow((agent) => agent.having(accounts: (isOn ? null : all,)))),
        ),
        if (seen != null) ...[
          for (final (:account, :name, owners: _) in accounts)
            PickedAccount(
              name,
              isOn: seen.contains(account),
              onPressed: () => unawaited(
                _allow((agent) {
                  final seen = {...agent.accounts ?? all};
                  if (!seen.remove(account)) seen.add(account);
                  return agent.having(accounts: (seen,));
                }),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Its totals only count these accounts, so they differ from yours.',
              style: Type.small.copyWith(color: context.tones.ink2),
            ),
          ),
        ],
      ],
    );
  }
}

/// When access can end, from now on.
enum _Ends {
  /// As it is.
  chosen('', 0),
  day('In a day', 1),
  month('In 30 days', 30),
  year('In a year', 365);

  const _Ends(this.title, this.days);
  final String title;
  final int days;
}

class _Line extends StatelessWidget {
  const _Line(this.title, this.menu);
  final String title;
  final Widget menu;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      spacing: 12,
      children: [
        Expanded(
          child: ExcludeSemantics(child: Text(title, style: Type.name)),
        ),
        Flexible(
          flex: 2,
          child: Align(alignment: Alignment.centerRight, child: menu),
        ),
      ],
    ),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.title, this.about, {required this.isOn, required this.onChanged});
  final String title, about;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      toggled: isOn,
      child: Pressable(
        onPressed: () => onChanged(!isOn),
        label: '$title. $about',
        radius: Sizes.rowRadius,
        builder: (context, state) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            spacing: 14,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Type.name),
                    Text(about, style: Type.small.copyWith(color: context.tones.ink2)),
                  ],
                ),
              ),
              SwitchMark(isOn: isOn),
            ],
          ),
        ),
      ),
    ),
  );
}

/// An account that an agent may see or not.
class PickedAccount extends StatelessWidget {
  const PickedAccount(this.name, {required this.isOn, required this.onPressed, super.key});
  final String name;
  final bool isOn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    isSelected: isOn,
    label: name,
    radius: Sizes.rowRadius,
    builder: (context, state) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        spacing: 14,
        children: [
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          TickMark(isOn: isOn),
        ],
      ),
    ),
  );
}
