import 'dart:async';

import 'package:agents/agents.dart' show ConnectionCode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../parts/sheet.dart';
import '../screen.dart';
import 'agent_pane.dart' show PickedAccount;
import 'names.dart';
import 'setups.dart';
import 'use_picker.dart';

/// Asks which AI app to connect and how much it may see, connects it, and shows what it has to be given.
/// Asks what for before that, unless it is [chosen] already. Gives the new agent, or null if the person
/// changed their mind. [mayGiveMore] asks who they are.
Future<Agent?> connectAgent(
  BuildContext context, {
  required Future<bool> Function() mayGiveMore,
  ChosenUses? chosen,
}) {
  final app = App.of(context), navigator = Navigator.of(context);
  Future<Agent?> connect() async {
    final uses = chosen ?? await showSheet<ChosenUses>(navigator, (_) => const _WhatFor());
    if (uses == null || !navigator.mounted) return null;
    final connected = await showSheet<(AiApp, AgentConnected)>(
      navigator,
      (_) => _Which(app, uses, mayGiveMore: mayGiveMore),
    );
    if (connected == null || !navigator.mounted) return connected?.$2.agent;
    final (which, (:agent, :key)) = connected;
    final agents = app.agents!;
    // So that it listens by the time that the AI app looks for it.
    await agents.refresh();
    final setup = Setup(
      name: serverName(switcher: app.switcher),
      server: serverPath(),
      code: ConnectionCode(port: agents.port, id: agent.id, key: key),
    );
    if (!navigator.mounted) return agent;
    await showSheet<void>(
      navigator,
      (_) => SetupSheet(agent.name, which, setup),
      // A click beside it would lose the only chance to copy it.
      closesBeside: false,
    );
    return agent;
  }

  return app.switcher?.whileSheet(connect()) ?? connect();
}

/// What to connect another one for.
class _WhatFor extends StatefulWidget {
  const _WhatFor();

  @override
  State<_WhatFor> createState() => _WhatForState();
}

class _WhatForState extends State<_WhatFor> {
  ChosenUses _chosen = noUses;

  @override
  Widget build(BuildContext context) => Sheet(
    title: 'What would you like help with?',
    text: 'Choose one or more. The app only gets what those need, and you can change that later.',
    width: 640,
    actions: [
      const CancelButton(),
      Button(
        'Continue',
        onPressed: _chosen.uses.isEmpty ? null : () => Navigator.of(context).pop(_chosen),
      ),
    ],
    children: [
      UsePicker(_chosen, autofocus: true, onChanged: (chosen) => setState(() => _chosen = chosen)),
    ],
  );
}

class _Which extends StatefulWidget {
  const _Which(this.app, this.chosen, {required this.mayGiveMore});
  final App app;
  final ChosenUses chosen;
  final Future<bool> Function() mayGiveMore;

  @override
  State<_Which> createState() => _WhichState();
}

class _WhichState extends State<_Which> {
  var _which = AiApp.claudeDesktop;
  late final _name = TextEditingController(text: _which.agentName)
    ..addListener(() => setState(() {}));
  String? _trouble;
  bool _isBusy = false;

  static const _isSeen = 'The company behind it usually sees each answer.';
  static const _canStay =
      'With a model on this computer, answers can stay here. If you choose a cloud model in it, the '
      'company behind that sees each answer.';

  late final _access = AgentUse.accessFor(widget.chosen.uses, isDirect: widget.chosen.isDirect);

  /// The accounts that it may see. Null is all of them.
  Set<String>? _accounts;
  int _days = 30;

  bool get _isReady => !_isBusy && _name.text.trim().isNotEmpty && (_accounts?.isNotEmpty ?? true);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _choose(AiApp which) {
    // A name of the person's own stays.
    final isOwn = _name.text.trim().isNotEmpty && _name.text != _which.agentName;
    setState(() => _which = which);
    if (!isOwn) _name.text = which.agentName;
  }

