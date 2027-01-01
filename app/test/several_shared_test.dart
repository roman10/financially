import 'dart:io';

import 'package:pursefolk/src/devices/desktop_host.dart';
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:wifi/wifi.dart';

import 'sharing_support.dart';
import 'support.dart';

/// One Mac with several ledgers, and phones that each get some of them. Real isolates, files and
/// TLS connections, without the screens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final network = PretendedNetwork();
  late Sodium sodium;
  late Directory root;
  late Ledgers ledgers;
  late NamedLedger family, acme;
  late LedgerSwitcher switcher;
  late LedgerLink link;
  late DesktopSharing sharing;

  Future<void> fill(NamedLedger ledger, String payee) async {
    final link = (await (await ledgers.openerOf(ledger.id)).open())!;
    await link.change(Spend(payee));
    await link.close();
  }

  /// What `Start` does when it opens [ledger].
  Future<void> open(NamedLedger ledger) async {
    await switcher.settled(ledger.id);
    link = (await (await ledgers.openerOf(ledger.id)).open())!;
    sharing = DesktopSharing(
      link,
      host: switcher.host!,
      place: (await ledgers.placeOf(ledger.id))!,
      shareOther: switcher.share,
      syncOther: switcher.sync,
      wait: const Duration(milliseconds: 20),
    );
    await sharing.start();
  }

  Future<void> closeLedger() async {
    await sharing.close();
    await link.close();
  }

  Future<void> startApp(NamedLedger ledger) async {
    switcher = LedgerSwitcher(
      ledgers,
      await ledgers.read(),
      today: () => Day(2030, 12, 5),
      host: DesktopHost(
        names: testNames,
        secrets: ledgers.hostSecrets!,
        help: DesktopHelp(
          leaveOutOfBackups: (_) async {},
          stayResponsive: ({required isOn}) async {},
          computerName: () async => 'Mac',
        ),
      ),
    );
    await open(ledger);
  }

  Future<void> quit() async {
    await closeLedger();
    await switcher.allSettled;
    await switcher.host!.close();
    switcher.dispose();
  }

  setUpAll(() async {
    HttpOverrides.global = null;
    sodium = await SodiumInit.init();
  });
  setUp(() async {
    network.start();
    root = Directory.systemTemp.createTempSync('several_shared_test');
    final kept = <String, String>{};
    ledgers = Ledgers(
      firstPath: '${root.path}/ledger.fin',
      othersFolder: '${root.path}/ledgers',
      list: _Item(kept, 'list'),
      keysOf: (id) => _Item(kept, id),
      formats: '${root.path}/formats',
      secretsOf: (id) => TrialSecrets('${root.path}/secrets-$id.json'),
      hostSecrets: TrialSecrets('${root.path}/this-mac.json'),
    );
    acme = await ledgers.add('Acme', LedgerKind.company, also: {NamedLedger.first: 'Family'});
    family = (await ledgers.read()).ledgers.first;
    await fill(family, 'Owl');
    await fill(acme, 'Heron');
    await startApp(family);
  });
  tearDown(() async {
    await quit();
    root.deleteSync(recursive: true);
  });

  Future<_Phone> pair(String name, Set<String> ids) async {
    await sharing.showCode(ids);
    expect(sharing.trouble, isNull);
    final phone = _Phone(name, sodium, '${root.path}/$name');
    addTearDown(phone.close);
    await phone.pair(sharing.code!);
    await until(() => sharing.joined?.name == name);
    return phone;
  }

  Set<String> given(String name) =>
      sharing.devices!.firstWhere((device) => device.name == name).ledgers;
  Future<bool> has(String payee) async => (await link.ask(const Payees())).contains(payee);

  test('a ledger whose key is gone isn’t shared', () async {
    await ledgers.keysOf!(family.id).delete();
    await sharing.showCode({family.id});
    expect(sharing.trouble, contains('enter your recovery key'));
    expect(sharing.code, isNull);
    expect(Directory('${root.path}/sharing').existsSync(), isFalse);
  });

  test('each phone gets only those that it was given', () async {
    final mine = await pair('mine', {family.id, acme.id});
    final hers = await pair('hers', {acme.id});
    expect((await mine.sync()).keys, ['Family', 'Acme'], reason: 'The open one is first.');
    expect(await mine.sync(), {
      'Family': {'Owl'},
      'Acme': {'Heron'},
    });
    expect(await hers.sync(), {
      'Acme': {'Heron'},
    });
    expect(given('mine'), {family.id, acme.id});
    expect(given('hers'), {acme.id});
  });

  test('a ledger that isn’t open goes on both ways', () async {
    final phone = await pair('phone', {family.id, acme.id});
    await phone.sync();

    // From the phone to one that is closed, which has it once it is opened.
    phone.spend('Acme', 'Phone');
    await phone.sync();
    expect(await has('Phone'), isFalse);
    await closeLedger();
    await open(acme);
    await untilAsync(() => has('Phone'));

    // From the Mac, with Family closed now.
    final file = File('${root.path}/family.beancount')
      ..writeAsStringSync('''
2030-01-01 open Assets:Bank USD
2030-01-01 open Expenses:Food USD
2030-02-01 * "Imported" "Lunch"
  Assets:Bank  -5.00 USD
  Expenses:Food
''');
    final read = await link.change(ReadFiles([file.path]));
    final saved = await switcher.save(family, SaveFiles(read));
    expect((await phone.sync())['Family'], containsAll(['Owl', 'Imported']));
    await switcher.takeBack([saved]);
    expect((await phone.sync())['Family'], {'Owl'});
  });

  test('what a phone gets is changed later, without another scan', () async {
    final phone = await pair('phone', {family.id});
    final id = sharing.devices!.single.id;
    await sharing.give(id, {family.id, acme.id});
    expect(sharing.trouble, isNull);
    expect((await phone.sync()).keys, ['Family', 'Acme']);
    await sharing.give(id, {acme.id});
    expect(given('phone'), {acme.id});
    expect((await phone.sync()).keys, ['Acme']);
  });

  test('whoever loses a ledger has no key any more for what comes later', () async {
    final host = switcher.host!;
    Future<String> keyOf(NamedLedger ledger) async => (await host.sharedOf(ledger.id))!.key;
    final phone = await pair('phone', {family.id, acme.id});
    await pair('lost', {family.id, acme.id});
    String idOf(String name) => sharing.devices!.singleWhere((device) => device.name == name).id;

    // Only the one that was taken away, which isn't open.
    var before = (await keyOf(family), await keyOf(acme));
    await sharing.give(idOf('phone'), {family.id});
    await untilAsync(() async => await keyOf(acme) != before.$2);
    expect(await keyOf(family), before.$1);

    before = (await keyOf(family), await keyOf(acme));
    await sharing.remove(idOf('lost'));
    await untilAsync(
      () async => await keyOf(family) != before.$1 && await keyOf(acme) != before.$2,
    );
    await until(() => !sharing.keepsOldKey);
    await sharing.give(idOf('phone'), {family.id, acme.id});
    expect(await phone.sync(), {
      'Family': {'Owl'},
      'Acme': {'Heron'},
    });
  });

  test('the key of before doesn’t come back if the file of the newest one is gone', () async {
    final host = switcher.host!;
    int epochOf(SharedLedger shared) => VaultKey.parse(sodium, shared.key).epoch;
    await pair('lost', {family.id});
    await sharing.remove(sharing.devices!.single.id);
    await untilAsync(() async => epochOf((await host.sharedOf(family.id))!) == 2);
    for (final file in Directory(sharing.place.files.sealed).listSync()) {
      if (file.path.contains('-key.2.')) file.deleteSync();
    }
    await sharing.showCode({family.id});
    await untilAsync(() async => epochOf((await host.sharedOf(family.id))!) == 3);
    expect(epochOf((await sharing.place.read())!), 3);
    expect((sharing.trouble, sharing.keepsOldKey), (null, false));
  });

  test('one that is removed while its key is replaced isn’t shared again', () async {
    final host = switcher.host!;
    await pair('lost', {family.id, acme.id});
    final id = sharing.devices!.single.id;
    await host.remove(id);
    final syncing = switcher.sync(acme.id);
    await untilAsync(() async => (await host.sharedOf(acme.id)) != null);
    await host.know([]);
    await syncing;
    expect(await host.sharedOf(acme.id), isNull);
  });

  test('after a restart phones reach all of them, also with one open that nobody has', () async {
    final phone = await pair('phone', {family.id});
    await quit();
    network.port = null;
    await startApp(acme);
    await until(() => network.port != null && sharing.devices!.isNotEmpty);
    expect(given('phone'), {family.id});
    expect(await phone.sync(), {
      'Family': {'Owl'},
    });
  });

  test('one that was removed is gone for phones too, until it is put back', () async {
    final phone = await pair('phone', {family.id, acme.id});
    await switcher.remove(acme);
    await untilAsync(() async => (await phone.sync()).length == 1);
    // Another change meanwhile doesn't lose it.
    await sharing.give(sharing.devices!.single.id, {family.id});
    await switcher.putBack(acme);
    await untilAsync(() async => (await phone.sync()).containsKey('Acme'));
  });

  test('a new name goes to the phone', () async {
    final phone = await pair('phone', {acme.id});
    await switcher.edit({acme.id: ('Nori', LedgerKind.household)});
    await untilAsync(() async => (await phone.sync()).containsKey('Nori'));
  });

  test('an empty one can’t be given yet, and says so by its name', () async {
    await switcher.create('Nori', LedgerKind.company);
    final nori = switcher.ledgers.last;
    await sharing.showCode({family.id, nori.id});
    expect(sharing.trouble, startsWith('Nori is still empty'));
    expect((sharing.code, sharing.isPairing), (null, false));
    await sharing.showCode({family.id});
    expect((sharing.code == null, sharing.trouble), (false, null));
  });

  group('one that is made for a phone', () {
    /// Makes Nori for the phones with these names, and opens it as `Start` does.
    Future<NamedLedger> make(Set<String> names) async {
      await switcher.create(
        'Nori',
        LedgerKind.company,
        phones: {
          for (final device in sharing.devices!)
            if (names.contains(device.name)) device.id,
        },
      );
      await closeLedger();
      await open(switcher.current);
      await until(() => sharing.devices?.isNotEmpty ?? false);
      return switcher.current;
    }

    String idOf(String name) => sharing.devices!.singleWhere((device) => device.name == name).id;

    test('goes there with the first thing in it, beside what the phone has', () async {
      final mine = await pair('mine', {family.id}), hers = await pair('hers', {family.id});
      final nori = await make({'mine'});
      expect(given('mine'), {family.id});
      expect(sharing.promisedTo(idOf('mine')), {nori.id});
      expect(sharing.promisedTo(idOf('hers')), isEmpty);
      expect((await mine.sync()).keys, ['Family']);
      expect(sharing.trouble, isNull);

      await link.change(const Spend('Kelp'));
      await until(() => given('mine').contains(nori.id));
      expect(await mine.sync(), {
        'Family': {'Owl'},
        'Nori': {'Kelp'},
      });
      expect((await hers.sync()).keys, ['Family']);
      expect(sharing.promisedTo(idOf('mine')), isEmpty);
      expect(sharing.trouble, isNull);

      await link.change(const Spend('Dulse'));
      await untilAsync(() async => (await mine.sync())['Nori']!.contains('Dulse'));
    });

    test('is still promised after a restart', () async {
      final phone = await pair('phone', {family.id});
      final nori = await make({'phone'});
      await quit();
      network.port = null;
      await startApp(nori);
      await until(() => sharing.devices?.isNotEmpty ?? false);
      await link.change(const Spend('Kelp'));
      await untilAsync(() async => (await phone.sync()).containsKey('Nori'));
    });

    test('goes there too if it is closed right after the first thing', () async {
      final phone = await pair('phone', {family.id});
      await make({'phone'});
      await link.change(const Spend('Kelp'));
      await closeLedger();
      await open(family);
      expect((await phone.sync())['Nori'], {'Kelp'});
    });

    test('stays promised, or not, as the person says in Devices', () async {
      final phone = await pair('phone', {family.id});
      final nori = await make({'phone'}), id = idOf('phone');
      await sharing.give(id, {family.id, acme.id, nori.id});
      expect(sharing.trouble, isNull);
      expect(given('phone'), {family.id, acme.id});
      expect(sharing.promisedTo(id), {nori.id});
      await sharing.give(id, {family.id});
      expect(sharing.promisedTo(id), isEmpty);
      await link.change(const Spend('Kelp'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect((await phone.sync()).keys, ['Family']);
    });

    test('goes there with the next change if it couldn’t the first time', () async {
      final phone = await pair('phone', {family.id}), nori = await make({'phone'});
      final key = ledgers.keysOf!(nori.id), kept = (await key.read())!;
      await key.delete();
      await link.change(const Spend('Kelp'));
      await until(() => sharing.trouble != null);
      expect(sharing.promisedTo(idOf('phone')), {nori.id});
      expect((await phone.sync()).keys, ['Family']);
      await key.write(kept);
      await link.change(const Spend('Dulse'));
      await untilAsync(() async => (await phone.sync()).containsKey('Nori'));
      expect(sharing.trouble, isNull);
    });

    test('doesn’t go to one that was removed meanwhile', () async {
      await pair('phone', {family.id});
      final other = await pair('other', {family.id}), nori = await make({'phone', 'other'});
      await sharing.remove(idOf('phone'));
      expect((await switcher.host!.promised())[nori.id], {idOf('other')});
      await link.change(const Spend('Kelp'));
      await untilAsync(() async => (await other.sync()).containsKey('Nori'));
    });
  });

  test('the name that is announced doesn’t follow a ledger', () async {
    await pair('phone', {family.id});
    final kept = File('${root.path}/this-mac.json').readAsStringSync();
    final vault = (await switcher.host!.sharedOf(family.id))!.key;
    expect(kept, isNot(contains(vault)));
    expect(kept, contains('this-mac'));
  });
}

/// A phone that keeps every ledger that it is given.
class _Phone {
  _Phone(this.name, this._sodium, this._folder) {
    Directory(_folder).createSync();
  }
  final String name, _folder;
  final Sodium _sodium;
  final _devices = <String, Device>{};
  final _names = <String, String>{};
  late final WifiPeer _peer;

  Future<void> pair(String code) async => _peer = await WifiPeer.join(
    names: testNames,
    stores: testNames.stores(TrialSecrets('$_folder/secrets.json')),
    sodium: _sodium,
    text: code,
    name: name,
    accept: (_) async {},
  );

  /// Who was paid, by the name of each ledger that the Mac shares with it now.
  Future<Map<String, Set<String?>>> sync() => _peer.connected(_sodium, (welcomes, storeOf) async {
    final payees = <String, Set<String?>>{};
    for (final welcome in welcomes.ledgers) {
      final vault = welcome.key.vault;
      final device = _devices[vault] ??= Device.open(
        Ledger.open('$_folder/$vault.fin'),
        sodium: _sodium,
        statePath: '$_folder/$vault.sqlite',
        markPath: '$_folder/$vault.json',
      )..join(welcome);
      _names[welcome.name] = vault;
      // As the app does: the key may be replaced right after this one was given.
      await Sync(device, storeOf(vault), welcome.key, isKeyCurrent: true).run();
      payees[welcome.name] = payeesIn(device.ledger);
    }
    return payees;
  }, syncedAs: name);

  void spend(String ledger, String payee) =>
      _devices[_names[ledger]]!.ledger.enter('Added $payee', spending(payee));

  void close() {
    for (final device in _devices.values) {
      device.close();
      device.ledger.close();
    }
  }
}

class _Item implements KeyStore {
  _Item(this.kept, this.name);
  final Map<String, String> kept;
  final String name;

  @override
  Future<String?> read() async => kept[name];
  @override
  Future<void> write(String key) async => kept[name] = key;
  @override
  Future<void> delete() async => kept.remove(name);
}
