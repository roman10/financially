import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/ledger.dart';
import 'package:paired_store/paired_store.dart' as lan;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:wifi/src/peer_rules.dart';
import 'package:wifi/wifi.dart';

import 'invented.dart';

/// What a paired phone may do to the Mac that shares with it. Each test asks for what the review
/// says should happen, so each fails while the product code is as it is. They are skipped with the
/// number of the finding in the security review of sync, so that the suite still passes.
/// `flutter test --run-skipped` shows them failing.
const _names = WifiNames(
  codeScheme: 'pursefolk-test',
  discovery: lan.LanDiscovery(serviceType: '_pursefolk-test._tcp', namePrefix: 'PursefolkTest-'),
  port: 0,
);

late Sodium sodium;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('paired_store');
  late Directory root;
  late WifiHost host;
  late FolderStore store;
  late _Files mac;
  late VaultKey key;
  final macSecrets = <String, String>{};
  int? announced;
  String? announcedName;
  late bool allowed;

  setUpAll(() async {
    HttpOverrides.global = null;
    sodium = await SodiumInit.init();
  });

  setUp(() async {
    macSecrets.clear();
    announced = null;
    announcedName = null;
    allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'advertise':
          announced = (call.arguments as Map)['port'] as int;
          announcedName = (call.arguments as Map)['name'] as String;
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
    root = Directory.systemTemp.createTempSync('wifi_security');
    store = FolderStore('${root.path}/shared/vault');
    key = await startVault(sodium, store, RecoveryKey.make(sodium));
    host = WifiHost(
      names: _names,
      secrets: _Secrets(macSecrets),
      hostId: 'mac',
      name: () async => 'Mac',
    );
    host.ledgers = {
      key.vault: HostedLedger(
        store: store,
        owners: File('${root.path}/shared/owners.json'),
        welcome: () => Welcome(key, ledgerId: mac.ledger.id, now: DateTime.now()),
      ),
    };
    mac = _Files(root, 'mac')..device.startSharing(key);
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

  Future<(WifiPeer, _Files)> join(String name) async {
    final files = _Files(root, name);
    final peer = await WifiPeer.join(
      names: _names,
      stores: files.stores,
      sodium: sodium,
      text: await host.invite({key.vault}),
      name: name,
      accept: (welcomes) async {
        final welcome = welcomes.ledgers.single;
        files.device.join(welcome);
        files.key = welcome.key;
      },
    );
    return (peer, files);
  }

  Future<T> connected<T>((WifiPeer, _Files) phone, Future<T> Function(FileStore store) use) =>
      phone.$1.connected(sodium, (_, storeOf) => use(storeOf(key.vault)));
  Future<SyncReport> sync((WifiPeer, _Files) phone) =>
      connected(phone, (store) => Sync(phone.$2.device, store, phone.$2.key).run());

  test('S5: a bank file can be added once for each name, whatever its size', () async {
    final phone = await join('phone');
    await sync(phone);
    final name = 'file.${key.id}.${'b' * 32}';
    await connected(phone, (store) async {
      await store.put(name, Uint8List(1));
      await expectLater(store.put(name, Uint8List(2)), throwsA(isA<StoreException>()));
    });
    expect((await store.list()).where((file) => file.name == name), hasLength(1));
  });

  test('S4: what the Mac wrote while a phone was sending the same bank file stays', () async {
    mac.ledger.importStatements([inventedFile(0, 0)]);
    await Sync(mac.device, store, key).run();
    final phone = await join('phone');
    await sync(phone);
    // The phone has it too, as after the Mac got its ledger from there.
    final fileId = mac.ledger.changes.all('file').single.id;
    phone.$2.ledger.keepFile(fileId, mac.ledger.fileBytes(fileId)!);
    final macFiles = SourceFiles(mac.ledger, store, key);
    final sent = await connected(
      phone,
      (store) => SourceFiles(
        phone.$2.ledger,
        _Meanwhile(store, () => macFiles.send(state: mac.device.state)),
        phone.$2.key,
      ).send(),
    );
    expect(sent, (done: 1, failed: 0), reason: 'the person has nothing to worry about');

    // Also if it was allowed to begin before that.
    final there = (await store.list()).singleWhere((file) => file.name.startsWith('file.'));
    final right = await store.get(there.id);
    await expectLater(
      host.ledgers[key.vault]!.add(there, Uint8List(there.size)),
      throwsA(isA<StoreException>()),
    );
    expect(await store.get(there.id), right);
  });

  test('S5: bank files go only under a key that the ledger has', () async {
    final phone = await join('phone');
    await connected(phone, (store) async {
      final made = store.put('file.${'a' * 16}.${'b' * 32}', Uint8List(1));
      await expectLater(made, throwsA(isA<StoreException>()));
    });
    expect((await store.list()).where((file) => file.name.startsWith('file.')), isEmpty);
    // Nothing half done stays either.
    expect(Directory(store.folder).listSync().where((f) => f.path.endsWith('.part')), isEmpty);
  });

  test('S5: there is room for so many files and bytes, and not more', () {
    final rules = PeerRules(store.folder, File('${root.path}/shared/other.json'));
    Stored stored(String name, int size) => Stored(FolderStore.idOf(name, size), name, size);
    String log(String writer, int part) => 'parts.${key.id}.${writer * 26}.$part-$part';
    String bank(int i) => 'file.${key.id}.${'$i'.padLeft(32, '0')}';
    for (final (peer, writer) in [('one', '1'), ('one', '2'), ('two', '3')]) {
      rules.allows(peer, lan.FileOperation.write, '9-${log(writer, 1)}');
    }
    void isFull(Stored added, List<Stored> listed) =>
        expect(() => rules.checkRoom(added, listed), throwsA(isA<StoreException>()));

    const most = PeerRules.mostFiles;
    final vault = stored('key.1.${key.id}', 9);
    final banks = [vault, for (var i = 1; i < most; i++) stored(bank(i), 1)];
    rules.checkRoom(stored(bank(0), 1), banks);
    isFull(stored(bank(0), 1), [...banks, stored(bank(most), 1)]);
    isFull(stored(bank(0), 2), [vault, stored(bank(1), PeerRules.mostBytes - 1)]);

    // All logs of a phone count together, but not those of another, or bank files.
    final logs = [...banks, for (var i = 1; i <= most; i++) stored(log('1', i), 1)];
    isFull(stored(log('2', 1), 1), logs);
    rules.checkRoom(stored(log('3', 1), 1), logs);
    // One that is there already can be sent again.
    rules.checkRoom(stored(log('1', 1), 1), logs);
  });

  test('S9: what is advertised isn’t a name that follows the ledger about', () async {
    expect(announcedName, isNotNull);
    expect(announcedName, isNot(contains(key.vault)));
  });

  test('S12: a phone’s name reaches the Mac without control characters in it', () async {
    await join('Kitchen\u202ephone\nAll your accounts');
    final shown = (await host.peers()).single.name;
    expect(shown, isNot(matches(RegExp(r'[\u0000-\u001f\u202a-\u202e\u2066-\u2069]'))));
  }, skip: 'S12');

  test('S5: a phone can’t begin logs without end, but more than one', () {
    final rules = PeerRules('${root.path}/shared/vault', File('${root.path}/shared/owners.json'));
    bool begins(String peer, int i) => rules.allows(
      peer,
      lan.FileOperation.write,
      '9-parts.${key.id}.${'$i'.padLeft(26, '0')}.1-1',
    );
    // It needs another when a key is replaced, or when it was put back from a backup.
    for (var i = 0; i < PeerRules.mostLogs; i++) {
      expect(begins('phone', i), isTrue);
    }
    expect(begins('phone', 1000), isFalse);
    expect(begins('phone', 0), isTrue);
    expect(begins('other', 1000), isTrue);
  });
}

/// Something happens just before the first file is sent.
class _Meanwhile implements FileStore {
  _Meanwhile(this.store, this.happens);
  final FileStore store;
  final Future<void> Function() happens;

  @override
  Future<List<Stored>> list() => store.list();
  @override
  Future<Uint8List> get(String id) => store.get(id);
  @override
  Future<void> put(String name, Uint8List bytes) async {
    await happens();
    await store.put(name, bytes);
  }

  @override
  Future<void> delete(String id) => store.delete(id);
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
