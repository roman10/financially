import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/ledger.dart';
import 'package:paired_store/paired_store.dart' as lan;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:wifi/src/areas.dart';
import 'package:wifi/src/peer_rules.dart';
import 'package:wifi/wifi.dart';

import 'invented.dart';

const _names = WifiNames(
  codeScheme: 'pursefolk-test',
  discovery: lan.LanDiscovery(serviceType: '_pursefolk-test._tcp', namePrefix: 'PursefolkTest-'),
  port: 0,
);

/// Real TLS connections on this computer. Only Bonjour is pretended.
late Sodium sodium;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('paired_store');
  late Directory root;
  late WifiHost host;
  late FolderStore store;
  late HostedLedger shared;
  late RecoveryKey recovery;
  late _Files mac;
  late VaultKey key;
  late Duration clockAhead;
  var writes = 0;
  final macSecrets = <String, String>{};
  int? announced;
  late bool allowed;

  setUpAll(() async {
    HttpOverrides.global = null;
    sodium = await SodiumInit.init();
  });

  WifiHost newHost() => WifiHost(
    names: _names,
    secrets: _Secrets(macSecrets),
    hostId: 'mac',
    name: () async => 'Mac',
    onWrite: (vault) {
      expect(vault, key.vault);
      writes++;
    },
  )..ledgers = {key.vault: shared};

  HostedLedger newShared() => HostedLedger(
    store: store,
    owners: File('${root.path}/shared/owners.json'),
    welcome: () => Welcome(key, ledgerId: mac.ledger.id, now: DateTime.now().add(clockAhead)),
  );

  setUp(() async {
    macSecrets.clear();
    announced = null;
    allowed = false;
    clockAhead = Duration.zero;
    writes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'advertise':
          announced = (call.arguments as Map)['port'] as int;
        case 'stop':
          announced = null;
        case 'requestLocalNetwork':
          allowed = true;
          return 'granted';
        case 'localNetworkAccess':
          return allowed ? 'granted' : 'denied';
        case 'localAddress':
          return '127.0.0.1';
        case 'resolve':
          return announced == null ? null : {'host': '127.0.0.1', 'port': announced};
        default:
          throw MissingPluginException();
      }
      return null;
    });
    root = Directory.systemTemp.createTempSync('wifi_sync');
    recovery = RecoveryKey.make(sodium);
    store = FolderStore('${root.path}/shared/vault');
    key = await startVault(sodium, store, recovery);
    mac = _Files(root, 'mac')..device.startSharing(key);
    shared = newShared();
    host = newHost();
    await host.start();
  });
  tearDown(() async {
    await host.close();
    for (final files in _Files.all) {
      files.close();
    }
    _Files.all.clear();
    root.deleteSync(recursive: true);
  });

  Future<WifiPeer> pair(_Files files) async => WifiPeer.join(
    names: _names,
    stores: files.stores,
    sodium: sodium,
    text: await host.invite({key.vault}),
    name: files.name,
    accept: (welcomes) async {
      final welcome = welcomes.ledgers.single;
      files.device.join(welcome);
      files.key = welcome.key;
    },
  );

  Future<(WifiPeer, _Files)> join(String name) async {
    final files = _Files(root, name);
    return (await pair(files), files);
  }

  Future<SyncReport> syncMac() => Sync(mac.device, store, key).run();
  Future<T> connected<T>(
    (WifiPeer, _Files) phone,
    Future<T> Function(WifiStore store) use, {
    String? syncedAs,
  }) => phone.$1.connected(
    sodium,
    (_, storeOf) => use(storeOf(phone.$2.key.vault) as WifiStore),
    syncedAs: syncedAs,
  );
  Future<SyncReport> sync((WifiPeer, _Files) phone) =>
      connected(phone, (store) => Sync(phone.$2.device, store, phone.$2.key).run());

  test('pairing asks for the local network first', () async {
    expect(allowed, isFalse);
    await join('phone');
    expect(allowed, isTrue);
  });

  test('three devices end with the same ledger, history included', () async {
    mac.spend('Bakery');
    await syncMac();
    expect(writes, 0);
    final phone = await join('phone'), tablet = await join('tablet');
    expect([for (final p in await host.peers()) p.name], unorderedEquals(['phone', 'tablet']));
    // The entry, and the accounts that the app opened for it.
    expect((await sync(phone)).received, 2);

    // Each changes something without hearing of the others.
    mac.spend('Mac offline');
    phone.$2.spend('Phone offline');
    tablet.$2.spend('Tablet offline');
    for (var round = 0; round < 2; round++) {
      expect((await syncMac()).isClean, isTrue);
      expect((await sync(phone)).isClean, isTrue);
      expect((await sync(tablet)).isClean, isTrue);
    }
    await syncMac();
    expect(writes, isPositive);
    expect(mac.payees, {'Bakery', 'Mac offline', 'Phone offline', 'Tablet offline'});
    expect(contentsOf(phone.$2.ledger), contentsOf(mac.ledger));
    expect(contentsOf(tablet.$2.ledger), contentsOf(mac.ledger));
  });

  test('the shared folder holds nothing that can be read', () async {
    mac.spend('Bakery');
    await syncMac();
    final files = Directory(store.folder).listSync().whereType<File>();
    expect(files, hasLength(2));
    for (final file in files) {
      final text = latin1.decode(file.readAsBytesSync());
      expect(text, isNot(contains('Bakery')));
      expect(file.readAsBytesSync().first, 1);
    }
  });

  test('a phone with a ledger of its own is sent away, and the Mac forgets it', () async {
    mac.spend('Bakery');
    await syncMac();
    final phone = _Files(root, 'phone')..spend('Its own');
    await expectLater(pair(phone), throwsA(isA<OtherLedgerException>()));
    expect(await host.peers(), isEmpty);
    expect(phone.secrets, isEmpty);
    expect(phone.payees, {'Its own'});
  });

  test('so is a phone whose clock is wrong', () async {
    clockAhead = const Duration(days: 2);
    await expectLater(pair(_Files(root, 'phone')), throwsA(isA<ClocksDifferException>()));
    expect(await host.peers(), isEmpty);
    clockAhead = Duration.zero;
    await join('second');
    expect(await host.peers(), hasLength(1));
  });

  test('the Mac knows when a phone last synced, and under which name', () async {
    final phone = await join('phone'), files = phone.$2;
    expect((await host.peers()).single.lastCompletedAt, isNull);
    await connected(
      phone,
      (store) => Sync(files.device, store, files.key).run(),
      syncedAs: 'Renamed',
    );
    final seen = (await host.peers()).single;
    expect(seen.name, 'Renamed');
    expect(DateTime.now().difference(seen.lastCompletedAt!), lessThan(const Duration(minutes: 1)));

    await expectLater(
      connected(phone, (_) => throw const StoreException('No'), syncedAs: 'Failed'),
      throwsA(isA<StoreException>()),
    );
    expect((await host.peers()).single.name, 'Renamed');
  });

  test('only plain names of the right kind can be added', () async {
    final rules = PeerRules(store.folder, File('${root.path}/shared/other.json'));
    bool write(String path) => rules.allows('phone', lan.FileOperation.write, path);
    final id = 'a' * 16, writer = '0' * 26;
    expect(write('9-parts.$id.$writer.1-1'), isTrue);
    expect(write('9-file.$id.${'b' * 32}'), isTrue);
    for (final path in [
      '9-key.2.$id',
      '9-file.other',
      '9-notes.txt',
      'parts.$id.$writer.1-1',
      'x/9-parts.$id.$writer.1-1',
      'owners.json',
      'vault/9-parts.$id.$writer.1-1',
    ]) {
      expect(write(path), isFalse, reason: path);
    }
    for (final path in ['owners.json', '../9-a', 'other/9-a']) {
      expect(rules.allows('phone', lan.FileOperation.read, path), isFalse, reason: path);
    }
  });

  test('a phone gets the bank files behind the ledger', () async {
    mac.ledger.importStatements([inventedFile(0, 0)]);
    await syncMac();
    expect(await SourceFiles(mac.ledger, store, key).send(), (done: 1, failed: 0));
    final phone = await join('phone');
    await sync(phone);
    final id = phone.$2.ledger.changes.all('file').single.id;
    expect(phone.$2.ledger.fileBytes(id), isNull);
    final bytes = await connected(
      phone,
      (store) => SourceFiles(phone.$2.ledger, store, phone.$2.key).fetch(id),
    );
    expect(bytes, mac.ledger.fileBytes(id));
    expect(phone.$2.ledger.fileBytes(id), bytes);
  });

  test('a phone finishes after the Mac was gone in the middle, on another port', () async {
    final phone = await join('phone');
    for (var i = 0; i < 5; i++) {
      phone.$2.spend('Phone $i');
      await sync(phone);
    }
    mac.spend('Mac');
    await syncMac();
    phone.$2.spend('Last');
    final before = announced;
    await expectLater(
      connected(phone, (store) async {
        await store.list();
        await host.stop();
        return Sync(phone.$2.device, store, phone.$2.key).run();
      }),
      throwsA(isA<lan.LanHostUnavailable>()),
    );
    // As after a restart: the same certificate and devices, from the keychain.
    final blocker = await ServerSocket.bind(InternetAddress.anyIPv4, before!);
    addTearDown(blocker.close);
    host = newHost();
    await host.start();
    expect(announced, isNot(before));
    expect((await sync(phone)).isClean, isTrue);
    await syncMac();
    expect(contentsOf(phone.$2.ledger), contentsOf(mac.ledger));
    expect(mac.payees, containsAll(['Last', 'Mac', 'Phone 0']));
  });

  test('a phone can’t replace or delete the ledger’s key, or look elsewhere', () async {
    final phone = await join('phone');
    File('${root.path}/shared/private').writeAsStringSync('x');
    await connected(phone, (store) async {
      final key = (await store.list()).singleWhere((file) => file.name.startsWith('key.'));
      await store.get(key.id);
      await expectLater(store.delete(key.id), throwsA(isA<StoreException>()));
      await expectLater(store.put(key.name, Uint8List(3)), throwsA(isA<StoreException>()));
      await expectLater(store.files.read('private'), throwsA(anything));
      await expectLater(store.files.list(''), throwsA(anything));
      expect((await store.list()).where((file) => file.id == key.id), hasLength(1));
    });
  });

  test('a phone can’t change what others sent, not even after they are gone', () async {
    mac.ledger.importStatements([inventedFile(0, 0)]);
    await syncMac();
    await SourceFiles(mac.ledger, store, key).send();
    final gone = await join('gone');
    gone.$2.spend('Gone');
    await sync(gone);
    await host.remove((await host.peers()).single.id);
    // As after a restart, so that it has to remember whose log is whose.
    await host.close();
    shared = newShared();
    host = newHost();
    await host.start();

    final phone = await join('phone');
    phone.$2.spend('Phone');
    expect((await sync(phone)).isClean, isTrue);
    final own = phone.$2.device.state.writer;
    await connected(phone, (store) async {
      final before = await store.list();
      final others = [
        for (final file in before)
          if (!file.name.contains('.$own.')) file,
      ];
      // The key, the bank file, and the logs of the Mac and of the phone that is gone.
      expect(others, hasLength(4));
      for (final file in others) {
        await expectLater(store.delete(file.id), throwsA(isA<StoreException>()));
        await expectLater(
          store.put(file.name, Uint8List(file.size)),
          throwsA(isA<StoreException>()),
          reason: file.name,
        );
        if (LogName.parse(file.name) case final log?) {
          final next = LogName(log.keyId, log.writer, log.last + 1, log.last + 1);
          await expectLater(store.put('$next', Uint8List(9)), throwsA(isA<StoreException>()));
        }
      }
      expect({for (final f in await store.list()) f.id}, {for (final f in before) f.id});
      // Its own log is its to tidy up.
      final mine = before.singleWhere((file) => file.name.contains('.$own.'));
      await store.delete(mine.id);
      expect(await store.list(), hasLength(before.length - 1));
    });
    expect((await sync(phone)).added, 0);
    await syncMac();
    expect(mac.payees, containsAll(['Gone', 'Phone']));
  });

  test('a phone that pairs again goes on under a new name', () async {
    final phone = await join('phone');
    phone.$2.spend('Before');
    await sync(phone);
    final oldWriter = phone.$2.device.state.writer;
    final again = await pair(phone.$2);
    expect(phone.$2.device.state.writer, isNot(oldWriter));
    phone.$2.spend('After');
    expect((await sync((again, phone.$2))).isClean, isTrue);
    await syncMac();
    expect(mac.payees, {'Before', 'After'});
    expect(contentsOf(phone.$2.ledger), contentsOf(mac.ledger));
  });

  group('several ledgers:', () {
    late FolderStore otherStore;
    late VaultKey otherKey;
    late _Files other;

    setUp(() async {
      otherStore = FolderStore('${root.path}/other/vault');
      otherKey = await startVault(sodium, otherStore, recovery);
      other = _Files(root, 'mac-other')
        ..device.startSharing(otherKey)
        ..spend('Company');
      await Sync(other.device, otherStore, otherKey).run();
      mac.spend('Family');
      await syncMac();
      host.ledgers = {
        key.vault: shared,
        otherKey.vault: HostedLedger(
          store: otherStore,
          owners: File('${root.path}/other/owners.json'),
          welcome: () => Welcome(
            otherKey,
            ledgerId: other.ledger.id,
            now: DateTime.now(),
            name: 'Acme',
            kind: 'company',
          ),
        ),
      };
    });

    Future<(WifiPeer, Welcomes)> pairFor(String name, Set<String> vaults) async {
      late Welcomes got;
      final peer = await WifiPeer.join(
        names: _names,
        stores: _names.stores(_Secrets({})),
        sodium: sodium,
        text: await host.invite(vaults),
        name: name,
        accept: (welcomes) async => got = welcomes,
      );
      return (peer, got);
    }

    List<String> vaultsOf(Welcomes welcomes) => [for (final w in welcomes.ledgers) w.key.vault];
    Future<Welcomes> ask(WifiPeer peer) => peer.connected(sodium, (welcomes, _) async => welcomes);
    Future<int> count(WifiPeer peer, String vault) =>
        peer.connected(sodium, (_, storeOf) async => (await storeOf(vault).list()).length);
    Matcher isRefused() => throwsA(isA<StoreException>());

    test('each phone gets those that it was given, and can’t reach the others', () async {
      final (one, first) = await pairFor('one', {key.vault});
      final (both, second) = await pairFor('both', {otherKey.vault, key.vault});
      expect(vaultsOf(first), [key.vault]);
      expect(vaultsOf(second), [key.vault, otherKey.vault]);
      expect((second.ledgers.last.name, second.ledgers.last.kind), ('Acme', 'company'));

      expect(await count(one, key.vault), 2);
      expect(await count(both, otherKey.vault), 2);
      await expectLater(count(one, otherKey.vault), isRefused());
      final remote = lan.LanStore(one.stores.connect(one.pairing));
      addTearDown(remote.close);
      await expectLater(remote.read(welcomesFor(both.pairing.peerId)), throwsA(anything));
      await expectLater(
        remote.write(welcomesFor(one.pairing.peerId), Uint8List(1)),
        throwsA(anything),
      );
      await expectLater(remote.list('ledgers'), throwsA(anything));
      await expectLater(remote.list('vault'), throwsA(anything));
      await expectLater(
        one.connected(
          sodium,
          (_, storeOf) =>
              storeOf(otherKey.vault).put('file.${otherKey.id}.${'b' * 32}', Uint8List(1)),
        ),
        isRefused(),
      );
    });

    test('that can be changed without another code, also after a restart', () async {
      final (peer, _) = await pairFor('phone', {key.vault});
      final id = peer.pairing.peerId;
      await host.peers();
      expect(host.givenTo(id), {key.vault});
      await host.give(id, {key.vault, otherKey.vault});
      expect(vaultsOf(await ask(peer)), [key.vault, otherKey.vault]);

      final ledgers = host.ledgers;
      await host.close();
      host = newHost()..ledgers = ledgers;
      await host.start();
      expect(vaultsOf(await ask(peer)), [key.vault, otherKey.vault]);
      await host.give(id, {otherKey.vault});
      expect(vaultsOf(await ask(peer)), [otherKey.vault]);
      await expectLater(count(peer, key.vault), isRefused());

      // One that was removed on the Mac isn't there for anyone.
      host.ledgers = {key.vault: shared};
      expect((await ask(peer)).ledgers, isEmpty);
      await expectLater(count(peer, otherKey.vault), isRefused());
      await host.remove(id);
      expect(await host.peers(), isEmpty);
      expect(host.givenTo(id), isEmpty);
    });

    test('what a code gives doesn’t change once somebody has used it', () async {
      final (peer, _) = await pairFor('phone', {key.vault});
      await host.invite({otherKey.vault});
      expect(vaultsOf(await ask(peer)), [key.vault]);
    });

    test('a code that was put away lets nobody in', () async {
      final code = await host.invite({key.vault});
      expect(lan.LanPairingCode.parse(code, scheme: _names.codeScheme).endpoint?.port, host.port);
      await host.dropCode();
      await expectLater(
        WifiPeer.join(
          names: _names,
          stores: _names.stores(_Secrets({})),
          sodium: sodium,
          text: code,
          name: 'late',
          accept: (_) async {},
        ),
        throwsA(anything),
      );
      expect(await host.peers(), isEmpty);
    });
  });

  test('a removed phone is shut out, and the other one needs the new code', () async {
    final lost = await join('lost'), kept = await join('kept');
    mac.spend('Before');
    await syncMac();
    await sync(lost);
    await sync(kept);
    final lostPeer = (await host.peers()).singleWhere((peer) => peer.name == 'lost');
    await host.remove(lostPeer.id);
    key = await Sync(mac.device, store, key).replaceKeys(recovery);
    mac.spend('After');
    await syncMac();
    await expectLater(sync(lost), throwsA(isA<lan.LanAccessRevoked>()));
    await expectLater(sync(kept), throwsA(isA<NewerKeyException>()));

    // Something the kept phone wrote before it heard of this isn't lost.
    kept.$2.spend('Kept offline');
    final again = await pair(kept.$2);
    await sync((again, kept.$2));
    await syncMac();
    expect(mac.payees, {'Before', 'After', 'Kept offline'});
    expect(contentsOf(kept.$2.ledger), contentsOf(mac.ledger));
  });
}

class _Files {
  _Files(this.root, this.name) {
    Directory('${root.path}/$name').createSync();
    all.add(this);
  }
  static final all = <_Files>[];
  final Directory root;
  final String name;
  final secrets = <String, String>{};
  late final stores = _names.stores(_Secrets(secrets));

  /// Only of a phone.
  late VaultKey key;

  late final device = Device.open(
    Ledger.open('${root.path}/$name/ledger.fin'),
    sodium: sodium,
    statePath: '${root.path}/$name/sync.sqlite',
    markPath: '${root.path}/$name/mark.json',
  );
  Ledger get ledger => device.ledger;

  void close() {
    device.close();
    ledger.close();
  }

  void spend(String text) => addSpending(ledger, text);
  Set<String?> get payees => {for (final t in ledger.entries.whereType<Transaction>()) t.payee};
}

class _Secrets implements lan.SecretStore {
  _Secrets(this.values);
  final Map<String, String> values;
  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> write(String name, String value) async => values[name] = value;
  @override
  Future<void> delete(String name) async => values.remove(name);
}
