import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/src/log_file.dart';
import 'package:sync/sync.dart';
import 'package:test/test.dart';

import 'devices.dart';
import 'memory_store.dart';

/// What a device that was paired once can do to the others, and what the formats leave a later
/// version unable to change. Each test asks for what the review says should happen, so each fails
/// while the product code is as it is. They are skipped with the number of the finding in
/// the security review of sync, so that the suite still passes. `dart test --run-skipped` shows them
/// failing.
///
/// A paired device holds the vault key and may write a log of its own, see
/// `packages/wifi/test/security_test.dart`. Nothing here needs more than that.
void main() {
  late MemoryStore store;
  late RecoveryKey recovery;
  late VaultKey key;

  setUpAll(() async => sodium = await SodiumInit.init());
  setUp(() async {
    store = MemoryStore();
    recovery = RecoveryKey.make(sodium);
    key = await startVault(sodium, store, recovery);
  });

  TestDevice device() => TestDevice(store, key);

  /// Puts one part of [writer] in the store, as the paired device with this [identity] would.
  Future<void> putPart(Identity identity, String writer, Map<String, Object?> part) async {
    final number = part['part']! as int;
    final name = LogName(key.id, writer, number, number);
    final line = identity.signPart(writer, jsonEncode({'proofs': <String>[], ...part}));
    await store.put('$name', sealLines(key, name, [line]));
  }

  /// A writer name that no device uses, which nobody can write a log for.
  String invented() => IdMaker().next();

  test('S1: a part that opens to far more than it took to send is refused', () {
    // 64 MiB of plaintext packs into a few dozen kilobytes, and paired_store lets a device send
    // 128 MiB of them.
    const pad = 64 * 1024 * 1024;
    final name = LogName(key.id, invented(), 1, 1);
    final sealed = sealLines(key, name, [
      jsonEncode({
        'part': 1,
        'after': '',
        'heads': <String, int>{},
        'batches': <Object?>[],
        'pad': ' ' * pad,
      }),
    ]);
    expect(sealed.length, lessThan(pad ~/ 500));
    // The length, so that a failure here doesn't print 64 MiB of it.
    expect(() => openLines(key, name, sealed).single.length, throwsFormatException);
  });

  test('S2: a head that no file backs doesn’t stop the key from being replaced', () async {
    final mac = device()..spend('Tea');
    await mac.sync();
    // A paired device says that a writer nobody has ever seen is already at part 999999.
    final thief = device().device.identity;
    await putPart(thief, thief.newWriter(), {
      'part': 1,
      'after': '',
      'heads': {invented(): 999999},
      'batches': <Object?>[],
    });
    // It has to be said, because a store that lost a device's files looks the same.
    expect((await mac.sync()).missing, isNotEmpty);
    await expectLater(
      Sync(mac.device, store, key).replaceKeys(recovery),
      throwsA(isA<NotAllReadException>()),
    );
    // Otherwise the second half of removing a device could never be done.
    mac.key = await Sync(mac.device, store, key).replaceKeys(recovery, evenIfMissing: true);
    expect((await mac.sync()).isClean, isTrue);
    final fresh = TestDevice(store, mac.key);
    await fresh.sync();
    expectSame([mac, fresh]);
  });

  test('S2: nor does one that says this device itself wrote more than it did', () async {
    final mac = device()..spend('Tea');
    await mac.sync();
    final thief = device().device.identity;
    await putPart(thief, thief.newWriter(), {
      'part': 1,
      'after': '',
      'heads': {mac.device.state.writer: 999999},
      'batches': <Object?>[],
    });
    await expectLater(mac.sync(), throwsA(isA<CopiedDeviceException>()));
    await expectLater(
      Sync(mac.device, store, key).replaceKeys(recovery),
      throwsA(isA<CopiedDeviceException>()),
    );
    mac
      ..key = await Sync(mac.device, store, key).replaceKeys(recovery, evenIfMissing: true)
      ..spend('Bus');
    expect((await mac.sync()).isClean, isTrue);
    final fresh = TestDevice(store, mac.key);
    await fresh.sync();
    expectSame([mac, fresh]);
  });

  group('S3: the changes in a part belong to the device that wrote them:', () {
    late TestDevice mac, thief, phone;
    late Batch mine;

    setUp(() async {
      mac = device()..spend('Tea');
      await mac.sync();
      thief = device();
      await thief.sync();
      phone = device();
      mine = mac.ledger.changes.log().firstWhere((b) => b.label == 'Added Tea');
    });

    /// What the thief says that the Mac did.
    Batch forged({String? device}) {
      device ??= mac.ledger.changes.device;
      final time = '${DateTime.now().millisecondsSinceEpoch}'.padLeft(15, '0');
      return Batch.fromJson({
        ...mine.toJson(),
        'id': IdMaker().next(),
        'device': device,
        'stamp': '$time-000000-$device',
        'seq': 500,
        'changes': [
          {
            'kind': 'entry',
            'id': IdMaker().next(),
            'patch': {...mine.changes.single.patch, 'payee': 'Not from the Mac'},
          },
        ],
      });
    }

    Map<String, Object?> partOf(Batch batch, String proof, {int number = 1, String after = ''}) => {
      'part': number,
      'after': after,
      'heads': <String, int>{},
      'batches': [batch.toJson()],
      'proofs': [proof],
    };

    Future<void> expectRefused() async {
      final report = await phone.sync();
      expect(phone.payees, {'Tea'});
      expect(report.damaged.values.single, contains('wasn’t written by the device'));
    }

    test('not another’s name with a signature of one’s own', () async {
      final batch = forged(), identity = thief.device.identity;
      // As good a proof as it can make.
      final own = forged(device: 'a device without a key');
      identity.prove(thief.ledger, [own]);
      await putPart(
        identity,
        identity.newWriter(),
        partOf(batch, Identity.proofOf(thief.ledger, own)),
      );
      await expectRefused();
      // It doesn't sign in another's name either.
      identity.prove(thief.ledger, [batch]);
      expect(() => Identity.proofOf(thief.ledger, batch), throwsStateError);
    });

    test('not another’s signature under something else', () async {
      final identity = thief.device.identity;
      final changed = Batch.fromJson({...mine.toJson(), 'label': 'Something else'});
      await putPart(
        identity,
        identity.newWriter(),
        partOf(changed, Identity.proofOf(thief.ledger, mine)),
      );
      await expectRefused();
    });

    test('not in another’s log, nor under a name that nobody has the key of', () async {
      final identity = thief.device.identity;
      final (last, hash) = thief.device.state.headOf(mac.device.state.writer);
      final part = partOf(
        mine,
        Identity.proofOf(thief.ledger, mine),
        number: last + 1,
        after: hash,
      );
      await putPart(identity, mac.device.state.writer, part);
      await expectRefused();
      await putPart(identity, invented(), {...part, 'part': 1, 'after': ''});
      expect((await phone.sync()).damaged, hasLength(2));
    });

    test('they stay provable when another device sends them on', () async {
      final elsewhere = MemoryStore();
      final next = await startVault(sodium, elsewhere, recovery);
      await phone.sync();
      final moved = TestDevice(elsewhere, next);
      phone.device.join(Welcome(next, ledgerId: null, now: DateTime.now()), movesHere: true);
      await Sync(phone.device, elsewhere, next).run();
      expect((await moved.sync()).isClean, isTrue);
      expect(moved.payees, {'Tea'});
      expect(Identity.proofOf(moved.ledger, mine), Identity.proofOf(mac.ledger, mine));
    });

    test('what was made before sharing is vouched for by the device that brings it', () async {
      final elsewhere = MemoryStore();
      final next = await startVault(sodium, elsewhere, recovery);
      final old = TestDevice(elsewhere, next);
      final ledger = Ledger.open('${old.folder}/ledger.fin', key: 'the key of this file');
      final other = mine.changes.single;
      ledger.changes.commit('Before', [Change(other.kind, IdMaker().next(), other.patch)]);
      final before = ledger.changes.device;
      ledger.close();
      old.device.startSharing(next);
      expect(old.ledger.changes.device, old.device.identity.device);
      expect(old.ledger.changes.device, isNot(before));
      await old.sync();
      final reader = TestDevice(elsewhere, next);
      expect((await reader.sync()).isClean, isTrue);
      expect(reader.ledger.changes.log().singleWhere((b) => b.label == 'Before').device, before);
    });
  });

  group('S4: a bank file whose name holds', () {
    late TestDevice mac, phone;
    late String fileId, name;
    late Uint8List real;
    setUp(() async {
      mac = device();
      phone = device();
      mac.ledger.importStatements([_inventedFile()]);
      await mac.sync();
      await phone.sync();
      fileId = mac.ledger.changes.all('file').single.id;
      name = 'file.${key.id}.${key.nameFor(fileId)}';
      real = mac.ledger.fileBytes(fileId)!;
    });
    Future<({int done, int failed})> send() =>
        SourceFiles(mac.ledger, store, key).send(state: mac.device.state);
    Future<Iterable<Stored>> there() async =>
        (await store.list()).where((file) => file.name == name);

    // A paired device may add a bank file that isn't there yet, and these are sealed properly.
    for (final (what, contents) in [
      ('rubbish', (Uint8List _) => utf8.encode('rubbish')),
      ('as many bytes, but others', (Uint8List real) => Uint8List(real.length)),
    ]) {
      test('$what is put right', () async {
        await store.put(name, key.seal(name, contents(real)));
        expect(await send(), (done: 1, failed: 0));
        expect(await there(), hasLength(1));
        expect(await SourceFiles(phone.ledger, store, key).fetch(fileId), real);
        expect(await send(), (done: 0, failed: 0));
      });
    }

    test('the right bytes from another device is read once, and stays', () async {
      await store.put(name, key.seal(name, real));
      final before = (await store.get((await there()).single.id));
      expect(mac.device.state.rightFiles, isEmpty);
      expect(await send(), (done: 0, failed: 0));
      expect(mac.device.state.rightFiles, {name});
      expect(await store.get((await there()).single.id), before);
    });

    test('something else waits its turn if a lot was read already', () async {
      await store.put(name, key.seal(name, Uint8List(real.length)));
      final source = SourceFiles(mac.ledger, store, key);
      expect(await source.send(state: mac.device.state, readAtOnce: 0), (done: 0, failed: 0));
      expect(await send(), (done: 1, failed: 0));
    });

    test('a phone goes on with the rest if the host got some from elsewhere meanwhile', () async {
      mac.ledger.importStatements([
        for (var i = 0; i < 5; i++)
          StatementFile(
            name: 'More $i',
            bytes: utf8.encode('More $i'),
            format: 'sg.kestrel.account',
            statements: const [],
          ),
      ]);
      await mac.sync();
      await phone.sync();
      final ids = [for (final Item(:id) in mac.ledger.changes.all('file')) id];
      for (final id in ids) {
        phone.ledger.keepFile(id, mac.ledger.fileBytes(id)!);
      }
      // The host has just got the first ones, and refuses them from here.
      final late = _Refusing(store, {
        for (final id in ids.take(2)) 'file.${key.id}.${key.nameFor(id)}',
      });
      // As the app does it: a few at a time, until there were fewer than that.
      var rounds = 0;
      while (true) {
        final sent = await SourceFiles(phone.ledger, late, key).send(most: 2);
        expect(sent.failed, 0);
        if (sent.done < 2) break;
        expect(rounds++, lessThan(ids.length));
      }
      final names = {for (final file in await store.list()) file.name};
      expect(names, containsAll([for (final id in ids) 'file.${key.id}.${key.nameFor(id)}']));
    });

    test('rubbish isn’t touched by a phone, which may not replace it', () async {
      await store.put(name, key.seal(name, utf8.encode('rubbish')));
      await SourceFiles(phone.ledger, store, key).send();
      expect(await SourceFiles(mac.ledger, store, key).send(), (done: 0, failed: 0));
      expect(await there(), hasLength(1));
    });
  });

  group('P1: a bank file that is too large isn’t loaded:', () {
    late TestDevice mac, phone;
    late String fileId, name;
    late Uint8List real;
    late _Sized sized;
    setUp(() async {
      mac = device();
      phone = device();
      mac.ledger.importStatements([_inventedFile()]);
      await mac.sync();
      fileId = mac.ledger.changes.all('file').single.id;
      name = 'file.${key.id}.${key.nameFor(fileId)}';
      real = mac.ledger.fileBytes(fileId)!;
      sized = _Sized(store);
    });
    Future<Uint8List?> fetch() => SourceFiles(phone.ledger, sized, key).fetch(fileId);

    test('more than the ledger says, but a good copy is still used', () async {
      await phone.sync();
      await store.put(name, key.seal(name, Uint8List(real.length + 1)));
      expect(await fetch(), isNull);
      expect(sized.loaded, isEmpty);
      expect(await SourceFiles(phone.ledger, sized, key).fetchAll(), (done: 0, failed: 1));
      expect(sized.loaded, isEmpty);
      await store.put(name, key.seal(name, real));
      expect(await fetch(), real);
      expect(sized.loaded, hasLength(1));
    });

    // Another device can have written anything there.
    for (final said in [null, -1, 'large']) {
      test('more than anyone can send, if the ledger says $said', () async {
        mac.ledger.changes.commit('Changed', [
          Change('file', fileId, {'size': said}),
        ]);
        await mac.sync();
        await phone.sync();
        await store.put(name, key.seal(name, real));
        final id = (await store.list()).singleWhere((file) => file.name == name).id;
        sized.sizes[id] = sealedFileLimit + 1;
        expect(await fetch(), isNull);
        expect(sized.loaded, isEmpty);
        sized.sizes[id] = sealedFileLimit;
        expect(await fetch(), real);
      });
    }

    test('also if the ledger says that it is so large', () async {
      mac.ledger.changes.commit('Changed', [
        Change('file', fileId, const {'size': sealedFileLimit}),
      ]);
      await mac.sync();
      await phone.sync();
      await store.put(name, key.seal(name, real));
      final id = (await store.list()).singleWhere((file) => file.name == name).id;
      sized.sizes[id] = key.sealedSize(sealedFileLimit);
      expect(await fetch(), isNull);
      expect(sized.loaded, isEmpty);
    });
  });

  test('S6: a key file that nothing vouches for doesn’t stop a device for good', () async {
    final mac = device()..spend('Tea');
    await mac.sync();
    // Anyone who can write into the folder, without the key and without reading anything.
    await store.put('key.9.${'a' * 16}', Uint8List(80));
    mac.spend('Bus');
    // The Mac asks the recovery key, see `SettleKey` in `views`.
    await expectLater(mac.sync(), throwsA(isA<NewerKeyException>()));
    expect(await Sync(mac.device, store, key).catchUp(recovery), same(key));
    expect((await mac.sync()).added, isPositive);
    // A phone has none, but the Mac tells it each time which key counts.
    final phone = device();
    await expectLater(phone.sync(), throwsA(isA<NewerKeyException>()));
    await Sync(phone.device, store, key, isKeyCurrent: true).run();
    expect(phone.payees, {'Tea', 'Bus'});
  });

  test(
    'S2: a log whose beginning isn’t there is missing, also if nobody has spoken of it',
    () async {
      final mac = device()..spend('Tea'), phone = device()..spend('One');
      await phone.sync();
      phone.spend('Two');
      await phone.sync();
      store.files.removeWhere((_, file) => file.$1.endsWith('.1-1'));
      expect((await mac.sync()).missing.keys, [phone.device.state.writer]);
    },
  );

  test('S6: a store that lost its newest key file brings no older key back', () async {
    final mac = device()..spend('Tea');
    await mac.sync();
    final next = await Sync(mac.device, store, key).replaceKeys(recovery);
    store.files.removeWhere((_, file) => file.$1.startsWith('key.2.'));
    expect(await Sync(mac.device, store, next).catchUp(recovery), same(next));
  });

  test('S8: a key, a welcome and a part refuse fields they don’t know', () {
    final later = {'format': 2}, identity = device().device.identity, writer = identity.newWriter();
    final keyText = jsonEncode({...jsonDecode(key.text) as Map<String, Object?>, ...later});
    expect(() => VaultKey.parse(sodium, keyText), throwsFormatException);

    final welcome = Welcome(key, ledgerId: null, now: DateTime.now());
    final welcomeText = jsonEncode({...jsonDecode(welcome.text) as Map<String, Object?>, ...later});
    expect(() => Welcome.parse(sodium, welcomeText), throwsFormatException);

    expect(
      () => Part.read(
        sodium,
        writer,
        identity.signPart(
          writer,
          jsonEncode({
            'part': 1,
            'after': '',
            'heads': <String, int>{},
            'batches': <Object?>[],
            'proofs': <Object?>[],
            ...later,
          }),
        ),
      ),
      throwsFormatException,
    );

    // A batch, which is the one of the four that already does this.
    expect(
      () => Batch.fromJson({...later, 'id': 'a', 'stamp': 'b', 'device': 'c', 'seq': 1}),
      throwsA(isA<NewerVersionException>()),
    );
  });
}

