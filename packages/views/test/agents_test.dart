import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());
  final at = DateTime(2030, 12, 16, 12), today = Day(2030, 12, 16);

  T make<T>(LedgerChange<T> change) => change.make(LedgerNow(ledger), (_) {}) as T;
  T ask<T>(LedgerQuery<T> query) => query.answer(LedgerNow(ledger));
  Agent connect([String name = 'Claude Desktop']) => make(ConnectAgent(name, at: at)).agent;
  List<String> record() => [for (final deed in ask(const AgentDeedsQuery())) deed.what];

  group('an agent', () {
    test('starts with little, and has a secret that nothing on screen has', () {
      final (:agent, :key) = make(ConnectAgent(' Claude Desktop ', at: at));
      expect(agent.name, 'Claude Desktop');
      expect(agent.access, {AgentAccess.totals});
      expect(agent.firstDay(today), Day(2029, 12, 16));
      expect(agent.until, DateTime(2031, 1, 15, 12));
      expect(key, hasLength(43));
      expect(ask(const AgentKeysQuery()), {agent.id: key});
      expect(ask(const AgentsQuery()).single.lastSeen, isNull);
      expect(ledger.changes.log(), isEmpty, reason: 'other devices don’t get it');
    });

    test('has a name of its own that fits on a line', () {
      connect();
      for (final bad in ['', '  ', 'a\nb', 'x' * 65, 'claude desktop']) {
        expect(() => connect(bad), throwsA(isA<LedgerTrouble>()), reason: bad);
      }
    });

    test('sees months back to a day that there is', () {
      final agent = connect();
      Day? first(int? months, Day today) => agent.having(monthsBack: (months,)).firstDay(today);
      expect(first(3, Day(2030, 5, 31)), Day(2030, 2, 28));
      expect(first(12, Day(2030, 1, 1)), Day(2029, 1, 1));
      expect(first(1, Day(2030, 1, 15)), Day(2029, 12, 15));
      expect(first(null, today), isNull);
    });

    test('gets more only if something is new to it', () {
      final agent = connect().having(accounts: ({'Assets:A'},));
      bool isMore(Agent other) => other.isMoreThan(agent, at);
      expect(isMore(agent), isFalse);
      expect(isMore(agent.having(access: {})), isFalse);
      expect(isMore(agent.having(accounts: ({},))), isFalse);
      expect(isMore(agent.having(monthsBack: (3,))), isFalse);
      expect(isMore(agent.having(until: (at,))), isFalse);
      expect(isMore(agent.having(access: {AgentAccess.transactions})), isTrue);
      expect(isMore(agent.having(accounts: ({'Assets:B'},))), isTrue);
      expect(isMore(agent.having(accounts: (null,))), isTrue);
      expect(isMore(agent.having(monthsBack: (24,))), isTrue);
      expect(isMore(agent.having(monthsBack: (null,))), isTrue);
      expect(isMore(agent.having(until: (null,))), isTrue);
    });

    test('is changed and disconnected, all of which the record says', () {
      final agent = connect(), key = ask(const AgentKeysQuery())[agent.id];
      make(
        ChangeAgent(
          agent.having(
            access: {AgentAccess.totals, AgentAccess.transactions},
            accounts: ({'Assets:Cash'},),
            monthsBack: (null,),
            until: (null,),
          ),
          at: at,
        ),
      );
      final changed = ask(const AgentsQuery()).single;
      expect(changed.access, {AgentAccess.totals, AgentAccess.transactions});
      expect(changed.accounts, {'Assets:Cash'});
      expect((changed.monthsBack, changed.until), (null, null));
      expect(ask(const AgentKeysQuery())[agent.id], key);
      make(DisconnectAgent(agent.id, at: at));
      expect(ask(const AgentsQuery()), isEmpty);
      expect(ask(const AgentKeysQuery()), isEmpty);
      expect(() => make(ChangeAgent(changed, at: at)), throwsA(isA<LedgerTrouble>()));
      expect(record(), [
        'You disconnected it',
        'You let it in until you disconnect it',
        'You let it see all years',
        'You let it see only Cash',
        'You turned on “All transactions”',
        'You connected it',
      ]);
      make(const ClearAgentRecord());
      expect(record(), isEmpty);
    });

    AgentAnswer answer(Agent agent, {DateTime? time, AgentTool tool = AgentTool.getAccess}) => make(
      AnswerAgent(
        agent.id,
        tool,
        const {},
        at: time ?? at,
        today: today,
        isLocked: false,
        areHidden: false,
      ),
    );
    DateTime after(int hours) => at.add(Duration(hours: hours));

    test('can’t ask until the record of what it did has to go', () {
      final agent = connect(), other = connect('Codex');
      for (var i = 0; i < 2000; i++) {
        expect(answer(agent, time: after(1)).isRefused, isFalse);
      }
      for (var i = 0; i < 3; i++) {
        final refused = answer(agent, time: after(2));
        expect(refused.isRefused, isTrue);
        expect(refused.text, contains('tomorrow'));
      }
      expect(answer(other).isRefused, isFalse);
      final deeds = ask(AgentDeedsQuery(agentId: agent.id, limit: 5000));
      expect(deeds, hasLength(2002), reason: 'with one line for all that was too much');
      expect(deeds.first.given, endsWith('It asked for this 3 times, the last on 2030-12-16.'));
      expect(deeds.last.what, 'You connected it');
      expect(answer(agent, time: after(26)).isRefused, isFalse);
      expect(answer(agent, time: after(-24)).isRefused, isFalse, reason: 'the clock was wrong');
      make(ChangeAgent(agent, at: after(3)));
      expect(answer(agent, time: after(3)).isRefused, isFalse, reason: 'the person lets it go on');
    });

    test('that is refused again and again doesn’t use up what it may ask', () {
      final agent = connect();
      for (var i = 0; i < 3000; i++) {
        expect(answer(agent, tool: AgentTool.findTransactions).isRefused, isTrue);
      }
      expect(answer(agent, time: after(1), tool: AgentTool.listFiles).isRefused, isTrue);
      expect(answer(agent, time: after(1)).isRefused, isFalse);
      final deeds = ask(const AgentDeedsQuery());
      expect(deeds, hasLength(4));
      expect(deeds[2].given, contains('3000 times'));
      expect(ask(const AgentsQuery()).single.lastSeen, after(1));
    });

    test('keeps to the account it was let into, whatever that is called', () {
      const alder = 'Assets:Alder:3333', birch = 'Assets:Birch';
      ledger.save('Add', [Open(Head(Day(2030, 1, 1)), alder), Open(Head(Day(2030, 1, 1)), birch)]);
      final agent = connect();
      make(ChangeAgent(agent.having(accounts: ({alder},)), at: at));
      Set<String>? seen() => ask(const AgentsQuery()).single.accounts;
      expect(seen(), {alder});
      ledger.renameAccount(alder, 'Assets:Old');
      expect(seen(), {'Assets:Old'});
      ledger.renameAccount(birch, alder);
      expect(seen(), {'Assets:Old'}, reason: 'another account has that name now');
    });
  });
}
