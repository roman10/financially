import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
// Only the ledger opens databases, but nothing else can make its record fail.
// ignore: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/transactions/lines.dart';
import 'package:views/src/transactions/sides.dart';
import 'package:views/views.dart';

import 'files.dart';

typedef Json = Map<String, Object?>;

final _at = DateTime(2030, 12, 16, 12);
final _today = Day(2030, 12, 16);
const _all = {...AgentAccess.values};

T make<T>(Ledger ledger, LedgerChange<T> change) => change.make(LedgerNow(ledger), (_) {}) as T;

/// An agent that may do everything, unless said otherwise.
Agent connect(
  Ledger ledger, {
  String name = 'Helper',
  Set<AgentAccess> access = _all,
  Set<String>? accounts,
  int? monthsBack,
}) {
  final (:agent, key: _) = make(ledger, ConnectAgent(name, at: _at));
  final changed = agent.having(access: access, accounts: (accounts,), monthsBack: (monthsBack,));
  make(ledger, ChangeAgent(changed, at: _at));
  return changed;
}

AgentAnswer ask(
  Ledger ledger,
  Agent agent,
  AgentTool tool, {
  Json given = const {},
  DateTime? at,
  bool isLocked = false,
  bool areHidden = false,
  bool? isAgreed,
}) => make(
  ledger,
  AnswerAgent(
    agent.id,
    tool,
    given,
    at: at ?? _at,
    today: _today,
    isLocked: isLocked,
    areHidden: areHidden,
    isAgreed: isAgreed,
  ),
);

/// What it got, which wasn't refused.
Json get(Ledger ledger, Agent agent, AgentTool tool, [Json given = const {}]) {
  final answer = ask(ledger, agent, tool, given: given);
  expect(answer.isRefused, isFalse, reason: answer.text);
  return jsonDecode(answer.text) as Json;
}

String refusal(Ledger ledger, Agent agent, AgentTool tool, [Json given = const {}]) {
  final answer = ask(ledger, agent, tool, given: given);
  expect(answer.isRefused, isTrue, reason: answer.text);
  return answer.text;
}

String refusalOrText(Ledger ledger, Agent agent, AgentTool tool) => ask(ledger, agent, tool).text;

List<AgentDeed> deeds(Ledger ledger) => [
  for (final deed in const AgentDeedsQuery(limit: 100000).answer(LedgerNow(ledger)))
    if (deed.kind != AgentDeedKind.access) deed,
];
AgentDeed last(Ledger ledger) => deeds(ledger).first;

List<Json> list(Object? all) => (all! as List<Object?>).cast();
Object? at(Json json, List<String> path) =>
    path.fold<Object?>(json, (inner, name) => (inner as Json?)?[name]);

/// A file with a row of 30 July from the bank for an account, and two others.
Ledger banks() {
  final ledger = Ledger.inMemory();
  addTearDown(ledger.close);
  return ledger..importStatements([
    bankFile('Alder', '111122223333', [
      ('07-01', '5000', 'SALARY'),
      ('07-10', '-1500', 'TRANSFER TO BIRCH 444455556666'),
      ('07-30', '-12.50', 'KITE CAFE 9'),
    ]),
    bankFile('Birch', '444455556666', [
      ('07-10', '1500', 'TRANSFER FROM ALDER 111122223333'),
      ('07-20', '-777.70', 'SECRET SHOP'),
    ]),
  ]);
}

const _alder = 'Assets:Alder:3333', _birch = 'Assets:Birch:6666';
const _alderName = 'Alder •••• 3333', _birchName = 'Birch •••• 6666';

/// The newest that an agent did, which the app's own work can follow.
Batch byAgent(Ledger ledger) =>
    ledger.changes.log(limit: 5).firstWhere((batch) => batch.actor == Actor.agent);

