import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_opener.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:views/views.dart';

import 'sharing_support.dart';

void main() {
  late Directory dir;
  late Map<String, String> kept;
  late Ledgers ledgers;
  Ledgers make() => Ledgers(
    firstPath: '${dir.path}/ledger.fin',
    othersFolder: '${dir.path}/ledgers',
    formats: '${dir.path}/formats',
    list: _Item(kept, 'list'),
    keysOf: (id) => _Item(kept, id),
  );
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ledgers_test');
    kept = {};
    ledgers = make();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<String>> names() async => [
    for (final ledger in (await ledgers.read()).ledgers) ledger.name,
  ];
  Matcher says(String words) =>
      throwsA(isA<LedgerTrouble>().having((t) => t.message, 'message', contains(words)));

  test('the ledger from before stays where it is, and nothing is written for it', () async {
    final before = LedgerOpener(path: '${dir.path}/ledger.fin', keys: _Item(kept, 'first'));
    final link = (await before.open())!;
    await link.change(const Spend('Owl'));
    await link.close();
    final keptBefore = {...kept};

    final current = (await ledgers.read()).current;
    expect((current.id, current.name), (NamedLedger.first, ''));
    final opener = await ledgers.openerOf(current.id);
    expect((opener.path, opener.formatsFolder), (before.path, before.formatsFolder));
    final again = (await opener.open())!;
    expect(await again.ask(const Payees()), {'Owl'});
    await again.close();
    expect(kept, keptBefore);
    expect(Directory('${dir.path}/ledgers').existsSync(), isFalse);
  });

  test('each has its own file and key, and sees nothing of the others', () async {
    final acme = await ledgers.add('  Acme   Pte Ltd ', LedgerKind.company);
    expect((acme.name, acme.kind), ('Acme Pte Ltd', LedgerKind.company));
    final family = await ledgers.openerOf(NamedLedger.first);
    final company = await ledgers.openerOf(acme.id);
    expect(File(company.path).parent.path, isNot(File(family.path).parent.path));
    expect(company.formatsFolder, family.formatsFolder);

    for (final (opener, payee) in [(family, 'Owl'), (company, 'Heron')]) {
      final link = (await opener.open())!;
      await link.change(Spend(payee));
      expect(await link.ask(const Payees()), {payee});
      await link.close();
    }
    expect(kept['first'], isNot(kept[acme.id]));
    await expectLater(
      LedgerWorker.open(company.path, key: kept['first']),
      throwsA(isA<LedgerTrouble>().having((t) => t.isWrongKey, 'isWrongKey', isTrue)),
    );
    final link = (await family.open())!;
    expect(await link.ask(const Payees()), {'Owl'});
    await link.close();
  });

  test('the one that was open last is opened the next time', () async {
    final acme = await ledgers.add('Acme', LedgerKind.company);
    expect((await ledgers.read()).current.id, NamedLedger.first);
    await ledgers.setCurrent(acme.id);
    ledgers = make();
    expect((await ledgers.read()).current.name, 'Acme');
    await ledgers.add('Nori', LedgerKind.company);
    expect((await ledgers.read()).current.name, 'Acme');
    expect(await names(), ['', 'Acme', 'Nori']);
    await ledgers.setCurrent('gone');
    expect((await ledgers.read()).current.id, NamedLedger.first);
  });

  test('a name is needed, and no two are the same', () async {
    await ledgers.add('Acme', LedgerKind.company);
    await expectLater(ledgers.add(' acme ', LedgerKind.household), says('both be called acme'));
    await expectLater(ledgers.add('  ', LedgerKind.household), says('Give each ledger a name'));
    expect(await names(), ['', 'Acme']);
  });

  test('the names are never on the disk', () async {
    final acme = await ledgers.add('Acme', LedgerKind.company);
    await (await (await ledgers.openerOf(acme.id)).open())!.close();
    for (final file in dir.listSync(recursive: true)) {
      expect(file.path, isNot(contains('Acme')));
      if (file is File) expect(latin1.decode(file.readAsBytesSync()), isNot(contains('Acme')));
    }
  });

  test('a ledger that the Keychain has lost is still there, and asks for its key', () async {
    final acme = await ledgers.add('Acme', LedgerKind.company);
    await (await (await ledgers.openerOf(acme.id)).open())!.close();
    final key = kept[acme.id]!;
    // Neither of these is a ledger.
    Directory('${dir.path}/ledgers/0123456789abcdef').createSync();
    Directory('${dir.path}/ledgers/notes').createSync();
    kept.clear();

    final lost = (await ledgers.read()).ledgers.single;
    expect((lost.id, lost.name), (acme.id, ''));
    final opener = await ledgers.openerOf(lost.id);
    expect(await opener.open(), isNull);
    expect(kept, isEmpty);
    await (await opener.recover(key)).close();
    await (await opener.open())!.close();
  });

  test('a list that can’t be read is never written over', () async {
    for (final text in [
      'damaged',
      '[]',
      '{"v": 2, "current": "first", "ledgers": []}',
      '{"v": 1, "current": "first", "ledgers": [{"id": "../x", "name": "A", "kind": "company"}]}',
    ]) {
      kept['list'] = text;
      await expectLater(ledgers.read(), says('can’t be read'));
      await expectLater(ledgers.add('Acme', LedgerKind.company), says('can’t be read'));
      expect(kept['list'], text);
    }
  });

  group('a removed one', () {
    final day = Day(2030, 12, 25);
    late NamedLedger acme;
    late String path;
    final forgotten = <String>[];
    setUp(() async {
      forgotten.clear();
      ledgers = Ledgers(
        firstPath: '${dir.path}/ledger.fin',
        othersFolder: '${dir.path}/ledgers',
        list: _Item(kept, 'list'),
        keysOf: (id) => _Item(kept, id),
        forgetSecrets: (id) async => forgotten.add(id),
      );
      acme = await ledgers.add('Acme', LedgerKind.company, also: {NamedLedger.first: 'Family'});
      for (final id in [NamedLedger.first, acme.id]) {
        final opener = await ledgers.openerOf(id);
        await (await opener.open())!.close();
        Directory(Ledgers.sharingFolder(opener)).createSync();
      }
      path = (await ledgers.openerOf(acme.id)).path;
    });

    test('can be put back for 30 days, and then goes with its key', () async {
      await ledgers.setCurrent(acme.id);
      var now = await ledgers.remove(acme.id, day);
      expect((now.ledgers.single.name, now.current.name), ('Family', 'Family'));
      expect(now.removed.single.goes, Day(2031, 1, 24));
      now = await ledgers.deleteOld(Day(2031, 1, 23));
      expect(now.removed, hasLength(1));
      expect(File(path).existsSync(), isTrue);

      expect((await ledgers.putBack(acme.id)).removed, isEmpty);
      await ledgers.deleteOld(Day(2032, 1, 1));
      expect(File(path).existsSync(), isTrue);

      await ledgers.remove(acme.id, day);
      now = await ledgers.deleteOld(Day(2031, 1, 24));
      expect(now.ledgers.single.name, 'Family');
      expect(now.removed, isEmpty);
      expect(File(path).parent.existsSync(), isFalse);
      expect(kept.keys, {'first', 'list'});
      expect(forgotten, [acme.id]);
      expect(File('${dir.path}/ledger.fin').existsSync(), isTrue);
    });

    test('can be the first one, and the others and the formats stay', () async {
      Directory('${dir.path}/formats').createSync();
      await ledgers.remove(NamedLedger.first, day);
      final now = await ledgers.deleteOld(Day(2031, 2, 1));
      expect((now.ledgers.single.id, now.current.id), (acme.id, acme.id));
      expect({for (final it in dir.listSync()) it.path.split('/').last}, {'formats', 'ledgers'});
      expect(File(path).existsSync(), isTrue);
      // Not even without the list does another one take its place.
      kept.remove('list');
      expect((await ledgers.read()).ledgers.single.id, acme.id);
    });

    test('is never the last one, and keeps its name', () async {
      await ledgers.remove(acme.id, day);
      await expectLater(ledgers.remove(NamedLedger.first, day), says('your only ledger'));
      await expectLater(ledgers.add('acme', LedgerKind.company), says('Put it back'));
    });
  });

  test('those to try things with are all beside the first one, without keys', () async {
    final path = '${dir.path}/trial.fin';
    final trial = Ledgers.trial(path), acme = await trial.add('Acme', LedgerKind.company);
    final [first, other] = [
      for (final id in [NamedLedger.first, acme.id]) await trial.openerOf(id),
    ];
    expect((first.path, first.keys, other.keys), (path, null, null));
    await (await other.open())!.close();
    expect(File(other.path).existsSync(), isTrue);
    expect((await Ledgers.trial(path).read()).ledgers.last.name, 'Acme');
    expect(kept, isEmpty);
    for (final it in dir.listSync()) {
      expect(it.path, startsWith(path));
    }
  });

  test('changes made at once are all kept', () async {
    await Future.wait([
      for (final name in ['A', 'B', 'C']) ledgers.add(name, LedgerKind.company),
    ]);
    expect(await names(), ['', 'A', 'B', 'C']);
  });

  test('the Keychain items of the ledger from before keep their names', () {
    const first = Keychain('app'), other = Keychain('app', ledger: 'a1');
    expect((first.account, first.sharingService), ('ledger', 'app'));
    expect((other.account, other.sharingService), ('ledger-a1', 'app.a1'));
    expect(const Keychain.list('app').account, 'ledgers');
  });
}

class _Item implements KeyStore {
  const _Item(this._kept, this._name);
  final Map<String, String> _kept;
  final String _name;

  @override
  Future<String?> read() async => _kept[_name];
  @override
  Future<void> write(String key) async => _kept[_name] = key;
  @override
  Future<void> delete() async => _kept.remove(_name);
}