StatementFile _inventedFile() => StatementFile(
  name: 'kestrel-march',
  bytes: utf8.encode('An invented file called kestrel-march'),
  format: 'sg.kestrel.account',
  statements: [
    Statement(
      account: BankAccount(bank: 'Kestrel', number: '700001234', ledgerAccount: 'Assets:Kestrel'),
      currency: 'SGD',
      rows: [
        StatementRow(line: 2, day: Day(2026, 3, 5), amount: Decimal.parse('-4.20'), text: 'Row 5'),
      ],
      proof: Proof.noBalance,
    ),
  ],
);

/// Lists files with the [sizes] that a test gives them, and remembers which were [loaded].
class _Sized implements FileStore {
  _Sized(this.store);
  final FileStore store;
  final sizes = <String, int>{};
  final loaded = <String>[];

  @override
  Future<List<Stored>> list() async => [
    for (final Stored(:id, :name, :size) in await store.list()) Stored(id, name, sizes[id] ?? size),
  ];
  @override
  Future<Uint8List> get(String id) {
    loaded.add(id);
    return store.get(id);
  }

  @override
  Future<void> put(String name, Uint8List bytes) => store.put(name, bytes);
  @override
  Future<void> delete(String id) => store.delete(id);
}

/// Gets the files called [names] from somewhere else just before they are sent.
class _Refusing implements FileStore {
  _Refusing(this.store, this.names);
  final FileStore store;
  final Set<String> names;

  @override
  Future<List<Stored>> list() => store.list();
  @override
  Future<Uint8List> get(String id) => store.get(id);
  @override
  Future<void> put(String name, Uint8List bytes) async {
    await store.put(name, bytes);
    if (names.contains(name)) throw const StoreException('This bank file is there already.');
  }

  @override
  Future<void> delete(String id) => store.delete(id);
}