void main() {
  tearDown(() => Money.isHidden = false);

  group('an agent that asks', () {
    test('gets nothing if it isn’t connected, and there is nothing to write it under', () {
      final ledger = banks(), agent = connect(ledger);
      make(ledger, DisconnectAgent(agent.id, at: _at));
      expect(() => ask(ledger, agent, AgentTool.getAccess), throwsA(isA<LedgerTrouble>()));
      expect(deeds(ledger), isEmpty);
    });

    test('hears the first reason of several, and the record has it', () {
      final ledger = banks(), agent = connect(ledger, access: {});
      const wrong = {'bad': true};
      AgentAnswer nets({DateTime? at, required bool isLocked}) =>
          ask(ledger, agent, AgentTool.getNetWorth, given: wrong, at: at, isLocked: isLocked);

      expect(nets(at: DateTime(2031, 2), isLocked: true).text, startsWith('Your time'));
      expect((last(ledger).kind, last(ledger).needed), (AgentDeedKind.refused, null));
      expect(nets(isLocked: true).text, startsWith('Pursefolk is locked'));
      expect(last(ledger).needed, AgentAccess.whileLocked);
      expect(nets(isLocked: false).text, contains('“Totals”'));
      final AgentDeed(:needed, :given, :what) = last(ledger);
      expect(
        (needed, given, what),
        (AgentAccess.totals, '“Totals” is off for it.', AgentTool.getNetWorth.title),
      );
      final other = connect(ledger, name: 'Other', access: {AgentAccess.totals});
      expect(
        refusal(ledger, other, AgentTool.getNetWorth, wrong),
        'get_net_worth only takes month.',
      );
      expect(deeds(ledger), hasLength(4));
    });

    test('needs what each tool needs, and nothing for what it may do', () {
      final ledger = banks(), agent = connect(ledger, access: {});
      for (final tool in AgentTool.values) {
        final answer = ask(ledger, agent, tool);
        expect(answer.isRefused, tool.needs.isNotEmpty, reason: tool.id);
        expect(last(ledger).needed, tool.needs.firstOrNull);
      }
      final json = get(ledger, agent, AgentTool.getAccess);
      expect(json['allowed'], isEmpty);
      expect(json['tools'], ['get_access']);
      expect(json['accounts'], 'all');
      expect(ask(ledger, agent, AgentTool.getAccess, isLocked: true).isRefused, isTrue);
      final late = ask(ledger, agent, AgentTool.getAccess, at: DateTime(2032));
      expect(late.isRefused, isTrue);
    });

    test('is answered by a locked app only if it may be', () {
      final ledger = banks();
      final agent = connect(ledger);
      expect(ask(ledger, agent, AgentTool.getNetWorth, isLocked: true).isRefused, isFalse);
    });

    test('has to ask for something that there can be, and never hears its own words', () {
      final ledger = banks(), agent = connect(ledger), long = 'z' * 100000;
      final wrong = <(AgentTool, Json)>[
        (AgentTool.getAccess, {'month': '2030-07'}),
        (AgentTool.getNetWorth, {'month': 7}),
        (AgentTool.getNetWorth, {'month': '2030-13'}),
        (AgentTool.getNetWorth, {'month': '2030-7'}),
        (AgentTool.getNetWorth, {'month': null}),
        (AgentTool.getCashFlow, {'from': '2030-07', 'to': '2030-06'}),
        (AgentTool.findTransactions, {'from': '2030-02-30'}),
        (AgentTool.findTransactions, {'from': '2030-07-02', 'to': '2030-07-01'}),
        (AgentTool.findTransactions, {'limit': 0}),
        (AgentTool.findTransactions, {'limit': 201}),
        (AgentTool.findTransactions, {'limit': '5'}),
        (AgentTool.findTransactions, {'limit': 1.5}),
        (AgentTool.findTransactions, {'offset': -1}),
        (AgentTool.findTransactions, {'min_amount': '-1'}),
        (AgentTool.findTransactions, {'min_amount': '9', 'max_amount': '1'}),
        (AgentTool.findTransactions, {'unsorted': 'yes'}),
        (AgentTool.findTransactions, {'search': long}),
        (AgentTool.findTransactions, {long: 1}),
        (AgentTool.findTransactions, {'account': 'zzzz'}),
        (AgentTool.findTransactions, {'account': ''}),
        (AgentTool.findTransactions, {'account': _alder}),
        (AgentTool.getTransaction, {}),
        (AgentTool.getTransaction, {'id': long}),
        (
          AgentTool.getTransaction,
          {
            'id': ['zzzz'],
          },
        ),
        (AgentTool.readFile, {'id': 'zzzz'}),
        (AgentTool.exportLedger, {'lines': 2001}),
      ];
      for (final (tool, given) in wrong) {
        final text = refusal(ledger, agent, tool, given);
        expect(text, isNot(contains('zz')));
        expect(text.length, lessThan(200));
        expect(text, isNot(contains('\n')));
        final AgentDeed(:kind, :asked, given: why) = last(ledger);
        expect(kind, AgentDeedKind.refused);
        expect(asked.length, lessThan(200));
        expect(why, isNotEmpty);
      }
      expect(deeds(ledger), hasLength(wrong.length));
      expect(
        list(get(ledger, agent, AgentTool.findTransactions, {'limit': 1.0})['transactions']),
        hasLength(1),
      );
    });

    test('leaves a record of what it asked and got', () {
      final ledger = banks(), agent = connect(ledger);
      final found = ask(
        ledger,
        agent,
        AgentTool.findTransactions,
        given: {'account': _alderName, 'min_amount': '1000', 'unsorted': true},
        areHidden: true,
      );
      final json = jsonDecode(found.text) as Json, deed = last(ledger);
      expect(
        (deed.kind, deed.what, deed.wereHidden),
        (AgentDeedKind.read, AgentTool.findTransactions.title, true),
      );
      expect(deed.asked, 'account: Alder •••• 3333, at least: 1000, not sorted yet');
      expect(deed.given, '1 transaction: days, payees and amounts');
      expect(deed.entryIds, [list(json['transactions']).single['id']]);
      get(ledger, agent, AgentTool.getTransaction, {'id': deed.entryIds.single});
      expect(last(ledger).asked, 'transaction: Salary on 2030-07-01');
    });

    test('gets every digit while amounts are hidden', () {
      final ledger = banks(), agent = connect(ledger);
      String all() => [
        for (final tool in [
          AgentTool.getNetWorth,
          AgentTool.getCashFlow,
          AgentTool.findTransactions,
          AgentTool.getInvestments,
        ])
          jsonEncode(get(ledger, agent, tool)),
      ].join();
      final shown = all();
      Money.isHidden = true;
      expect(all(), shown);
      expect(shown, allOf(contains('777.70'), isNot(contains('••••-'))));
      expect(Money.isHidden, isTrue);
    });
  });

  group('if nothing can be written down', () {
    late Ledger ledger;
    late Agent agent;
    late void Function(String when) fail;
    setUp(() {
      final folder = Directory.systemTemp.createTempSync('agents_answer');
      final path = '${folder.path}/a.fin';
      ledger = Ledger.open(path)
        ..importStatements([
          bankFile('Alder', '1234', [('07-30', '-12.50', 'KITE CAFE 9')]),
        ]);
      agent = connect(ledger);
      fail = (when) {
        final db = sqlite3.open(path)
          ..execute(
            'CREATE TRIGGER no BEFORE $when ON agent_record '
            "BEGIN SELECT RAISE(ABORT, 'no'); END",
          );
        db.close();
      };
      addTearDown(() {
        ledger.close();
        folder.deleteSync(recursive: true);
      });
    });
    Json lunch() => {'title': 'Lunch', 'amount': '9', 'day': '2030-07-30', 'account': 'Cash'};

    test('the agent gets nothing, and nothing changes', () {
      final id = list(get(ledger, agent, AgentTool.findTransactions)['transactions']).single['id'];
      final fileId = list(get(ledger, agent, AgentTool.listFiles)['files']).single['id'];
      final before = ledger.exportBeancount(), changes = ledger.changes.length;
      fail('INSERT');
      final asked = <AgentTool, Json>{
        AgentTool.getTransaction: {'id': id},
        AgentTool.readFile: {'id': fileId},
        AgentTool.suggestCategory: {'id': id, 'category': 'Eating out'},
        AgentTool.fileTransaction: {'id': id, 'category': 'Eating out'},
        AgentTool.addEntry: lunch(),
      };
      for (final tool in AgentTool.values) {
        expect(
          () => ask(ledger, agent, tool, given: asked[tool] ?? const {}, isAgreed: true),
          throwsA(isA<FileSystemException>()),
          reason: tool.id,
        );
      }
      // Not even why it was refused.
      expect(
        () => ask(ledger, agent, AgentTool.getNetWorth, isLocked: true, at: DateTime(2040)),
        throwsA(isA<FileSystemException>()),
      );
      expect((ledger.exportBeancount(), ledger.changes.length), (before, changes));
    });

    test('a change is taken back if the record can’t say what it was', () {
      final before = ledger.exportBeancount();
      fail('UPDATE');
      expect(
        () => ask(ledger, agent, AgentTool.addEntry, given: lunch()),
        throwsA(isA<FileSystemException>()),
      );
      expect(ledger.exportBeancount(), before);
      expect(last(ledger).given, 'Not finished');
    });
  });

  group('an agent that may see everything', () {
    late Ledger demo;
    late Agent agent;
    late LedgerNow now;
    setUpAll(() {
      Demo().fill(demo = Ledger.inMemory());
      agent = connect(demo);
      now = LedgerNow(demo);
    });
    tearDownAll(() => demo.close());

    test('gets the net worth of the first screen, account by account', () {
      final newest = OverviewQuery(today: _today).answer(now)!;
      for (final month in [null, newest.newest + -1, newest.newest + -5]) {
        final shown = OverviewQuery(month: month, today: _today).answer(now)!;
        final json = get(demo, agent, AgentTool.getNetWorth, {'month': ?month?.toString()});
        expect(json['month'], '${shown.month}');
        expect(json['on'], shown.day.iso);
        expect(Money(Decimal.parse(json['net_worth']! as String), 'SGD').text, shown.worth.text);
        expect(
          {
            for (final row in list(json['accounts']))
              row['account']: switch (row['worth']) {
                final String worth => Money(Decimal.parse(worth), 'SGD').text,
                _ => null,
              },
          },
          {
            for (final AccountGroup(:rows) in shown.groups)
              for (final row in rows)
                // One that was empty then needs no line.
                if (row.worth?.amount.isZero != true) row.name: row.worth?.text,
          },
        );
        final problems = {
          for (final AccountGroup(:rows) in shown.groups)
            for (final row in rows)
              if (row.trouble.isNotEmpty || row.missing.isNotEmpty) row.name,
        };
        expect({
          for (final row in list(json['accounts']))
            if (row.containsKey('problem')) row['account'],
        }, problems);
      }
    });

    test('gets what a report says came in and went out', () {
      final report = ReportQuery(today: _today).answer(now)!;
      final json = get(demo, agent, AgentTool.getCashFlow, {
        'from': '${report.months.first}',
        'to': '${report.months.last}',
      });
      final months = [for (final month in report.months) '$month'];
      Decimal cents(Decimal amount) => amount.withScale(2);
      for (final (rows, shown) in [
        (list(json['spending']), report.wentOut),
        (list(json['income']), report.cameIn),
      ]) {
        expect({for (final row in rows) row['category']}, {for (final row in shown) row.name});
        for (final row in shown) {
          final its = rows.singleWhere((each) => each['category'] == row.name);
          for (final (i, month) in months.indexed) {
            final amount = at(its, ['by_month', month]) as String?;
            expect(
              amount == null ? Decimal.zero : Decimal.parse(amount),
              cents(row.amounts[i]),
              reason: '${row.name} in $month',
            );
          }
        }
      }
      Decimal total(String name) => Decimal.parse(at(json, [name, 'total'])! as String);
      expect(total('came_in'), cents(report.all.cameIn));
      expect(total('went_out'), cents(report.all.wentOut));
      final notes = (json['notes']! as List<Object?>).join('\n');
      for (final name in report.missing.expand((names) => names).toSet()) {
        expect(notes, contains('$name has no file for'));
      }
    });

    test('finds the transactions that the app’s own list shows', () {
      final names = now.names;
      final filters = <(Json, TransactionFilter)>[
        ({}, const TransactionFilter()),
        ({'unsorted': true}, const TransactionFilter(isUnsorted: true)),
        ({'search': 'kite'}, const TransactionFilter(search: 'kite')),
        for (final BankAccountState(:name) in demo.bankAccounts)
          ({'account': names.of(name)}, TransactionFilter(account: name)),
        for (final (:account, :name) in names.categories)
          ({'category': name}, TransactionFilter(category: account)),
      ];
      for (final (given, filter) in filters) {
        final shown = Lines.of(now).where(filter, today: _today).toList();
        final rows = <Json>[];
        var json = <String, Object?>{'next': ''};
        while (json.containsKey('next')) {
          json = get(demo, agent, AgentTool.findTransactions, {
            ...given,
            'limit': 200,
            'offset': rows.length,
          });
          rows.addAll(list(json['transactions']));
        }
        expect(json['count'], shown.length, reason: '$given');
        expect(
          [for (final row in rows) (row['id'], row['day'])],
          [for (final one in shown) (one.row.entryId, one.row.day.iso)],
        );
        expect(
          [for (final row in rows) row['unsorted'] ?? false],
          [for (final one in shown) one.row.isUnsorted],
        );
        final sums = {'came_in': <String, Decimal>{}, 'went_out': <String, Decimal>{}};
        for (final Put(:currency, :number) in [for (final line in shown) ...line.counted]) {
          if (number.isZero) continue;
          final sum = sums[number.isNegative ? 'went_out' : 'came_in']!;
          sum[currency] = (sum[currency] ?? Decimal.zero) + number.abs();
        }
        for (final MapEntry(key: name, value: sum) in sums.entries) {
          expect(
            {
              for (final one in list(at(json, ['all_together', name])))
                one['currency']: Decimal.parse(one['amount']! as String),
            },
            sum,
            reason: '$given $name',
          );
        }
      }
    });

    test('gets the investments that the app shows', () {
      final shown = InvestmentsQuery(today: _today).answer(now);
      final json = get(demo, agent, AgentTool.getInvestments);
      expect(
        [
          for (final row in list(json['held']))
            Money(Decimal.parse(row['worth']! as String), row['currency']! as String).text,
        ],
        [for (final one in shown.held) one.worth!.text],
      );
      expect(json.containsKey('dividends_of_unknown_investments'), isTrue);
    });

    test('reads each row of a file, and what is behind a transaction', () {
      final files = list(get(demo, agent, AgentTool.listFiles)['files']);
      expect(files, hasLength(demo.changes.all('file').length));
      for (final file in files.take(12)) {
        final json = get(demo, agent, AgentTool.readFile, {'id': file['id'], 'limit': 200});
        expect(list(json['rows']), hasLength(file['rows']! as int));
        expect(list(json['rows']).every((row) => row['text'] != null), isTrue);
      }
      final some = get(demo, agent, AgentTool.readFile, {'id': files.first['id'], 'limit': 2});
      expect(list(some['rows']), hasLength(2));
      expect(some['next'], contains('offset 2'));

      final rows = list(get(demo, agent, AgentTool.findTransactions)['transactions']);
      final one = get(demo, agent, AgentTool.getTransaction, {'id': rows.first['id']});
      expect(list(one['in_files']), isNotEmpty);
      expect(one['can_be_filed'], isTrue);
    });
  });

  group('an agent with limits', () {
    late Ledger demo;
    setUpAll(() => Demo().fill(demo = Ledger.inMemory()));
    tearDownAll(() => demo.close());

    test('gets nothing of what it can’t see, whatever it asks for', () {
      final now = LedgerNow(demo), names = now.names;
      final accounts = {for (final state in demo.bankAccounts) state.name};
      final limits = <(Set<String>?, int?)>[
        for (final account in accounts) ({account}, null),
        for (final account in accounts) ({account}, 3),
        ({'Assets:Cash', 'Liabilities:UOB:Card:4417'}, 2),
        (<String>{}, null),
        (null, 3),
      ];
      final sides = Sides.of(now).all;
      for (final (i, (visible, months)) in limits.indexed) {
        final agent = connect(demo, name: 'Agent $i', accounts: visible, monthsBack: months);
        final first = agent.firstDay(_today), reason = '$visible since $first';
        // Without what the answers are made with, so that a mistake there shows.
        bool isSeen(Transaction entry) =>
            (first == null || entry.day.compareTo(first) >= 0) &&
            (visible == null || entry.postings.any((p) => visible.contains(p.account)));
        final seen = [
          for (final side in sides)
            if (isSeen(side.entry)) side.entry,
        ];
        final unseen = [
          for (final side in sides)
            if (!isSeen(side.entry)) side.entry,
        ];
        Set<String> textsOf(List<Transaction> entries) => {
          for (final entry in entries) ...[now.titleOf(entry), ?entry.payee, ?entry.narration],
        }..removeWhere((text) => text.length < 4);
        Set<String> amountsOf(List<Transaction> entries) => {
          for (final entry in entries)
            for (final posting in entry.postings)
              if (posting.number case final number?) '${number.abs().trimmed.withScale(2)}',
        };
        final hiddenIds = {for (final entry in unseen) entry.id!};
        final seenTexts = textsOf(seen).join('\n').toLowerCase();
        final hiddenTexts = {
          for (final text in textsOf(unseen))
            if (!seenTexts.contains(text.toLowerCase())) text,
        };
        // A sum can be the same as a small amount by chance.
        final hiddenAmounts = {
          for (final amount in amountsOf(unseen).difference(amountsOf(seen)))
            if (amount.length > 5) amount,
        };
        final hiddenAccounts = accounts.where((name) => !(visible ?? accounts).contains(name));
        final hiddenNames = {for (final name in hiddenAccounts) names.of(name)};
        final hiddenNumbers = {
          for (final state in demo.bankAccounts)
            if (hiddenAccounts.contains(state.name) && state.account.number.length > 3)
              state.account.number,
        };
        expect(hiddenIds, isNotEmpty);

        final answers = <String>[];
        String hear(AgentTool tool, [Json given = const {}]) {
          final AgentAnswer(:text) = ask(demo, agent, tool, given: given);
          answers.add(text);
          return text;
        }

        for (final tool in AgentTool.values) {
          if (!tool.isChange) hear(tool);
        }
        for (var back = 0; back < 16; back++) {
          final month = '${Day(2030, 12, 1).month + -back}';
          hear(AgentTool.getNetWorth, {'month': month});
          hear(AgentTool.getCashFlow, {'from': month, 'to': '2030-12'});
          hear(AgentTool.getCashFlow, {'from': month, 'to': month});
        }
        var offset = 0;
        final ids = <String>{};
        while (true) {
          final json = jsonDecode(
            hear(AgentTool.findTransactions, {'limit': 200, 'offset': offset}),
          ) as Json;
          final rows = list(json['transactions']);
          ids.addAll([for (final row in rows) row['id']! as String]);
          offset += rows.length;
          answers.add(jsonEncode(rows));
          if (!json.containsKey('next')) break;
        }
        for (final id in ids) {
          hear(AgentTool.getTransaction, {'id': id});
        }
        for (final file in list((jsonDecode(hear(AgentTool.listFiles)) as Json)['files'])) {
          hear(AgentTool.readFile, {'id': file['id'], 'limit': 200});
        }
        // Something hidden is as if it weren't there.
        for (final tool in [AgentTool.getTransaction, AgentTool.fileTransaction]) {
          final more = tool.isChange ? {'category': 'Eating out'} : const <String, Object?>{};
          final nothing = refusal(demo, agent, tool, {'id': 'no such id', ...more});
          for (final id in hiddenIds.take(40)) {
            expect(hear(tool, {'id': id, ...more}), nothing, reason: reason);
          }
        }
        final noFile = refusal(demo, agent, AgentTool.readFile, {'id': 'no such id'});
        final listed = answers.join('\n');
        for (final Item(:id) in demo.changes.all('file')) {
          if (!listed.contains(id)) expect(hear(AgentTool.readFile, {'id': id}), noFile);
        }
        for (final name in hiddenNames) {
          for (final (tool, more) in [
            (AgentTool.findTransactions, const <String, Object?>{}),
            (AgentTool.addEntry, {'title': 'A', 'amount': '1', 'day': '2030-12-01'}),
          ]) {
            expect(
              hear(tool, {'account': name, ...more}),
              refusal(demo, agent, tool, {'account': 'no such name', ...more}),
            );
          }
        }
        // It doesn't hear either how many a search for something hidden would find.
        for (final text in [...hiddenTexts.take(15), ...hiddenNumbers, ...hiddenAmounts.take(15)]) {
          final json = jsonDecode(hear(AgentTool.findTransactions, {'search': text})) as Json;
          for (final row in list(json['transactions'])) {
            expect(ids, contains(row['id']));
          }
        }

        final all = answers.join('\n'), small = all.toLowerCase();
        bool isNumberIn(String number) =>
            RegExp('(?<![\\d.])${RegExp.escape(number)}(?!\\d)').hasMatch(all);
        expect(hiddenIds.where(all.contains), isEmpty, reason: '$reason ids');
        expect(
          hiddenTexts.where((text) => small.contains(text.toLowerCase())),
          isEmpty,
          reason: '$reason texts',
        );
        // Sums of what it can see are round now and then.
        final rows = answers.where(
          (text) => !text.contains('"net_worth"') && !text.contains('"went_out"'),
        );
        final inRows = rows.join('\n');
        expect(
          hiddenAmounts.where(
            (amount) => amount.endsWith('.00') ? inRows.contains('"$amount"') : isNumberIn(amount),
          ),
          isEmpty,
          reason: '$reason amounts',
        );
        expect(hiddenNames.where(all.contains), isEmpty, reason: '$reason names');
        expect(hiddenNumbers.where(isNumberIn), isEmpty, reason: '$reason numbers');
        expect(all, isNot(matches(RegExp('(Assets|Liabilities|Expenses|Income|Equity):'))));
        if (first != null) {
          final early = {
            for (final match in RegExp(r'"(20\d\d-\d\d-\d\d)"').allMatches(all))
              if (match[1]!.compareTo(first.iso) < 0) match[1],
          };
          expect(early, isEmpty, reason: '$reason days');
        }
      }
    });

    test('gets sums of what it can see, which its own list explains', () {
      final agent = connect(demo, name: 'Sums', accounts: {'Assets:UOB:3334'}, monthsBack: 3);
      final json = get(demo, agent, AgentTool.getCashFlow, {'from': '2030-10', 'to': '2030-10'});
      final found = get(demo, agent, AgentTool.findTransactions, {
        'from': '2030-10-01',
        'to': '2030-10-31',
      });
      for (final name in ['came_in', 'went_out']) {
        expect(at(json, [name, 'total']), list(at(found, ['all_together', name])).single['amount']);
      }
      final worth = get(demo, agent, AgentTool.getNetWorth);
      final shown = OverviewQuery(today: _today).answer(LedgerNow(demo))!;
      final uob = shown.groups
          .expand((group) => group.rows)
          .singleWhere((row) => row.account == 'Assets:UOB:3334');
      expect(Money(Decimal.parse(worth['net_worth']! as String), 'SGD').text, uob.worth!.text);
      expect(refusal(demo, agent, AgentTool.getNetWorth, {'month': '2030-08'}), contains('since'));
      expect(refusal(demo, agent, AgentTool.exportLedger), contains('all accounts'));
    });

    test('sees a transfer without who is on the other side', () {
      final ledger = banks(), agent = connect(ledger, accounts: {_birch});
      final rows = list(get(ledger, agent, AgentTool.findTransactions)['transactions']);
      final transfer = rows.singleWhere((row) => row['kind'] == 'transfer');
      expect(
        (transfer['title'], transfer['from'], transfer['to'], transfer['amount']),
        ('Transfer', 'another account', _birchName, '1500.00'),
      );
      final file = list(get(ledger, agent, AgentTool.listFiles)['files']).single;
      final read = get(ledger, agent, AgentTool.readFile, {'id': file['id']});
      expect(
        [for (final row in list(read['rows'])) row['text']],
        ['another account', 'SECRET SHOP'],
      );
      expect(
        refusal(ledger, agent, AgentTool.fileTransaction, {
          'id': transfer['id'],
          'category': 'Groceries',
        }),
        contains('only the person'),
      );

      final both = connect(ledger, name: 'Both', accounts: {_alder, _birch});
      final all = list(get(ledger, both, AgentTool.findTransactions)['transactions']);
      final whole = all.singleWhere((row) => row['kind'] == 'transfer');
      expect((whole['from'], whole['to']), (_alderName, _birchName));
    });

    test('sees its part of a file about several accounts, and not what that is called', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      final parts = [
        bankFile('Alder', '111122223333', [('07-01', '-10.10', 'OAK'), ('07-20', '-11.11', 'ELM')]),
        bankFile('Birch', '444455556666', [('07-02', '-88.88', 'SECRET SHOP')]),
      ];
      ledger.importStatements([
        StatementFile(
          name: 'Alder and Birch 444455556666.pdf',
          bytes: utf8.encode('both'),
          format: 'test',
          statements: [for (final part in parts) ...part.statements],
        ),
      ]);
      Json only(Agent agent) => list(get(ledger, agent, AgentTool.listFiles)['files']).single;
      final whole = only(connect(ledger));
      expect((whole['name'], whole['rows']), ('Alder and Birch 444455556666.pdf', 3));

      final agent = connect(ledger, name: 'One', accounts: {_alder}), file = only(agent);
      final read = get(ledger, agent, AgentTool.readFile, {'id': file['id']});
      expect([for (final row in list(read['rows'])) row['text']], ['OAK', 'ELM']);
      expect(read['count'], 2);
      final found = list(get(ledger, agent, AgentTool.findTransactions)['transactions']);
      final one = get(ledger, agent, AgentTool.getTransaction, {'id': found.first['id']});
      expect(list(one['in_files']), hasLength(1));
      for (final json in [file, read, one]) {
        expect(
          jsonEncode(json),
          isNot(anyOf(contains('Birch'), contains('6666'), contains('SECRET'), contains('88.88'))),
        );
      }

      // Its name can have a day in it too. All of July 10 and later is from the last 5 months here.
      final late = Agent(
        id: agent.id,
        name: agent.name,
        access: _all,
        accounts: null,
        monthsBack: 5,
        until: null,
        since: _at,
        changed: _at,
      );
      make(ledger, ChangeAgent(late, at: _at));
      final cut = only(late);
      expect(cut.containsKey('name'), isFalse);
      expect((cut['rows'], cut['from']), (1, '2030-07-16'));
      expect(
        jsonEncode(get(ledger, late, AgentTool.readFile, {'id': cut['id']})),
        isNot(contains('OAK')),
      );
    });

    test('sees a transfer that a person typed without the other account', () {
      final ledger = banks()
        ..enter(
          'Moved',
          Transaction(
            Head(Day(2030, 8, 5)),
            payee: 'Savings',
            postings: [
              Posting(_birch, number: Decimal.parse('-60'), currency: 'SGD'),
              Posting('Assets:Cash', number: Decimal.parse('60'), currency: 'SGD'),
            ],
          ),
        );
      final agent = connect(ledger, accounts: {'Assets:Cash'});
      final json = get(ledger, agent, AgentTool.findTransactions);
      final row = list(json['transactions']).single;
      expect(
        (row['from'], row['to'], row['title'], row['amount']),
        ('another account', 'Cash', 'Transfer', '60.00'),
      );
      expect(jsonEncode(json), isNot(anyOf(contains('Birch'), contains('Savings'))));
      expect(
        get(ledger, agent, AgentTool.getTransaction, {'id': row['id']})['can_be_filed'],
        isFalse,
      );
    });

    test('gets nothing of what the bank wrote without “Bank files”', () {
      final ledger = banks();
      final agent = connect(ledger, access: {AgentAccess.totals, AgentAccess.transactions});
      final rows = list(get(ledger, agent, AgentTool.findTransactions)['transactions']);
      for (final row in rows) {
        final text = jsonEncode(get(ledger, agent, AgentTool.getTransaction, {'id': row['id']}));
        expect(text, isNot(anyOf(contains('in_files'), contains('.csv'), contains('KITE CAFE 9'))));
      }
      int found(Agent agent) =>
          get(ledger, agent, AgentTool.findTransactions, {'search': '444455556666'})['count']!
              as int;
      expect(found(agent), 0);
      expect(found(connect(ledger, name: 'Reader')), greaterThan(0));
    });
  });

  group('an agent with limits, in a ledger that is full of names', () {
    /// Its first account can be seen, with cash and a debt. Everything else can't, and is in what the
    /// bank and the person wrote in many ways.
    Ledger full() {
      final folder = Directory.systemTemp.createTempSync('agents_full');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/a.beancount')
        ..writeAsStringSync('''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Piggy-Bank
2030-01-01 open Assets:Savings
2030-01-01 open Assets:Zurich-Safe
2030-01-01 open Assets:Orchard-Penthouse
2030-01-01 open Assets:Closed-Heron
2030-01-01 open Liabilities:Flat-Debt
  pays-for: Assets:Orchard-Penthouse
2030-01-01 open Expenses:Interest
2030-01-01 open Expenses:Zebra-Rescue
2030-01-01 open Expenses:Hotel
2030-01-01 open Equity:Start
2030-06-01 close Assets:Closed-Heron
2030-07-02 * "Start"
  Liabilities:Flat-Debt  -900.10 SGD
  Equity:Start  900.10 SGD
2030-07-12 * "Moved" "to the mountain stash" #mountain-stash
  Assets:Cash  -70.21 SGD
  Assets:Zurich-Safe  70.21 SGD
2030-07-13 * "Grand Hotel" "half from the mountain stash" #mountain-stash
  Expenses:Hotel  100.44 SGD
  Assets:Cash  -40.22 SGD
  Assets:Zurich-Safe  -60.22 SGD
2030-07-13 * "a gift, half from the mountain stash"
  Expenses:Hotel  50.44 SGD
  Assets:Cash  -20.22 SGD
  Assets:Zurich-Safe  -30.22 SGD
2030-07-14 * "Unseen"
  Expenses:Interest  5.55 SGD
  Expenses:Zebra-Rescue  6.66 SGD
  Assets:Zurich-Safe  -12.21 SGD
2030-07-15 * "Lunch" "with Tom" #trip
  Expenses:Hotel  9.09 SGD
  Assets:Cash  -9.09 SGD
2030-07-16 * "Snack" "with what the piggy bank had" #piggy-bank
  Expenses:Hotel  9.19 SGD
  Assets:Cash  -9.19 SGD
2030-07-17 * "Old Heron, closed"
  Expenses:Hotel  9.29 SGD
  Assets:Cash  -9.29 SGD
''');
      final alder = bankFile('Alder', '111122223333', [
        ('07-01', '5000', 'SALARY'),
        ('07-03', '-61.01', 'TRANSFER TO 444455556666 10 JUL'),
        ('07-04', '-61.02', 'FAST PAYMENT 444455556666-001'),
        ('07-05', '-61.03', 'TRF 4444-5555-6666 REF 12'),
        ('07-06', '-61.04', 'GIRO 4444 5555 6666 7 JUL 2030'),
        ('07-07', '-61.05', 'TO XXXXXXXX6666/SGD'),
        ('07-08', '-61.06', 'Top Up Piggy Bank'),
        ('07-09', '-61.07', 'BANK PIGGY TOPUP'),
        ('07-10', '-61.08', 'piggybank-07'),
        ('07-11', '-61.09', 'SAFE ZURICH'),
        ('07-29', '-20.10', 'SAVINGS MART'),
        ('07-30', '-12.50', 'KITE CAFE 9'),
      ]);
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      return ledger
        ..importStatements([
          StatementFile(
            name: 'Alder to 4444-5555-6666.csv',
            bytes: alder.bytes,
            format: 'test',
            statements: alder.statements,
          ),
          bankFile('Birch', '444455556666', [('07-20', '-777.70', 'UNSEEN SHOP')], currency: 'USD'),
          bankFile('Cedar', '777788889999', [('07-20', '-778.70', 'UNSEEN SHOP')], currency: 'USD'),
        ])
        ..importBeancount(file.path);
    }

    const visible = {_alder, 'Assets:Cash', 'Liabilities:Flat-Debt'};
    const secrets = [
      '4444', '5555', '6666', '9999', 'birch', 'cedar', 'usd', 'piggy', 'zurich', 'mountain', //
      'stash', 'orchard', 'penthouse', 'zebra', 'heron', 'income, interest', 'expenses, interest',
      'unseen',
    ];

    test('hears none of them', () {
      final ledger = full(), agent = connect(ledger, accounts: visible);
      final names = LedgerNow(ledger).names;
      // The app does say them, or this would show nothing.
      expect(names.of('Liabilities:Flat-Debt'), 'Orchard penthouse loan');
      expect(names.of('Income:Interest'), 'Income, interest');
      expect(LedgerNow(ledger).mainCurrency, 'USD');

      final answers = <String>[
        for (final tool in AgentTool.values)
          if (!tool.isChange) ask(ledger, agent, tool).text,
      ];
      Json hear(AgentTool tool, [Json given = const {}]) {
        final json = get(ledger, agent, tool, given);
        answers.add(jsonEncode(json));
        return json;
      }

      hear(AgentTool.getCashFlow, {'from': '2030-07', 'to': '2030-07'});
      final rows = list(hear(AgentTool.findTransactions, {'limit': 200})['transactions']);
      expect(rows, hasLength(19));
      for (final row in rows) {
        hear(AgentTool.getTransaction, {'id': row['id']});
      }
      for (final file in list(hear(AgentTool.listFiles)['files'])) {
        hear(AgentTool.readFile, {'id': file['id']});
      }
      for (final secret in secrets) {
        expect(
          hear(AgentTool.findTransactions, {'search': secret})['count'],
          0,
          reason: 'a search for $secret',
        );
      }
      final all = answers.join('\n').toLowerCase().replaceAll(RegExp('"(id|file)":"[^"]*"'), '');
      expect(secrets.where(all.contains), isEmpty);
      // It isn't everything that is kept.
      for (final said in [
        'with tom',
        'trip',
        'lunch',
        'kite cafe',
        'savings mart',
        'grand hotel',
      ]) {
        expect(all, contains(said));
      }
    });

    test('hears names and a currency that its answers agree about, and can use them', () {
      final ledger = full(), agent = connect(ledger, accounts: visible);
      final json = get(ledger, agent, AgentTool.listCategories);
      final accounts = {for (final one in list(json['accounts'])) one['name']! as String};
      expect(accounts, {_alderName, 'Cash', 'Flat debt'});
      final worth = get(ledger, agent, AgentTool.getNetWorth);
      expect(worth['currency'], 'SGD');
      expect(
        accounts.containsAll([for (final row in list(worth['accounts'])) row['account']]),
        isTrue,
      );
      for (final name in accounts) {
        get(ledger, agent, AgentTool.findTransactions, {'account': name});
      }
      final categories = [
        ...at(json, ['categories', 'spending'])! as List<Object?>,
        ...at(json, ['categories', 'income'])! as List<Object?>,
      ];
      expect(categories, containsAll(['Hotel', 'Interest', 'Groceries']));
      for (final name in categories) {
        get(ledger, agent, AgentTool.findTransactions, {'category': name});
      }
      get(ledger, agent, AgentTool.addEntry, {
        'title': 'Cake',
        'amount': '5',
        'day': '2030-08-02',
        'account': 'Cash',
        'category': 'Hotel',
      });
      // The person did call it something else, but an agent can't try that out.
      expect(
        refusal(ledger, agent, AgentTool.findTransactions, {'account': 'Orchard penthouse loan'}),
        refusal(ledger, agent, AgentTool.findTransactions, {'account': 'no such name'}),
      );
    });

    test('doesn’t hear which category names there were before its first day', () {
      final ledger = full(), agent = connect(ledger, monthsBack: 4);
      final json = get(ledger, agent, AgentTool.listCategories);
      expect(jsonEncode(json['categories']), isNot(anyOf(contains('nterest,'), contains('Zebra'))));
      expect(at(json, ['categories', 'income']), contains('Interest'));
    });

    test('gets its own words back, whatever names are in them', () {
      final ledger = full(), agent = connect(ledger, accounts: visible);
      for (final title in ['Piggy Bank', 'To 6666', 'Zurich safe', 'Purple cow']) {
        final json = get(ledger, agent, AgentTool.addEntry, {
          'title': title,
          'amount': '5',
          'day': '2030-08-02',
          'account': 'Cash',
        });
        final one = get(ledger, agent, AgentTool.getTransaction, {'id': json['id']});
        expect((one['title'], one['no_title']), (title, null));
      }
    });

    test('still gets its own words after a person filed the entry, and never a person’s', () {
      final ledger = full(), agent = connect(ledger, accounts: visible);
      final id =
          get(ledger, agent, AgentTool.addEntry, {
                'title': 'Piggy Bank',
                'amount': '5',
                'day': '2030-08-02',
                'account': 'Cash',
              })['id']!
              as String;
      Json one(Agent agent) => get(ledger, agent, AgentTool.getTransaction, {'id': id});
      make(ledger, FileUnder([id], 'Expenses:Hotel'));
      expect((one(agent)['title'], one(agent)['category']), ('Piggy Bank', 'Hotel'));
      final other = connect(ledger, name: 'Other', accounts: visible);
      expect(one(other)['title'], 'Piggy Bank');

      final entry = ledger.entry(id)! as Transaction;
      ledger.enter(
        'Changed',
        Transaction(
          entry.head,
          flag: entry.flag,
          payee: 'For the Zurich safe',
          postings: entry.postings,
        ),
      );
      expect(one(agent)['title'], isNull);
      expect(one(agent)['no_title'], isNotNull);
    });

    test('hears no number of a hidden account, however much of it the bank writes', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      const hidden = [
        'TRF 444455556666',
        'TRF 4444-5555-6666',
        'TRF 444455 IBG',
        'TRF 556666 IBG',
        'TRF XXXX6666',
        'TRF ４４４４５５５５６６６６',
        'TRF 44445555666601',
        'TRF 6601',
      ];
      ledger.importStatements([
        // The first six are those of a hidden account too.
        bankFile('Alder', '777777123456', [
          for (final (i, text) in [...hidden, 'OWN 777777123456', 'REF 987654321'].indexed)
            ('07-${10 + i}', '-${i + 1}.01', text),
        ]),
        bankFile('Birch', '444455556666-01', [('07-20', '-88.88', 'UNSEEN')]),
        bankFile('Cedar', '777777990011', [('07-20', '-99.88', 'UNSEEN')]),
      ]);
      final alder = ledger.bankAccounts
          .map((state) => state.name)
          .firstWhere((name) => name.startsWith(_alder.substring(0, 12)));
      final agent = connect(ledger, accounts: {alder});
      final file = list(get(ledger, agent, AgentTool.listFiles)['files']).single;
      final rows = list(get(ledger, agent, AgentTool.readFile, {'id': file['id']})['rows']);
      expect(
        [for (final row in rows) row['text']],
        [for (final _ in hidden) 'another account', 'OWN 777777123456', 'REF 987654321'],
      );
    });

    test('can use a name whose letters are joined or parted', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      final names = [
        // Persian for savings, Hindi letters, an emoji, and one that nobody can tell from “Holiday”.
        String.fromCharCodes([0x67E, 0x633, 0x200C, 0x627, 0x646, 0x62F, 0x627, 0x632]),
        String.fromCharCodes([0x915, 0x94D, 0x200D, 0x937]),
        String.fromCharCodes([0x1F468, 0x200D, 0x1F469]),
        'Hol\u200Biday',
      ];
      final folder = Directory.systemTemp.createTempSync('agents_names');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/a.beancount')
        ..writeAsStringSync(
          [
            for (final (i, name) in names.indexed)
              '2030-01-01 open Assets:Pot-$i\n  name: "$name"\n',
          ].join(),
        );
      ledger.importBeancount(file.path);
      final agent = connect(ledger);
      final accounts = list(get(ledger, agent, AgentTool.listCategories)['accounts']);
      expect([for (final one in accounts) one['name']], containsAll(names));
      for (final (i, name) in names.indexed) {
        final json = get(ledger, agent, AgentTool.addEntry, {
          'title': 'A $name',
          'amount': '1',
          'day': '2030-08-02',
          'account': name,
        });
        expect(last(ledger).given, isNotEmpty);
        final entry = ledger.entry(json['id']! as String)! as Transaction;
        expect(entry.postings.map((posting) => posting.account), contains('Assets:Pot-$i'));
        if (i < 3) expect(entry.payee, 'A $name');
        final found = get(ledger, agent, AgentTool.findTransactions, {
          'account': name,
          'search': name,
        });
        expect(found['count'], 1);
      }
      refusal(ledger, agent, AgentTool.findTransactions, {'account': names.first.substring(0, 3)});
    });

    test('files its own entry without hearing of the bank’s row for it', () {
      final ledger = banks();
      final agent = connect(ledger, access: {AgentAccess.changes, AgentAccess.entries});
      final ids = <String>[];
      // The first is in the bank's file, and the second isn't.
      for (final amount in ['12.50', '13.50']) {
        final json = get(ledger, agent, AgentTool.addEntry, {
          'title': 'Kite',
          'amount': amount,
          'day': '2030-07-30',
          'account': _alderName,
        });
        ids.add(json['id']! as String);
      }
      expect(ledger.typedMatches.map((match) => match.typed), [ids.first]);
      final answers = [
        for (final id in ids)
          for (var i = 0; i < 2; i++)
            ask(
              ledger,
              agent,
              AgentTool.fileTransaction,
              given: {'id': id, 'category': 'Eating out'},
            ).text.replaceAll(id, 'ID'),
      ];
      expect(answers.first, contains('"id":"ID"'));
      expect(answers.sublist(0, 2), answers.sublist(2));
    });

    test('doesn’t hear where rows are in a file that has others too', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      final parts = [
        bankFile('Birch', '444455556666', [('07-02', '-88.88', 'A'), ('07-03', '-89.88', 'B')]),
        bankFile('Alder', '111122223333', [('07-01', '-10.10', 'OAK')]),
      ];
      ledger.importStatements([
        StatementFile(
          name: 'both.csv',
          bytes: utf8.encode('both'),
          format: 'test',
          statements: [for (final part in parts) ...part.statements],
        ),
      ]);
      for (final (accounts, isTold) in [
        ({_alder}, false),
        ({_alder, _birch}, true),
      ]) {
        final agent = connect(ledger, name: '${accounts.length}', accounts: accounts);
        final file = list(get(ledger, agent, AgentTool.listFiles)['files']).single;
        expect(file.containsKey('name'), isTold);
        expect(file.containsKey('also_about'), isFalse);
        final rows = list(get(ledger, agent, AgentTool.readFile, {'id': file['id']})['rows']);
        final row = list(get(ledger, agent, AgentTool.findTransactions)['transactions']).last;
        final one = get(ledger, agent, AgentTool.getTransaction, {'id': row['id']});
        for (final row in [...rows, ...list(one['in_files'])]) {
          expect(row.containsKey('line'), isTold);
        }
      }
    });

    test('can’t find out what is just before its first day', () {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        bankFile('Alder', '111122223333', [
          ('07-14', '-33.30', 'UNSEEN'),
          ('07-16', '-1', 'BUS'),
          ('07-30', '-2', 'BUS'),
        ]),
      ]);
      final agent = connect(ledger, monthsBack: 5);
      final account = LedgerNow(ledger).names.of(ledger.bankAccounts.single.name);
      AgentAnswer add(String amount, String day) => ask(
        ledger,
        agent,
        AgentTool.addEntry,
        given: {'title': 'Lunch', 'amount': amount, 'day': day, 'account': account},
      );
      for (var day = Day(2030, 7, 10); day.compareTo(Day(2030, 7, 26)) < 0; day = day.addDays(1)) {
        final (isThere, not) = (add('33.30', day.iso), add('44.40', day.iso));
        expect(isThere.isRefused, not.isRefused, reason: day.iso);
        if (not.isRefused) {
          expect(isThere.text, not.text);
          continue;
        }
        String about(AgentAnswer answer) {
          final id = (jsonDecode(answer.text) as Json)['id'];
          final one = ask(ledger, agent, AgentTool.getTransaction, given: {'id': id}).text;
          return '${answer.text} $one'.replaceAll('$id', 'ID').replaceAll('33.30', '44.40');
        }

        expect(about(isThere), about(not), reason: day.iso);
      }
      expect(add('44.40', '2030-07-20').isRefused, isTrue);
      expect(add('44.40', '2030-07-21').isRefused, isFalse);
    });

    test('hears of a bank’s row for its entry only if it may see transactions', () {
      final ledger = banks();
      for (final (access, isTold) in [
        (_all, true),
        (_all.difference({AgentAccess.transactions}), false),
      ]) {
        final agent = connect(ledger, name: '$isTold', access: access);
        final json = get(ledger, agent, AgentTool.addEntry, {
          'title': 'Kite',
          'amount': isTold ? '12.50' : '777.70',
          'day': isTold ? '2030-07-30' : '2030-07-20',
          'account': isTold ? _alderName : _birchName,
        });
        expect('${json['notes']}'.contains('bank file'), isTold);
      }
    });
  });

  group('what an agent can send', () {
    late Ledger ledger;
    late Agent agent;
    setUp(() => agent = connect(ledger = banks()));
    Json lunch(Json more) => {
      'title': 'Lunch',
      'amount': '5',
      'day': '2030-08-02',
      'account': 'Cash',
      ...more,
    };

    test('has no day or number that would take for ever', () {
      final early = refusal(ledger, agent, AgentTool.addEntry, lunch({'day': '0001-01-01'}));
      expect(early, contains('1970-01-01'));
      ledger.enter(
        'Old',
        Transaction(
          Head(Day(1, 1, 1)),
          payee: 'Mistake',
          postings: [
            Posting('Expenses:Food', number: Decimal.one, currency: 'SGD'),
            Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
          ],
        ),
      );
      final watch = Stopwatch()..start();
      final json = get(ledger, agent, AgentTool.getCashFlow, {'from': '0001-01', 'to': '2030-07'});
      expect(json['months'], {'from': '2020-08', 'to': '2030-07'});
      expect(
        json['notes'],
        contains(
          'Only 120 months are here. For earlier ones, ask with from 1970-01 and to 2020-07.',
        ),
      );
      final rest = get(ledger, agent, AgentTool.getCashFlow, {'from': '1970-01', 'to': '1975-07'});
      expect(rest['months'], {'from': '1970-01', 'to': '1975-07'});
      refusal(ledger, agent, AgentTool.getCashFlow, {'from': '0001-01', 'to': '0001-02'});
      refusal(ledger, agent, AgentTool.getNetWorth, {'month': '0001-02'});
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    });

    test('has no amount that nobody pays', () {
      for (final (more, why) in [
        ({'amount': '9' * 200}, '12 digits'),
        ({'amount': '1000000000000'}, '12 digits'),
        ({'amount': '0.${'0' * 190}1'}, '2 decimals'),
        ({'amount': '1.005'}, '2 decimals'),
        ({'amount': '1.5', 'currency': 'JPY'}, 'whole number'),
      ]) {
        expect(refusal(ledger, agent, AgentTool.addEntry, lunch(more)), contains(why));
      }
      for (final good in ['999999999999.99', '1.500', '7']) {
        get(ledger, agent, AgentTool.addEntry, lunch({'amount': good}));
      }
    });

    test('has nothing in it that nobody can see', () {
      final unseen = String.fromCharCodes([0x202E, 0x200B, 0x2066, 0xFEFF, 0xAD, 0x3164, 0xD800]);
      final family = String.fromCharCodes([0x1F468, 0x200D, 0x1F469]);
      final title = 'Lu${unseen}nch\u2028at $family Kite\u200D';
      final json = get(ledger, agent, AgentTool.addEntry, lunch({'title': title}));
      final entry = ledger.entry(json['id']! as String)! as Transaction;
      expect(entry.payee, 'Lunch at $family Kite');
      expect(last(ledger).asked, contains('title: Lunch at $family Kite,'));
      refusal(ledger, agent, AgentTool.addEntry, lunch({'title': unseen}));
      ask(ledger, agent, AgentTool.findTransactions, given: {'a${unseen}b': 'c${unseen}d'});
      expect(last(ledger).asked, 'ab: cd');
    });

    test('has no number that is too large', () {
      for (final large in [1000000, 9223372036854775807]) {
        for (final (tool, name) in [
          (AgentTool.findTransactions, 'offset'),
          (AgentTool.readFile, 'offset'),
          (AgentTool.exportLedger, 'from_line'),
        ]) {
          final given = {name: large, if (tool == AgentTool.readFile) 'id': 'x'};
          ask(ledger, agent, tool, given: given, isAgreed: true);
        }
      }
    });
  });

  group('a change by an agent', () {
    late Ledger ledger;
    late Agent agent;
    setUp(() => agent = connect(ledger = banks()));
    String idOf(String title) =>
        list(get(ledger, agent, AgentTool.findTransactions, {'search': title})['transactions'])
                .first['id']!
            as String;
    TransactionDetail detail(String id, [Ledger? on]) =>
        TransactionDetailQuery(id, today: _today).answer(LedgerNow(on ?? ledger))!;

    test('files a transaction, which the person can undo', () {
      final id = idOf('kite');
      final json = get(ledger, agent, AgentTool.fileTransaction, {
        'id': id,
        'category': 'eating OUT',
      });
      expect((json['done'], json['category']), (true, 'Eating out'));
      final batch = byAgent(ledger);
      expect((batch.actor, batch.agent), (Actor.agent, 'Helper'));
      final AgentDeed(:kind, :given, :entryIds, :batchId, :canUndo) = last(ledger);
      expect((kind, batchId, canUndo), (AgentDeedKind.write, batch.id, true));
      expect(given, startsWith('Filed “Kite Cafe'));
      expect(last(ledger).needed, AgentAccess.changes);
      expect(given, endsWith('under Eating out, which was not sorted yet'));
      expect(entryIds, [id]);
      expect(detail(id).filed!.name, 'Eating out');

      final again = get(ledger, agent, AgentTool.fileTransaction, {
        'id': id,
        'category': 'Eating out',
      });
      expect(again['done'], isFalse);
      expect(last(ledger).batchId, isNull);
      expect(last(ledger).given, startsWith('Nothing changed'));
      ledger.undo(batch.id);
      ledger.settle();
      expect(detail(id).filed!.isUnsorted, isTrue);
    });

    test('only files what the person could, under what is there', () {
      final before = ledger.changes.length, id = idOf('kite');
      String no(String id, String category) =>
          refusal(ledger, agent, AgentTool.fileTransaction, {'id': id, 'category': category});
      expect(no(id, 'Something new'), contains('list_categories'));
      expect(no(id, 'Salary'), contains('came in'));
      expect(no(id, _alderName), contains('list_categories'));
      expect(no(idOf('transfer'), 'Eating out'), contains('own accounts'));
      expect(ledger.changes.length, before);
    });

    test('adds what was paid', () {
      final json = get(ledger, agent, AgentTool.addEntry, {
        'title': 'Lunch',
        'amount': '12.5',
        'day': '2030-08-02',
        'account': 'cash',
        'category': 'Eating out',
      });
      final id = json['id']! as String, one = detail(id);
      expect((one.title, one.amount, one.canDelete), ('Lunch', 'S\$12.50', true));
      expect(byAgent(ledger).agent, 'Helper');
      expect(last(ledger).given, contains('Lunch'));
      expect(last(ledger).entryIds, [id]);

      final income = get(ledger, agent, AgentTool.addEntry, {
        'title': 'Gift',
        'amount': '50',
        'day': '2030-08-03',
        'account': 'Cash',
        'is_income': true,
      });
      final row = get(ledger, agent, AgentTool.getTransaction, {'id': income['id']});
      expect((row['kind'], row['amount'], row['unsorted']), ('in', '50.00', true));
    });

    test('adds nothing that can’t be', () {
      final before = ledger.changes.length;
      const good = {'title': 'A', 'amount': '1', 'day': '2030-08-02', 'account': _alderName};
      for (final (wrong, why) in [
        ({'amount': '0'}, 'above zero'),
        ({'amount': '-1'}, 'without a sign'),
        ({'day': '2030-12-17'}, 'hasn’t come'),
        ({'title': ' '}, 'word'),
        ({'account': 'Nowhere'}, 'no account'),
        ({'category': 'Nothing'}, 'no category'),
        ({'category': 'Salary'}, 'came in'),
        ({'currency': 'USD'}, 'SGD'),
        ({'currency': 'XX'}, 'SGD'),
      ]) {
        expect(refusal(ledger, agent, AgentTool.addEntry, {...good, ...wrong}), contains(why));
      }
      final limited = connect(ledger, name: 'Limited', accounts: {_birch}, monthsBack: 1);
      for (final given in [
        good,
        {...good, 'account': _birchName},
      ]) {
        refusal(ledger, limited, AgentTool.addEntry, given);
      }
      expect(ledger.changes.length, before);
    });

    test('leaves a split to the person', () {
      final id = idOf('kite');
      ledger.split(id, {
        'Expenses:Eating-Out': Decimal.parse('10'),
        'Expenses:Groceries': Decimal.parse('2.50'),
      });
      final given = {'id': id, 'category': 'Groceries'}, before = ledger.changes.length;
      expect(
        refusal(ledger, agent, AgentTool.fileTransaction, given),
        'This is split over several categories. Only the person can change that, in Pursefolk.',
      );
      expect(ledger.changes.length, before);
      expect(ledger.partsOf(id), hasLength(2));
    });

    test('isn’t said to be typed by hand', () {
      final added = get(ledger, agent, AgentTool.addEntry, {
        'title': 'Kopi',
        'amount': '4.50',
        'day': '2030-12-01',
        'account': 'Cash',
      });
      expect(detail('${added['id']}').typed!.title, startsWith('Added by Helper, '));
    });

    test('is shown with the transaction until a person changes it', () {
      final id = idOf('kite');
      expect(detail(id).byAgent, isNull);
      get(ledger, agent, AgentTool.fileTransaction, {'id': id, 'category': 'Eating out'});
      final batchId = byAgent(ledger).id;
      final by = detail(id).byAgent!;
      expect((by.agent, by.batchId), ('Helper', batchId));
      expect(by.what, contains('Eating out'));

      final other = Ledger.inMemory();
      addTearDown(other.close);
      other
        ..receive(ledger.changes.since(other.changes.known))
        ..settle();
      expect(detail(id, other).byAgent, by);

      final byPerson = make(ledger, FileUnder([id], 'Expenses:Groceries')).undo!;
      expect(detail(id).byAgent, isNull);
      ledger
        ..undo(byPerson)
        ..settle();
      expect(detail(id).byAgent, by, reason: 'what the agent did counts again');
      ledger
        ..undo(batchId)
        ..settle();
      expect(detail(id).byAgent, isNull);
      other
        ..receive(ledger.changes.since(other.changes.known))
        ..settle();
      expect(detail(id, other).byAgent, isNull);
    });

    test('is shown with the bank’s row that an entry stands behind', () {
      final json = get(ledger, agent, AgentTool.addEntry, {
        'title': 'Books',
        'amount': '31.40',
        'day': '2030-08-01',
        'account': _alderName,
        'category': 'Books',
      });
      final typed = json['id']! as String;
      expect(detail(typed).byAgent!.what, contains('Books'));
      ledger.importStatements([
        bankFile('Alder', '111122223333', [
          ('08-01', '-31.40', 'BOOKS'),
          ('08-02', '-1', 'BUS'),
          ('08-03', '-2', 'BUS'),
          ('08-04', '-3', 'BUS'),
        ]),
      ]);
      final row = ledger.typedMatches.singleWhere((match) => match.typed == typed).row;
      expect(detail(row).byAgent!.agent, 'Helper');
      expect(get(ledger, agent, AgentTool.getTransaction, {'id': typed})['id'], row);
    });
  });

  group('an agent that only sorts', () {
    late Ledger ledger;
    late Agent agent;
    const sorts = {AgentAccess.unsorted, AgentAccess.suggest};
    setUp(() => agent = connect(ledger = banks(), access: sorts));
    List<Json> found(Agent agent) =>
        list(get(ledger, agent, AgentTool.findTransactions)['transactions']);
    String idOf(String title, {Agent? by}) =>
        found(by ?? connect(ledger, name: 'All ${ledger.changes.length} $title'))
                .firstWhere((one) => '$one'.toLowerCase().contains(title))['id']!
            as String;
    Filed filed(String id) =>
        TransactionDetailQuery(id, today: _today).answer(LedgerNow(ledger))!.filed!;
    Iterable<AskedAll> suggested() => [
      for (final asked in const ReviewQuery.everywhere().answer(LedgerNow(ledger)).asked)
        if (asked case AskedAll(by: _?)) asked,
    ];

    test('sees nothing of what is sorted, and nothing that follows from it', () {
      final all = found(connect(ledger, name: 'All'));
      final kite = idOf('kite', by: agent), secret = idOf('secret', by: agent);
      expect(all.length, greaterThan(found(agent).length));
      expect(found(agent).every((one) => one['unsorted'] == true), isTrue);
      final transfer = all.firstWhere((one) => one['unsorted'] != true)['id']! as String;
      final gone = refusal(ledger, agent, AgentTool.getTransaction, {'id': transfer});
      expect(gone, refusal(ledger, agent, AgentTool.getTransaction, {'id': 'nothing'}));

      make(ledger, FileUnder([secret], 'Expenses:Groceries'));
      expect(found(agent).map((one) => one['id']), isNot(contains(secret)));
      expect(refusal(ledger, agent, AgentTool.getTransaction, {'id': secret}), gone);
      expect(
        jsonEncode(get(ledger, agent, AgentTool.getTransaction, {'id': kite})),
        isNot(contains('Groceries')),
      );
      final names = get(ledger, agent, AgentTool.listCategories);
      expect(names.keys, isNot(contains('accounts')));
      expect(jsonEncode(names), contains('Groceries'));
      for (final tool in [AgentTool.getNetWorth, AgentTool.getCashFlow]) {
        expect(refusal(ledger, agent, tool), contains('“Totals”'));
      }
    });

    test('suggests, which changes nothing, and Review asks', () {
      final id = idOf('kite', by: agent), before = ledger.exportBeancount();
      final changes = ledger.changes.length;
      Json suggest(String category) =>
          get(ledger, agent, AgentTool.suggestCategory, {'id': id, 'category': category});
      expect(suggest('groceries')['suggested'], 'Groceries');
      expect(suggest('Eating out')['suggested'], 'Eating out');
      expect((ledger.changes.length, ledger.exportBeancount()), (changes, before));
      expect(filed(id).isUnsorted, isTrue);
      final deed = last(ledger);
      expect(
        (deed.kind, deed.needed, deed.canUndo),
        (AgentDeedKind.suggest, AgentAccess.suggest, false),
      );
      expect(deed.entryIds, [id]);
      expect(deed.given, 'Suggested Eating out for “Kite Cafe 9”');

      final asked = suggested().single;
      expect((asked.title, asked.isSure), ('Suggested by Helper', false));
      expect(asked.entryIds, [id]);
      final month = const ReviewQuery(null).answer(LedgerNow(ledger));
      for (final all in [month, const ReviewQuery.everywhere().answer(LedgerNow(ledger))]) {
        expect(all.left().whereType<AskedAll>().map((asked) => asked.by), contains('Helper'));
      }
      expect(AgentWorkQuery(agent.id).answer(LedgerNow(ledger)), (suggested: 1, changed: 0));
      // It hears what it said itself, and others don't.
      expect(found(agent).firstWhere((one) => one['id'] == id)['you_suggested'], 'Eating out');
      expect(
        jsonEncode(found(connect(ledger, name: 'Other', access: sorts))),
        isNot(contains('you_suggested')),
      );

      make(ledger, FileAnswers(FiledAs.allOf(asked)));
      expect(filed(id).name, 'Eating out');
      expect(suggested(), isEmpty);
      expect(
        ledger.changes.history('entry', id).last.actor,
        Actor.person,
        reason: 'They decided it.',
      );
    });

    test('is ignored if the person says so, and asked about on its own by app', () {
      final other = connect(ledger, name: 'Other', access: sorts);
      final kite = idOf('kite', by: agent), secret = idOf('secret', by: agent);
      get(ledger, agent, AgentTool.suggestCategory, {'id': kite, 'category': 'Eating out'});
      get(ledger, other, AgentTool.suggestCategory, {'id': secret, 'category': 'Eating out'});
      expect({for (final asked in suggested()) asked.id}, {'by Helper', 'by Other'});
      make(ledger, IgnoreSuggestions([kite]));
      expect(suggested().single.by, 'Other');
      expect(filed(kite).isUnsorted, isTrue);
    });

    test('can’t suggest for what is sorted, or file and add anything', () {
      final id = idOf('kite', by: agent), before = ledger.changes.length;
      String no(AgentTool tool, Json given) => refusal(ledger, agent, tool, given);
      expect(
        no(AgentTool.fileTransaction, {'id': id, 'category': 'Eating out'}),
        contains('“File transactions”'),
      );
      expect(no(AgentTool.addEntry, {}), contains('“Add entries”'));
      expect(no(AgentTool.suggestCategory, {'id': id, 'category': 'Salary'}), contains('came in'));
      expect(ledger.changes.length, before);
      make(ledger, FileUnder([id], 'Expenses:Groceries'));
      no(AgentTool.suggestCategory, {'id': id, 'category': 'Eating out'});
      final all = connect(ledger, name: 'Sees all', access: {...sorts, AgentAccess.transactions});
      expect(
        refusal(ledger, all, AgentTool.suggestCategory, {'id': id, 'category': 'Eating out'}),
        contains('sorted already'),
      );
      expect(suggested(), isEmpty);
    });
  });

  group('what an agent files', () {
    late Ledger ledger;
    late Agent agent;
    setUp(() => agent = connect(ledger = banks()));
    String idOf(String title) =>
        list(get(ledger, agent, AgentTool.findTransactions, {'search': title})['transactions'])
                .first['id']!
            as String;
    Json file(String id, String category, [Agent? by]) =>
        get(ledger, by ?? agent, AgentTool.fileTransaction, {'id': id, 'category': category});
    String nameOf(String id) =>
        TransactionDetailQuery(id, today: _today).answer(LedgerNow(ledger))!.filed!.name;

    test('is never in the place of what a person or another agent filed', () {
      final kite = idOf('kite'), secret = idOf('secret');
      make(ledger, FileUnder([kite], 'Expenses:Groceries'));
      expect(
        refusal(ledger, agent, AgentTool.fileTransaction, {'id': kite, 'category': 'Eating out'}),
        contains('sorted already'),
      );
      expect(nameOf(kite), 'Groceries');
      file(secret, 'Groceries');
      file(secret, 'Eating out');
      expect(nameOf(secret), 'Eating out', reason: 'It can correct itself.');
      refusal(ledger, connect(ledger, name: 'Other'), AgentTool.fileTransaction, {
        'id': secret,
        'category': 'Groceries',
      });
    });

    test('is all taken back at once, but for what the person changed since', () {
      final kite = idOf('kite'), secret = idOf('secret');
      file(kite, 'Groceries');
      file(kite, 'Eating out');
      file(secret, 'Eating out');
      final added = get(ledger, agent, AgentTool.addEntry, {
        'title': 'Kopi',
        'amount': '4.50',
        'day': '2030-12-01',
        'account': 'Cash',
      });
      make(ledger, FileUnder([secret], 'Expenses:Groceries'));
      AgentWork work() => AgentWorkQuery(agent.id).answer(LedgerNow(ledger));
      expect(work().changed, 3);
      expect(make(ledger, TakeBackAll(agent.id)).text, 'Took back 3 changes');
      expect(work().changed, 0);
      expect(
        TransactionDetailQuery(kite, today: _today).answer(LedgerNow(ledger))!.filed!.isUnsorted,
        isTrue,
      );
      expect(nameOf(secret), 'Groceries');
      expect(
        TransactionDetailQuery('${added['id']}', today: _today).answer(LedgerNow(ledger)),
        isNull,
      );
      expect(make(ledger, TakeBackAll(agent.id)).undo, isNull);
    });
  });

  test('what is said about each choice of uses is what the agent then gets', () {
    final ledger = banks();
    for (var chosen = 1; chosen < 1 << AgentUse.values.length; chosen++) {
      final uses = {
        for (final use in AgentUse.values)
          if (chosen & 1 << use.index != 0) use,
      };
      for (final isDirect in [false, true]) {
        final access = AgentUse.accessFor(uses, isDirect: isDirect),
            words = AccessInWords.of(access);
        final agent = connect(ledger, name: '$chosen $isDirect', access: access);
        bool may(AgentTool tool) =>
            !refusalOrText(ledger, agent, tool).contains('hasn’t allowed this');
        bool sees(String start) => words.sees.any((line) => line.startsWith(start));
        expect(may(AgentTool.getNetWorth), sees('Balances'));
        expect(may(AgentTool.findTransactions), sees('Every') || sees('Unsorted'));
        expect(may(AgentTool.suggestCategory), words.does.any((line) => line.contains('suggests')));
        expect(may(AgentTool.fileTransaction), words.does.any((line) => line.startsWith('Files')));
        expect(may(AgentTool.addEntry), words.does.any((line) => line.startsWith('Adds')));
        expect(
          get(ledger, agent, AgentTool.listCategories).containsKey('accounts'),
          sees('Names of accounts'),
        );
        for (final never in [AgentTool.listFiles, AgentTool.exportLedger]) {
          expect(may(never), isFalse);
        }
        expect(access, isNot(contains(AgentAccess.whileLocked)));
      }
    }
  });

  group('the whole ledger', () {
    late Ledger ledger;
    late Agent agent;
    setUp(() => agent = connect(ledger = banks()));
    AgentAnswer export({bool? isAgreed, int minutes = 0, Agent? by, int from = 1}) => ask(
      ledger,
      by ?? agent,
      AgentTool.exportLedger,
      given: {'from_line': from, 'lines': 5},
      at: _at.add(Duration(minutes: minutes)),
      isAgreed: isAgreed,
    );

    test('is only given once the person agrees', () {
      final asks = export();
      expect((asks.asksPerson, asks.isRefused), (true, false));
      expect(deeds(ledger), isEmpty);
      final no = export(isAgreed: false);
      expect(no.isRefused, isTrue);
      expect(no.text, contains('didn’t agree'));
      expect(last(ledger).given, 'Nobody agreed to it on screen.');
      expect(export(minutes: 1).isRefused, isTrue, reason: 'nobody is asked again and again');
      expect(export(minutes: 2).asksPerson, isTrue);
      final json = jsonDecode(export(isAgreed: true, minutes: 2).text) as Json;
      expect(json['beancount'], ledger.exportBeancount().split('\n').take(5).join('\n'));
      expect(last(ledger).given, startsWith('Lines 1 to 5 of '));
      expect([
        for (final deed in const AgentDeedsQuery().answer(LedgerNow(ledger))) deed.what,
      ], contains('You agreed that it gets the whole ledger'));
    });

    test('isn’t given later because the clock was wrong when the person agreed', () {
      export(isAgreed: true, minutes: 180);
      // It is enough that it asks for anything meanwhile.
      ask(ledger, agent, AgentTool.getAccess);
      expect(export(minutes: 185).asksPerson, isTrue);
    });

    test('goes on for ten minutes, and not for another agent or with other access', () {
      export(isAgreed: true);
      expect(export(minutes: 9, from: 6).asksPerson, isFalse);
      expect(last(ledger).given, startsWith('Lines 6 to 10'));
      expect(export(minutes: 11).asksPerson, isTrue, reason: 'the last part doesn’t count');
      expect(export(minutes: -1).asksPerson, isTrue);
      expect(export(by: connect(ledger, name: 'Other')).asksPerson, isTrue);
      make(ledger, ChangeAgent(agent.having(until: (null,)), at: _at));
      expect(export(minutes: 1).asksPerson, isTrue);
    });

    test('comes in parts that make up all of it', () {
      final parts = <String>[];
      var from = 1;
      while (true) {
        final json = jsonDecode(export(isAgreed: true, from: from).text) as Json;
        parts.add(json['beancount']! as String);
        from = (at(json, ['lines', 'to'])! as int) + 1;
        if (!json.containsKey('next')) break;
      }
      expect('${parts.join('\n')}\n', ledger.exportBeancount());
      expect(export(isAgreed: true, from: from).isRefused, isTrue);
    });
  });
}
