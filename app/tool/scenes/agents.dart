import 'package:flutter/widgets.dart' show Scrollable;

import '../../test/agents_support.dart';
import '../../test/support.dart';
import 'scene.dart';

const _all = {AgentAccess.totals, AgentAccess.transactions, AgentAccess.entries};

/// Chooses what for, where nothing is connected yet.
Future<void> _choose(WidgetTester tester, Set<AgentUse> uses) async {
  for (final use in uses) {
    await _press(tester, find.text(use.title));
  }
}

/// One that suggested something for the newest that aren't sorted.
Future<void> _suggest(WidgetTester tester, App app, Ledger ledger, PretendedAgents host) async {
  final id = connectIn(ledger, 'Claude Desktop', AgentUse.accessFor({AgentUse.sort}));
  await app.agents!.refresh();
  for (final (i, about) in unsureIn(LedgerNow(ledger)).take(5).indexed) {
    await host.ask(id, AgentTool.suggestCategory, {
      'id': about,
      'category': i.isEven ? 'Eating out' : 'Groceries',
    });
  }
  await tester.pumpAndSettle();
}

/// Two agents, of which one has asked for a few things.
Future<void> _ask(WidgetTester tester, App app, Ledger ledger, PretendedAgents host) async {
  final desktop = connectIn(ledger, 'Claude Desktop', _all);
  connectIn(ledger, 'Codex');
  await app.agents!.refresh();
  await host.ask(desktop, AgentTool.getNetWorth, const {});
  await host.ask(desktop, AgentTool.getCashFlow, const {});
  await host.ask(desktop, AgentTool.findTransactions, const {
    'category': 'Eating out',
    'from': '2030-11-01',
  });
  await host.ask(desktop, AgentTool.addEntry, const {
    'title': 'Kopi Corner',
    'amount': '4.50',
    'day': '2030-12-15',
    'account': 'Cash',
    'category': 'Eating out',
  });
  await host.ask(desktop, AgentTool.listFiles, const {});
  // Whatever shows them asks again.
  await tester.pumpAndSettle();
}

/// One that hasn't asked yet, connected through the app, so that all of it notices.
Future<void> _connect(App app) =>
    app.ledger.make(ConnectAgent('Claude Desktop', at: DateTime(2030, 12, 16, 12)));

/// The newest line of a [kind].
Future<void> _open(WidgetTester tester, App app, AgentDeedKind kind) async {
  final deeds = await app.ledger.ask(AgentDeedsQuery(kind: kind));
  app.places.replace(AgentsPlace(deed: deeds.first.n));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

final agents = [
  AgentScene('agents-none'),
  AgentScene(
    'agents-uses',
    act: (tester, app) => _choose(tester, {AgentUse.sort, AgentUse.entries}),
  ),
  AgentScene('agents-suggested', asks: _suggest),
  AgentScene(
    'agents-suggested-review',
    asks: _suggest,
    act: (tester, app) async {
      await _press(tester, find.text('See them in Review'));
      await _press(tester, find.text('Suggested by Claude Desktop').first);
    },
  ),
  AgentScene(
    'agents-connect-another',
    asks: _ask,
    act: (tester, app) => _press(tester, find.text('Connect an AI app')),
  ),
  AgentScene('agents', asks: _ask),
  AgentScene(
    'agents-read',
    asks: _ask,
    act: (tester, app) => _open(tester, app, AgentDeedKind.read),
  ),
  AgentScene(
    'agents-changed',
    asks: _ask,
    act: (tester, app) async {
      app.toasts.dismiss();
      await _open(tester, app, AgentDeedKind.write);
    },
  ),
  AgentScene(
    'agents-refused',
    asks: _ask,
    act: (tester, app) => _open(tester, app, AgentDeedKind.refused),
  ),
  AgentScene(
    'agents-some-accounts',
    asks: _ask,
    act: (tester, app) async {
      app.toasts.dismiss();
      final all = find.text('All accounts');
      final pane = find.ancestor(
        of: find.text('What it may do'),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(all, 200, scrollable: pane.first);
      await _press(tester, all);
      await tester.drag(find.text('How much it sees'), const Offset(0, -400));
    },
  ),
  AgentScene(
    'agents-over',
    asks: (tester, app, ledger, host) async {
      host.now = () => DateTime(2031, 1, 20);
      await _connect(app);
    },
  ),
  AgentScene(
    'agents-port-taken',
    isTaken: true,
    asks: (tester, app, ledger, host) async {
      await _connect(app);
    },
  ),
  AgentScene(
    'agents-connect',
    act: (tester, app) async {
      await _choose(tester, {AgentUse.sort, AgentUse.entries});
      await _press(tester, find.text('Continue'));
    },
  ),
  for (final (name, which) in [
    ('desktop', 'Claude Desktop'),
    ('code', 'Claude Code'),
    ('lm-studio', 'LM Studio'),
    ('jan', 'Jan'),
    ('other', 'Another app'),
  ])
    AgentScene(
      'agents-setup-$name',
      act: (tester, app) async {
        await _choose(tester, {AgentUse.bigPicture});
        await _press(tester, find.text('Continue'));
        await _press(tester, find.text(which).first);
        await tester.enterText(find.byType(Input), 'My helper');
        await tester.pumpAndSettle();
        await _press(tester, find.text('Connect'));
      },
    ),
  AgentScene(
    'agents-in-transaction',
    asks: _ask,
    act: (tester, app) async {
      app.toasts.dismiss();
      final deeds = await app.ledger.ask(const AgentDeedsQuery(kind: AgentDeedKind.write));
      app.places.open(TransactionsPlace(entryId: deeds.first.entryIds.first));
    },
  ),
];
