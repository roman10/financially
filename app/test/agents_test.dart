import 'dart:convert';
import 'dart:io';

import 'package:agents/agents.dart' show AgentReply, ConnectionCode;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Actor;
import 'package:pursefolk/src/agents/desktop_agents.dart';
import 'package:pursefolk/src/agents/names.dart';
import 'package:pursefolk/src/agents/setups.dart';
import 'package:pursefolk/src/ledger/ledger_opener.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/parts/sheet.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/safety/device_check.dart';
import 'package:pursefolk/src/shell/start.dart';
import 'package:pursefolk/src/shell/window_frame.dart';
import 'package:pursefolk/src/transactions/transaction_detail.dart';

import 'agents_support.dart';
import 'hidden_support.dart';
import 'phone/phone_support.dart';
import 'sharing_support.dart';
import 'support.dart';

void main() {
  late Ledger ledger;
  late PretendedAgents host;
  late PretendedCheck check;
  late Safety safety;
  setUp(() {
    ledger = demoLedger(Demo(months: 3));
    host = PretendedAgents();
    safety = Safety.passing(check: check = PretendedCheck());
  });
  tearDown(() => ledger.close());

  Future<App> pump(
    WidgetTester tester, {
    AgentsPlace place = const AgentsPlace(),
    Size size = const Size(Sizes.windowWidth, Sizes.windowHeight),
    LedgerLink? link,
    Sharing? sharing,
    Brightness brightness = Brightness.light,
  }) => pumpApp(
    tester,
    ledger,
    place: place,
    agents: host,
    safety: safety,
    size: size,
    link: link,
    sharing: sharing,
    brightness: brightness,
  );

  /// Shows all that an agent may do without scrolling.
  const tall = Size(Sizes.windowWidth, 1400);

  Agent now(String id) =>
      const AgentsQuery().answer(LedgerNow(ledger)).singleWhere((agent) => agent.id == id);
  List<String> record() => [
    for (final deed in const AgentDeedsQuery().answer(LedgerNow(ledger))) deed.what,
  ];
  Finder button(String label) =>
      find.byWidgetPredicate((it) => it is Pressable && (it.label?.startsWith(label) ?? false));

  /// Presses something, also if it has to be scrolled to first.
  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  group('without an AI app', () {
    testApp('it is off, says what one would see, and nothing listens', (tester) async {
      await pump(tester);
      expect(find.textContaining('This is off'), findsOne);
      expect(find.textContaining('usually sees each answer'), findsOne);
      expect(find.textContaining('such as LM Studio or Jan, answers can stay'), findsOne);
      expect(host.isListening, isFalse);
      // Nothing is chosen for the person, and it goes on only once they did.
      Button goOn() => tester.widget(find.widgetWithText(Button, 'Continue'));
      expect(goOn().onPressed, isNull);
      // The first has the focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(goOn().onPressed, isNotNull);
      await press(tester, find.text('Continue'));
      expect(find.byType(Sheet), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsNothing);
      expect(record(), isEmpty);
    });

    testApp('it is in the sidebar and the menu without a key, shared or not', (tester) async {
      for (final sharing in [null, PretendedSharing()]) {
        final app = await pumpApp(tester, ledger, agents: host, sharing: sharing);
        final item = menus(tester)['Agents']!;
        expect(item.keys, isNull);
        item.act!();
        await tester.pumpAndSettle();
        expect(app.places.section, Section.agents);
        app.places.show(Section.overview);
        await tester.pumpAndSettle();
        await tester.tap(sidebarRow(Section.agents));
        await tester.pumpAndSettle();
        expect(app.places.section, Section.agents);
        expect(menus(tester).containsKey('Devices'), sharing != null);
      }
    });
  });

  group('connecting', () {
    /// What was put on the clipboard.
    List<String> clipboard(WidgetTester tester) {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      return copied;
    }

    /// Goes as far as the sheet that says what an app would see.
    Future<void> choose(WidgetTester tester, Set<AgentUse> uses, {bool isDirect = false}) async {
      if (find.text('Connect an AI app').evaluate().isNotEmpty) {
        await press(tester, button('Connect an AI app'));
      }
      for (final use in uses) {
        await press(tester, button('${use.title}. '));
      }
      if (isDirect) await press(tester, button('File directly'));
      await press(tester, find.text('Continue'));
    }

    Future<void> connect(WidgetTester tester, {String? app, String? name}) async {
      await choose(tester, {AgentUse.bigPicture});
      if (app != null) await press(tester, button(app).last);
      if (name != null) await tester.enterText(find.byType(Input), name);
      await tester.pumpAndSettle();
      await press(tester, find.text('Connect'));
    }

    String codeOf(String name) {
      final agent = const AgentsQuery()
          .answer(LedgerNow(ledger))
          .singleWhere((agent) => agent.name == name);
      final key = const AgentKeysQuery().answer(LedgerNow(ledger))[agent.id]!;
      return ConnectionCode(port: host.port, id: agent.id, key: key).text;
    }

    testApp('asks who it is, starts to listen, and shows once what to copy', (tester) async {
      final copied = clipboard(tester);
      await pump(tester);
      await connect(tester);
      expect(check.reasons, ['connect an AI app']);
      expect(host.isListening, isTrue);
      expect(find.text('One more step for Claude Desktop'), findsOne);
      expect(find.textContaining('It is only shown now'), findsOne);
      expect(copied, isEmpty);
      await press(tester, find.text('Copy'));
      expect(find.text('Copied'), findsOne);
      expect(jsonDecode(copied.single), {
        'mcpServers': {
          'pursefolk-debug': {
            'command': serverPath(),
            'args': <Object>[],
            'env': {'PURSEFOLK_CONNECTION': codeOf('Claude Desktop')},
          },
        },
      });

      // Neither Escape nor a click beside it loses that.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tapAt(const Offset(4, 400));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsOne);
      await press(tester, find.text('Done'));
      expect(find.byType(Sheet), findsNothing);
      expect(find.textContaining('PURSEFOLK_CONNECTION'), findsNothing);
      expect(find.text('What it may do'), findsOne);
      final agent = const AgentsQuery().answer(LedgerNow(ledger)).single;
      expect(agent.access, {AgentAccess.totals});
    });

    testApp('several uses add up, and all that they give is said before', (tester) async {
      await pump(tester);
      await choose(tester, {AgentUse.sort, AgentUse.entries});
      expect(find.text('For: “Help sort transactions” and “Add entries for me”.'), findsOne);
      for (final line in [
        'Unsorted transactions, with day, payee, amount and account',
        'Transactions already sorted',
        'Balances and totals',
        'The rows of your bank files',
        'It only suggests how to sort. You accept in Review',
        'Adds entries. You can undo it',
      ]) {
        expect(find.text(line), findsOne);
      }
      // Some accounts begin with none, so that each is chosen.
      final first = const AllOwnersQuery().answer(LedgerNow(ledger)).first;
      await press(tester, button('Only some'));
      expect(tester.widget<Button>(find.widgetWithText(Button, 'Connect')).onPressed, isNull);
      await press(tester, button(first.name));
      await press(tester, button('A day'));
      await press(tester, find.text('Connect'));
      final agent = const AgentsQuery().answer(LedgerNow(ledger)).single;
      expect(agent.access, {AgentAccess.unsorted, AgentAccess.suggest, AgentAccess.entries});
      expect(agent.accounts, {first.account});
      expect(agent.monthsBack, 12);
      expect(agent.until, DateTime(2030, 12, 17, 12));
    });

    testApp('it files by itself only if the person chooses that', (tester) async {
      await pump(tester);
      await choose(tester, {AgentUse.sort}, isDirect: true);
      expect(find.text('Files unsorted transactions. You can undo it'), findsOne);
      await press(tester, find.text('Connect'));
      final agent = const AgentsQuery().answer(LedgerNow(ledger)).single;
      expect(agent.access, {AgentAccess.unsorted, AgentAccess.changes});
    });

    testApp('Claude Code and Codex get a command, and others each part', (tester) async {
      final copied = clipboard(tester);
      await pump(tester);
      final server = Setup.quoted(serverPath());
      await connect(tester, app: 'Claude Code');
      await press(tester, find.text('Copy'));
      expect(
        copied.last,
        'claude mcp add pursefolk-debug --scope user --env '
        'PURSEFOLK_CONNECTION=${codeOf('Claude Code')} -- $server',
      );
      await press(tester, find.text('Done'));

      await connect(tester, app: 'Codex');
      await press(tester, find.text('Copy'));
      expect(
        copied.last,
        'codex mcp add pursefolk-debug --env '
        'PURSEFOLK_CONNECTION=${codeOf('Codex')} -- $server',
      );
      await press(tester, find.text('Done'));

      await connect(tester, app: 'Another app', name: 'Goose');
      for (var i = 0; i < 3; i++) {
        await press(tester, find.text('Copy').at(i));
      }
      expect(copied, hasLength(5));
      expect(copied[3], serverPath());
      expect(copied[4], 'PURSEFOLK_CONNECTION=${codeOf('Goose')}');
      // They were all within two minutes.
      expect(check.reasons, hasLength(1));
    });

    testApp('LM Studio gets a file, and Jan each part', (tester) async {
      final copied = clipboard(tester);
      await pump(tester);
      await connect(tester, app: 'LM Studio');
      await press(tester, find.text('Copy'));
      expect(jsonDecode(copied.single), {
        'mcpServers': {
          'pursefolk-debug': {
            'command': serverPath(),
            'args': <Object>[],
            'env': {'PURSEFOLK_CONNECTION': codeOf('LM Studio')},
          },
        },
      });
      await press(tester, find.text('Done'));

      copied.clear();
      await connect(tester, app: 'Jan');
      for (var i = 0; i < 4; i++) {
        await press(tester, find.text('Copy').at(i));
      }
      expect(copied, ['pursefolk-debug', serverPath(), 'PURSEFOLK_CONNECTION', codeOf('Jan')]);
    });

    testApp('says that answers can stay here only for apps that run models', (tester) async {
      await pump(tester);
      await choose(tester, {AgentUse.bigPicture});
      final sheet = find.byType(Sheet);
      Finder says(String text) => find.descendant(of: sheet, matching: find.textContaining(text));
      for (final app in AiApp.values) {
        await press(tester, button(app.title).last);
        final isLocal = app == AiApp.lmStudio || app == AiApp.jan;
        expect(says('answers can stay here'), isLocal ? findsOne : findsNothing);
        expect(says('If you choose a cloud model'), isLocal ? findsOne : findsNothing);
        expect(says('usually sees each answer'), isLocal ? findsNothing : findsOne);
      }
    });

    testApp('nothing is connected if the device says that it is somebody else', (tester) async {
      check.answer = Checked.no;
      await pump(tester);
      await connect(tester);
      expect(find.text('Connect'), findsOne, reason: 'They can try again.');
      expect(record(), isEmpty);
      expect(host.isListening, isFalse);
    });

    testApp('where the device can’t tell, the person decides', (tester) async {
      check.answer = Checked.cantTell;
      await pump(tester);
      await connect(tester);
      expect(find.textContaining('can’t check that it’s you'), findsOne);
      await press(tester, find.text('Connect it'));
      expect(find.text('One more step for Claude Desktop'), findsOne);
    });

    testApp('needs a name that no other has', (tester) async {
      connectIn(ledger, 'Claude Desktop');
      await pump(tester);
      await connect(tester);
      expect(find.textContaining('is called Claude Desktop already'), findsOne);
      await tester.enterText(find.byType(Input), '');
      await tester.pumpAndSettle();
      expect(tester.widget<Button>(find.widgetWithText(Button, 'Connect')).onPressed, isNull);
      // A name of the person's own stays when they choose another app.
      await tester.enterText(find.byType(Input), 'Mei’s helper');
      await press(tester, button('Codex'));
      expect(find.text('Mei’s helper'), findsOne);
    });
  });

  group('what one may do', () {
    testApp('shows at once, and only more is asked about, once in two minutes', (tester) async {
      final id = connectIn(ledger);
      var time = DateTime(2030, 12, 16, 12);
      host.now = () => time;
      await pump(tester, size: tall);
      await press(tester, button('Suggest categories. '));
      const sorts = {AgentAccess.totals, AgentAccess.unsorted, AgentAccess.suggest};
      expect(now(id).access, sorts, reason: 'It can’t suggest for what it can’t see.');
      await press(tester, button('Unsorted transactions. '));
      expect(find.textContaining('It can’t sort anything'), findsOne);
      await press(tester, button('File transactions. '));
      expect(check.reasons, ['give Claude Desktop more access']);

      time = time.add(const Duration(minutes: 3));
      await press(tester, button('File transactions. '));
      expect(now(id).access, isNot(contains(AgentAccess.changes)));
      expect(check.reasons, hasLength(1), reason: 'Less is never asked about.');
      check.answer = Checked.no;
      await press(tester, button('Export the whole ledger. '));
      expect(check.reasons, hasLength(2));
      expect(now(id).access, isNot(contains(AgentAccess.export)));
    });

    testApp('goes back if it can’t be saved', (tester) async {
      connectIn(ledger);
      final slow = SlowLink(LedgerDesk(ledger));
      await pump(tester, link: slow);
      bool isOn() => tester
          .widget<Semantics>(
            find
                .ancestor(of: button('Totals. '), matching: find.byType(Semantics))
                .evaluate()
                .map((element) => element.widget as Semantics)
                .firstWhere((it) => it.properties.toggled != null)
                .let(find.byWidget),
          )
          .properties
          .toggled!;
      expect(isOn(), isTrue);
      await tester.tap(button('Totals. '));
      await tester.pumpAndSettle();
      expect(isOn(), isFalse);
      slow.refuse();
      await tester.pumpAndSettle();
      expect(isOn(), isTrue);
      expect(find.text('Nothing was saved.'), findsOne);
    });

    testApp('some accounts begin with all of them, so that nothing is lost', (tester) async {
      final id = connectIn(ledger);
      final all = const AllOwnersQuery().answer(LedgerNow(ledger));
      await pump(tester);
      await press(tester, button('All accounts. '));
      expect(now(id).accounts, {for (final account in all) account.account});
      await press(tester, button(all.first.name).last);
      expect(now(id).accounts, hasLength(all.length - 1));
      expect(check.reasons, isEmpty);
      await press(tester, button('All accounts. '));
      expect(now(id).accounts, isNull);
      expect(check.reasons, hasLength(1));
    });

    testApp('how far back and until when are menus', (tester) async {
      final id = connectIn(ledger);
      await pump(tester);
      await press(tester, button('How far back: 12 months'));
      await press(tester, find.text('5 years').last);
      expect(now(id).monthsBack, 60);
      await press(tester, button('Access ends: '));
      await press(tester, find.text('In a day').last);
      expect(now(id).until, DateTime(2030, 12, 17, 12));
      await press(tester, button('Access ends: '));
      await press(tester, find.text('Never').last);
      expect(now(id).until, isNull);
    });

    testApp('one whose time is over says so, and can go on', (tester) async {
      final id = connectIn(ledger);
      host.now = () => DateTime(2031, 2, 1);
      await pump(tester);
      expect(find.textContaining('Its access has ended'), findsOne);
      expect(find.textContaining('Ended'), findsOne);
      await press(tester, find.text('Allow it for 30 days'));
      expect(check.reasons, hasLength(1));
      expect(now(id).until, DateTime(2031, 3, 3));
      expect(find.textContaining('Its access has ended'), findsNothing);
    });

    testApp('it is disconnected after a question, and then nothing listens', (tester) async {
      final id = connectIn(ledger);
      await pump(tester, size: tall);
      expect(host.isListening, isTrue);
      expect(host.keyOf(id), isNotNull);
      await press(tester, find.text('Disconnect…'));
      expect(find.text('Disconnect Claude Desktop?'), findsOne);
      await press(tester, find.text('Disconnect'));
      expect(host.isListening, isFalse);
      expect(host.keyOf(id), isNull);
      // The record is still there, and so is the way to connect another.
      expect(find.text('You disconnected it'), findsOne);
      expect(find.text('What would you like help with?'), findsOne);
    });

    testApp('a taken port is said, also in the sidebar, and can be tried again', (tester) async {
      connectIn(ledger);
      host.isTaken = true;
      await pump(tester);
      expect(find.textContaining('uses port 27400'), findsOne);
      expect(find.bySemanticsLabel(RegExp('Agents.*needs you')), findsOne);
      await press(tester, find.text('Try again'));
      expect(find.textContaining('uses port 27400'), findsOne);
      host.isTaken = false;
      await press(tester, find.text('Try again'));
      expect(find.textContaining('uses port'), findsNothing);
      expect(host.isListening, isTrue);
    });
  });

  group('a question', () {
    testApp('is answered and shown, and other screens aren’t asked again', (tester) async {
      final id = connectIn(ledger), link = SlowLink(LedgerDesk(ledger));
      await pump(tester, link: link);
      expect(find.text('Hasn’t asked anything yet'), findsOne);
      link.asked.clear();
      final reply = host.ask(id, AgentTool.getNetWorth, const {});
      await tester.pumpAndSettle();
      link.release();
      await tester.pumpAndSettle();
      expect((await reply).isError, isFalse);
      expect(link.asked.map((query) => query.runtimeType).toSet(), {
        AgentsQuery,
        AgentDeedsQuery,
        AgentWorkQuery,
      });
      expect(find.text('Last asked today at 12:00'), findsOne);
      expect(find.text('Read by Claude Desktop'), findsOne);
    });

    testApp('gets the reason as an error if it is refused', (tester) async {
      final id = connectIn(ledger);
      await pump(tester);
      final reply = await host.ask(id, AgentTool.findTransactions, const {});
      expect(reply.isError, isTrue);
      expect(reply.text, contains('“Unsorted transactions”'));
      expect((await host.ask('gone', AgentTool.getNetWorth, const {})).isError, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Refused to Claude Desktop'), findsOne);
    });

    testApp('gets nothing while the app is locked, unless that is allowed', (tester) async {
      final id = connectIn(ledger),
          second = connectIn(ledger, 'Codex', {AgentAccess.totals, AgentAccess.whileLocked});
      await pump(tester);
      await safety.setLocks(true);
      safety.lock();
      await tester.pumpAndSettle();
      expect((await host.ask(id, AgentTool.getNetWorth, const {})).isError, isTrue);
      expect((await host.ask(second, AgentTool.getNetWorth, const {})).isError, isFalse);
    });

    testApp('gets amounts while they are hidden, and the screen says so', (tester) async {
      final id = connectIn(ledger);
      safety.hidesAmounts = true;
      final app = await pump(tester);
      await tester.drag(find.text('What it may do'), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hiding amounts only hides them on your screen'), findsOne);
      final reply = await host.ask(id, AgentTool.getNetWorth, const {});
      expect(reply.text, matches(RegExp(r'"net_worth":"\d+\.\d\d"')));
      await tester.pumpAndSettle();
      await press(tester, find.text('Read by Claude Desktop'));
      expect(find.textContaining('Amounts were hidden on your screen then'), findsOne);
      app.places.show(Section.overview);
      await tester.pumpAndSettle();
      expect(button('Show amounts. This is only for your screen'), findsOne);
    });
  });

  group('the whole ledger', () {
    const asks = AgentTool.exportLedger;
    late String id;
    setUp(() => id = connectIn(ledger, 'Claude Desktop', {AgentAccess.export}));

    testApp('goes out only if the person agrees, which counts for ten minutes', (tester) async {
      await pump(tester);
      host.mayExport = false;
      expect((await host.ask(id, asks, const {})).isError, isTrue);
      host.mayExport = true;
      // It can't go on asking until they give in.
      expect((await host.ask(id, asks, const {})).isError, isTrue);
      expect(host.exports, hasLength(1));
      host.now = () => DateTime(2030, 12, 16, 12, 3);
      expect((await host.ask(id, asks, const {})).isError, isFalse);
      expect(host.exports, ['Claude Desktop', 'Claude Desktop']);
      // It comes in parts.
      expect((await host.ask(id, asks, const {'from_line': 2})).isError, isFalse);
      expect(host.exports, hasLength(2));
      host.now = () => DateTime(2030, 12, 16, 12, 14);
      expect((await host.ask(id, asks, const {})).isError, isFalse);
      expect(host.exports, hasLength(3));
      await tester.pumpAndSettle();
      expect(find.text('Read by Claude Desktop'), findsNWidgets(3));
      expect(find.text('You agreed that it gets the whole ledger'), findsNWidgets(2));
      // Two that are the same are one line, which says so.
      await tester.tap(find.text('Refused to Claude Desktop'));
      await tester.pumpAndSettle();
      expect(find.textContaining('It asked for this 2 times'), findsOne);
    });

    /// Opens the app as it really is, and gives what an AI app would ask it through.
    Future<Future<AgentReply> Function()> start(WidgetTester tester) async {
      late Future<AgentReply> Function(String, AgentTool, Map<String, Object?>) ask;
      check.answer = Checked.cantTell;
      await setUpView(tester, size: const Size(Sizes.windowWidth, Sizes.windowHeight));
      await tester.pumpWidget(
        Pursefolk(
          safety: safety,
          home: Start(
            () async => _Opens(LedgerDesk(ledger)),
            startAgents: ({required port, required keyOf, required answer}) async {
              ask = answer;
              return host;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return () => ask(id, asks, const {});
    }

    testApp('is asked about by the app itself, one question at a time', (tester) async {
      final ask = await start(tester), first = ask();
      await tester.pumpAndSettle();
      expect(find.textContaining('Claude Desktop asks for all of your entries'), findsOne);
      expect((await ask()).isError, isTrue);
      await press(tester, find.text('Give it all entries'));
      expect((await first).isError, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testApp('is not asked about over something else', (tester) async {
      final ask = await start(tester);
      App.of(tester.element(find.byType(WindowFrame))).places.open(const AgentsPlace());
      await tester.pumpAndSettle();
      await press(tester, button('Connect an AI app'));
      final over = ask();
      await tester.pumpAndSettle();
      expect(find.textContaining('asks for all of your entries'), findsNothing);
      expect((await over).isError, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  testApp('one that may export but doesn’t see all is told what is missing', (tester) async {
    final id = connectIn(ledger, 'Codex', {AgentAccess.export});
    await pump(tester);
    expect(find.textContaining('Only with all accounts and all years'), findsNothing);
    await press(tester, button('How far back: All years'));
    await press(tester, find.text('12 months').last);
    expect(now(id).isUnlimited, isFalse);
    expect(find.textContaining('Only with all accounts and all years'), findsOne);
  });

  group('a change', () {
    late String id;
    setUp(() => id = connectIn(ledger, 'Claude Desktop', {AgentAccess.entries}));
    Future<AgentReply> add([String title = 'Kopi', String amount = '4.50']) =>
        host.ask(id, AgentTool.addEntry, {
          'title': title,
          'amount': amount,
          'day': '2030-12-15',
          'account': 'Cash',
          'category': 'Eating out',
        });
    testApp('says who did what, and Undo takes it back', (tester) async {
      final app = await pump(tester);
      expect((await add()).isError, isFalse);
      await tester.pumpAndSettle();
      expect(ledger.changes.log().first.actor, Actor.agent);
      expect(app.toasts.shown!.text, startsWith('Claude Desktop added Kopi'));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Took back'), findsOne);
    });

    testApp('is taken back with all others of the same app, after a question', (tester) async {
      final app = await pump(tester);
      final before = ledger.exportBeancount();
      await add();
      await add('Teh', '2.00');
      await tester.pumpAndSettle();
      app.toasts.dismiss();
      await tester.pumpAndSettle();
      await press(tester, find.text('Undo all 2…'));
      expect(find.text('Undo 2 changes of Claude Desktop?'), findsOne);
      await press(tester, find.text('Undo them'));
      expect(find.text('Took back 2 changes'), findsOne);
      expect(find.text('Undo all 2…'), findsNothing);
      expect(ledger.exportBeancount(), before);
    });

    testApp('waits for what else is said, and several are one message', (tester) async {
      final app = await pump(tester);
      app.toasts.trouble(const LedgerTrouble('This file is empty.'));
      await add();
      await add('Teh', '2.00');
      await tester.pumpAndSettle();
      expect(app.toasts.shown!.text, 'This file is empty.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(app.toasts.shown!.text, 'Claude Desktop made 2 changes');
      await tester.tap(find.text('Show them'));
      await tester.pumpAndSettle();
      expect(
        app.places.current,
        isA<AgentsPlace>()
            .having((place) => place.kind, 'kind', AgentDeedKind.write)
            .having((place) => place.of, 'of', id),
      );
      expect(find.text('Changed by Claude Desktop'), findsNWidgets(2));
      expect(app.toasts.shown, isNull);
    });

    testApp('is taken back from the record, whose entries lead to them', (tester) async {
      final app = await pump(tester);
      await add();
      await tester.pumpAndSettle();
      app.toasts.dismiss();
      await tester.pumpAndSettle();
      await press(tester, find.text('Changed by Claude Desktop'));
      expect(find.textContaining('4.50'), findsWidgets);
      await press(tester, button('Kopi'));
      expect(app.places.current, isA<TransactionsPlace>());
      // The transaction says it too, and Back leads to the same line.
      expect(find.textContaining('Claude Desktop added Kopi'), findsOne);
      await pressKeys(tester, CommandKey.back);
      await press(tester, button('Undo what Claude Desktop changed'));
      expect(find.text('This was taken back.'), findsOne);
      expect(find.text('One that isn’t in the ledger any more'), findsOne);
    });

    testApp('has no amounts while they are hidden, on any part of it', (tester) async {
      final semantics = tester.ensureSemantics();
      safety.hidesAmounts = true;
      final app = await pump(tester);
      await add('Kopi', '4');
      await tester.pumpAndSettle();
      expect(app.toasts.shown!.text, startsWith('Claude Desktop added Kopi'));
      final deed = const AgentDeedsQuery(kind: AgentDeedKind.write)
          .answer(LedgerNow(ledger))
          .single;
      app.places.replace(AgentsPlace(deed: deed.n));
      await tester.pumpAndSettle();
      expect(find.text('What it asked for'), findsOne);
      final left = [
        for (final text in wordsOn(tester))
          if (text.contains(RegExp(r'(?<![\d-])4(?:\.00)?(?![\d-])'))) text,
      ];
      expect(left, isEmpty);
      semantics.dispose();
    });

    testPhone('is said on a phone’s page too, with Undo', (tester) async {
      final batch = ledger.changes.byAgent('Claude Desktop', () {
        const change = 'Added Lunch';
        return ledger.enter(change, lunch);
      });
      expect(batch, isNotNull);
      final row = TransactionsQuery(
        const TransactionFilter(search: 'Lunch'),
        today: Demo.defaultToday,
      ).answer(LedgerNow(ledger)).rows.first;
      await pumpPhone(tester, ledger, place: TransactionsPlace(entryId: row.entryId));
      expect(find.byType(TransactionDetailView), findsOne);
      expect(find.textContaining('Claude Desktop added Lunch'), findsOne);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('It isn’t in the ledger any more'), findsOne);
    });
  });

  group('a suggestion', () {
    late String id, about;
    setUp(() {
      id = connectIn(ledger, 'Claude Desktop', AgentUse.accessFor({AgentUse.sort}));
    });

    /// The first that nothing sure is known about, with what an agent says of it.
    Future<App> suggest(WidgetTester tester) async {
      final app = await pump(tester);
      final now = LedgerNow(ledger);
      about = unsureIn(now).first;
      final reply = await host.ask(id, AgentTool.suggestCategory, {
        'id': about,
        'category': 'Books',
      });
      expect(reply.isError, isFalse, reason: reply.text);
      await tester.pumpAndSettle();
      return app;
    }

    String nameOf(String id) =>
        TransactionDetailQuery(id, today: Demo.defaultToday).answer(LedgerNow(ledger))!.filed!.name;

    testApp('files nothing until it is accepted in Review', (tester) async {
      final app = await suggest(tester), before = ledger.changes.length;
      expect(app.toasts.shown, isNull);
      expect(find.textContaining('1 suggestion waits for you'), findsOne);
      await press(tester, find.text('See it in Review'));
      await press(tester, find.text('Suggested by Claude Desktop').first);
      expect(find.text('Is this right?'), findsOne);
      expect(ledger.changes.length, before);
      await press(tester, find.text('Ignore these suggestions'));
      expect(find.text('Suggested by Claude Desktop'), findsNothing);
      expect(ledger.changes.length, before);
      expect(tester.takeException(), isNull);
    });

    testApp('is the person’s own once they accept it', (tester) async {
      await suggest(tester);
      await press(tester, find.text('See it in Review'));
      await press(tester, find.text('Suggested by Claude Desktop').first);
      await press(tester, button('Yes, file'));
      expect(nameOf(about), 'Books');
      expect(ledger.changes.history('entry', about).last.actor, Actor.person);
    });
  });

  group('the record', () {
    testApp('is one stop for the keyboard, and the arrows go through all of it', (tester) async {
      final id = connectIn(ledger), app = await pump(tester);
      await host.ask(id, AgentTool.getNetWorth, const {});
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect((app.places.current as AgentsPlace).deed, isNotNull);
      expect(find.text('What it got'), findsOne);
      expect(find.text('What allowed it'), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect((app.places.current as AgentsPlace).agentId, id);
    });

    testApp('is filtered, goes on with older lines, and can be cleared', (tester) async {
      final id = connectIn(ledger), app = await pump(tester);
      connectIn(ledger, 'Codex');
      for (var i = 0; i < 120; i++) {
        await host.ask(id, AgentTool.getNetWorth, const {});
      }
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      await tester.drag(find.text('Read by Claude Desktop').last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show older'));
      await tester.pumpAndSettle();
      expect((app.places.current as AgentsPlace).count, 200);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(find.text('You connected it'), findsWidgets);
      expect(find.text('Show older'), findsNothing);

      app.places.replace(const AgentsPlace());
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      await press(tester, button('What was done: Everything'));
      await press(tester, find.text('Refused').last);
      expect(find.text('Nothing like that is in the record.'), findsOne);
      await press(tester, button('What was done: Refused'));
      await press(tester, find.text('Everything').last);
      await press(tester, button('By which app: All apps'));
      await press(tester, find.text('Codex').last);
      expect(find.text('Read by Claude Desktop'), findsNothing);
      expect(find.text('Access of Codex'), findsOne);

      app.places.replace(const AgentsPlace());
      await tester.pumpAndSettle();
      await press(tester, find.text('Clear the record…'));
      await press(tester, find.text('Clear it'));
      expect(record(), isEmpty);
      expect(find.textContaining('Nothing yet.'), findsOne);
    });
  });

  testApp('all of it fits the smallest window', (tester) async {
    final id = connectIn(ledger, 'A helper with quite a long name that goes on and on', {
      AgentAccess.totals,
      AgentAccess.changes,
    });
    for (final brightness in Brightness.values) {
      final app = await pump(
        tester,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
        brightness: brightness,
      );
      await host.ask(id, AgentTool.findTransactions, const {'search': 'kopi'});
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      app.places.replace(
        AgentsPlace(deed: const AgentDeedsQuery().answer(LedgerNow(ledger)).first.n),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await press(tester, button('Connect an AI app'));
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  test('a second app on the same port says so, and can listen once the first is closed', () async {
    connectIn(ledger);
    DesktopAgents open(int port) {
      final model = LedgerModel(LedgerDesk(ledger), Toasts());
      return DesktopAgents(
        model,
        Toasts(),
        Places(),
        safety: Safety.passing(),
        today: () => Demo.defaultToday,
        mayExport: (_) async => false,
        port: port,
      );
    }

    final first = open(0);
    await first.start();
    expect(first.isListening, isTrue);
    expect(first.port, isNot(0));
    final second = open(first.port);
    await second.start();
    expect(second.isListening, isFalse);
    expect(second.trouble, contains('uses port ${first.port}'));
    final port = first.port;
    await first.close();
    await second.tryAgain();
    expect(second.trouble, isNull);
    expect(second.port, port);
    await second.close();
  });

  group('the names', () {
    test('of a release never change, and a build for development has others', () {
      expect(releasePort, 27483);
      expect(devPort, isNot(releasePort));
      expect(agentsPort, devPort, reason: 'Tests are no release.');
      expect(serverName(build: ''), 'pursefolk');
      expect(serverName(), 'pursefolk-debug');
    });

    testWidgets('tell several ledgers apart, whatever they are called', (tester) async {
      final list = [
        for (final (id, name) in [
          ('first', 'Family'),
          ('abc123def', 'Family!'),
          ('xyz789uvw', '家庭'),
          ('q', 'Northwind Studio Private Limited'),
        ])
          NamedLedger(id: id, name: name, kind: LedgerKind.company),
      ];
      final names = [
        for (final ledger in list) serverName(switcher: _Switcher(list, ledger), build: ''),
      ];
      expect(names, [
        'pursefolk-family-first',
        'pursefolk-family-123def',
        'pursefolk-789uvw',
        'pursefolk-northwind-studio-pri',
      ]);
    });

    test('the program is beside the app, and a path with spaces is one word', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final mac = serverPath(
        executable: '/Applications/Debug Pursefolk.app/Contents/MacOS/Debug Pursefolk',
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final dir = Directory.systemTemp.createTempSync('agents_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final folder = dir.resolveSymbolicLinksSync(), link = '$folder/link';
      File('$folder/pursefolk-mcp').createSync();
      String path() => serverPath(executable: '$folder/pursefolk', link: link);
      expect(path(), '$folder/pursefolk-mcp');
      Link(link).createSync('$folder/pursefolk-mcp');
      expect(path(), link);
      // That of another build is not this one's.
      expect(
        serverPath(executable: '/opt/other/pursefolk', link: link),
        '/opt/other/pursefolk-mcp',
      );
      debugDefaultTargetPlatformOverride = null;

      expect(mac, '/Applications/Debug Pursefolk.app/Contents/Helpers/pursefolk-mcp');
      expect(Setup.quoted(mac), "'$mac'");
      expect(Setup.quoted('/usr/bin/pursefolk-mcp'), '/usr/bin/pursefolk-mcp');
      expect(Setup.quoted("/a/Mei's/b"), r"'/a/Mei'\''s/b'");
    });
  });
}

extension<T> on T {
  R let<R>(R Function(T it) use) => use(this);
}

class _Opens extends LedgerOpener {
  const _Opens(this._link) : super.trial('');
  final LedgerLink _link;

  @override
  Future<LedgerLink?> open() async => _link;
}

class _Switcher implements LedgerSwitcher {
  _Switcher(this.ledgers, this.current);
  @override
  final List<NamedLedger> ledgers;
  @override
  final NamedLedger current;
  @override
  bool get isMany => ledgers.length > 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