  Future<void> _connect() async {
    if (!_isReady) return;
    setState(() {
      _isBusy = true;
      _trouble = null;
    });
    String? why;
    try {
      if (await widget.mayGiveMore()) {
        final App(:ledger, :agents) = widget.app;
        final connected = await ledger.make(
          ConnectAgent(
            _name.text,
            at: agents!.now(),
            access: _access,
            accounts: _accounts,
            days: _days,
          ),
        );
        if (mounted) return Navigator.of(context).pop((_which, connected));
      }
    } on LedgerTrouble catch (trouble) {
      logDetails(trouble);
      why = trouble.message;
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _trouble = why;
    });
  }

  @override
  Widget build(BuildContext context) => Sheet(
    title: 'Connect an AI app',
    text:
        'For: ${listed([for (final use in AgentUse.values)
          if (widget.chosen.uses.contains(use)) '“${use.title}”'])}.',
    width: 520,
    trouble: _trouble,
    actions: [
      const CancelButton(),
      Button('Connect', hint: 'return', onPressed: _isReady ? () => unawaited(_connect()) : null),
    ],
    children: [
      Text('Which app?', style: Type.label),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final app in AiApp.values)
            Choice(app.title, isSelected: app == _which, onPressed: () => _choose(app)),
        ],
      ),
      const SizedBox(height: 18),
      Text('Name', style: Type.label),
      const SizedBox(height: 5),
      Input(
        label: 'Name',
        hint: 'Such as Goose',
        controller: _name,
        autofocus: true,
        corrects: false,
        onSubmitted: (_) => unawaited(_connect()),
      ),
      const SizedBox(height: 6),
      Text(
        'The record calls it that. Pursefolk can’t check which app it really is.',
        style: Type.small.copyWith(color: context.tones.ink2),
      ),
      const SizedBox(height: 18),
      _limits(context),
      const SizedBox(height: 18),
      LedgerBuilder(
        of: widget.app.ledger,
        query: const AllOwnersQuery(),
        builder: (context, accounts) => _whichAccounts(context, accounts),
      ),
      Text('For how long?', style: Type.label),
      const SizedBox(height: 8),
      _choices({1: 'A day', 30: '30 days', 365: 'A year'}, _days, (days) => _days = days),
      const SizedBox(height: 18),
      Text(
        '${_which.runsModels ? _canStay : _isSeen} You can disconnect it at any time, but '
        'Pursefolk can’t take back what it was given.',
        style: TextStyle(color: context.tones.ink2),
      ),
    ],
  );

  /// All that it gets, before it gets it.
  Widget _limits(BuildContext context) {
    final AccessInWords(:sees, :seesNot, :does) = AccessInWords.of(_access);
    final tones = context.tones;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final (title, lines) in [
            ('It sees', sees),
            ('It doesn’t see', seesNot),
            ('It changes', does),
          ])
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  Text(title, style: Type.label),
                  for (final line in lines) Text(line, style: TextStyle(color: tones.ink2)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _choices<T>(Map<T, String> options, T chosen, void Function(T option) choose) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final MapEntry(key: option, value: title) in options.entries)
        Choice(
          title,
          isSelected: option == chosen,
          onPressed: () => setState(() => choose(option)),
        ),
    ],
  );

  Widget _whichAccounts(BuildContext context, List<OwnedAccount> accounts) {
    if (accounts.isEmpty) return const SizedBox.shrink();
    final seen = _accounts;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Which accounts?', style: Type.label),
          const SizedBox(height: 8),
          _choices(
            {true: 'All accounts', false: 'Only some'},
            seen == null,
            (isAll) => _accounts = isAll ? null : _accounts ?? {},
          ),
          if (seen != null) ...[
            const SizedBox(height: 6),
            for (final (:account, :name, owners: _) in accounts)
              PickedAccount(
                name,
                isOn: seen.contains(account),
                onPressed: () => setState(() {
                  if (!seen.remove(account)) seen.add(account);
                }),
              ),
            const SizedBox(height: 6),
            Text(
              seen.isEmpty
                  ? 'Choose at least one. It gets nothing of the others.'
                  : 'It gets nothing of the others. Its totals only count these.',
              style: Type.small.copyWith(color: context.tones.ink2),
            ),
          ],
        ],
      ),
    );
  }
}

/// What the AI app has to be given. The secret in it is never shown again.
class SetupSheet extends StatelessWidget {
  const SetupSheet(this.name, this.app, this.setup, {super.key});

  /// Of the agent.
  final String name;
  final AiApp app;
  final Setup setup;

  @override
  Widget build(BuildContext context) => Sheet(
    title: 'One more step for $name',
    width: 600,
    actions: [Button('Done', onPressed: () => Navigator.of(context).pop())],
    children: [
      for (final (i, step) in setup.stepsFor(app).indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 18),
          child: _Step(step, autofocus: i == 0),
        ),
      const SizedBox(height: 18),
      Text(
        'Whoever has this text can ask for everything that $name may see, so don’t share it. It is '
        'only shown now. If you lose it, connect the app again.',
        style: Type.small.copyWith(color: context.tones.ink2),
      ),
    ],
  );
}

class _Step extends StatefulWidget {
  const _Step(this.step, {required this.autofocus});
  final SetupStep step;
  final bool autofocus;

  @override
  State<_Step> createState() => _StepState();
}

class _StepState extends State<_Step> {
  bool _isCopied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.step.copies));
    if (mounted) setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Text(widget.step.says),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        // It has the secret, so a screen reader doesn't say it aloud.
        child: Semantics(
          label: 'The text to copy',
          excludeSemantics: true,
          child: Text(widget.step.copies, style: Type.code),
        ),
      ),
      Row(
        spacing: 10,
        children: [
          Button('Copy', isQuiet: true, autofocus: widget.autofocus, onPressed: _copy),
          if (_isCopied)
            Semantics(
              liveRegion: true,
              child: Text('Copied', style: TextStyle(color: context.tones.ink2)),
            ),
        ],
      ),
    ],
  );
}
