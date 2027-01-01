import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:test/test.dart';

import 'devices.dart';
import 'memory_store.dart';

void main() {
  late MemoryStore store;
  late RecoveryKey recovery;
  late VaultKey key;
  late TestDevice mac;

  setUpAll(() async => sodium = await SodiumInit.init());
  setUp(() async {
    store = MemoryStore();
    recovery = RecoveryKey.make(sodium);
    key = await startVault(sodium, store, recovery);
    mac = TestDevice(store, key)..spend('Tea');
    await mac.sync();
  });

  Welcome welcome({VaultKey? to, DateTime? now}) => Welcome.parse(
    sodium,
    Welcome(to ?? key, ledgerId: mac.ledger.id, now: now ?? DateTime.now()).text,
  );

  /// A device that has used Pursefolk on its own, as one that shared nothing yet.
  Future<TestDevice> alone() async {
    final shared = MemoryStore();
    final key = await startVault(sodium, shared, RecoveryKey.make(sodium));
    return TestDevice(shared, key)..spend('Its own');
  }

  test('a ledger of its own is never mixed with the shared one', () async {
    final other = await alone(), before = other.contents, own = other.device.vault;
    expect(() => other.device.join(welcome()), throwsA(isA<OtherLedgerException>()));
    expect((other.device.vault, other.contents), (own, before));

    // Not even if the app goes on in spite of that.
    final files = store.files.length;
    await expectLater(Sync(other.device, store, key).run(), throwsA(isA<NotJoinedException>()));
    expect((store.files.length, other.contents), (files, before));
  });

  test('a ledger of its own stays out if the shared one is still empty', () async {
    final other = await alone();
    expect(
      () => other.device.join(Welcome(key, ledgerId: null, now: DateTime.now())),
      throwsA(isA<OtherLedgerException>()),
    );
  });

  group('a ledger that moves to an empty device', () {
    late MemoryStore fresh;
    late VaultKey freshKey;
    setUp(() async {
      fresh = MemoryStore();
      freshKey = await startVault(sodium, fresh, RecoveryKey.make(sodium));
    });
    Welcome waiting() => Welcome(freshKey, ledgerId: null, now: DateTime.now());

    test('has everything that all devices ever wrote, and takes the others in', () async {
      final phone = TestDevice(store, key), other = TestDevice(store, key);
      await syncAll([mac, phone, other]);
      phone.spend('Phone');
      other.spend('Other');
      await syncAll([mac, phone, other]);
      other.spend('Never synced');

      phone.device.join(waiting(), movesHere: true);
      final moved = TestDevice(fresh, freshKey);
      expect((await Sync(phone.device, fresh, freshKey).run()).isClean, isTrue);
      await moved.sync();
      expect(moved.contents, mac.contents);
      expect(moved.ledger.id, mac.ledger.id);

      final welcome = Welcome(freshKey, ledgerId: moved.ledger.id, now: DateTime.now());
      other.device.join(welcome);
      for (var i = 0; i < 3; i++) {
        await Sync(other.device, fresh, freshKey).run();
        await moved.sync();
        await Sync(phone.device, fresh, freshKey).run();
      }
      expect(moved.payees, {'Tea', 'Phone', 'Other', 'Never synced'});
      expect(phone.contents, moved.contents);
      expect(other.contents, moved.contents);
    });

    test('gets there whole, wherever it is cut off', () async {
      final phone = TestDevice(store, key);
      await phone.sync();
      phone.device.join(waiting(), movesHere: true);
      final moved = TestDevice(fresh, freshKey);
      // Each time it gets one step further, on both sides, and both apps start again.
      for (var stopAt = 1, wasCut = true; wasCut; stopAt++) {
        wasCut = false;
        for (final (device, isMoved) in [(phone, false), (moved, true)]) {
          var steps = 0;
          try {
            await Sync(
              device.device,
              fresh,
              freshKey,
              onStep: (_) => ++steps == stopAt ? throw const _Cut() : null,
            ).run();
          } on _Cut {
            wasCut = true;
          }
          device.close();
          if (isMoved) expect(moved.payees, anyOf(isEmpty, {'Tea'}));
        }
      }
      expect(moved.contents, mac.contents);
    });
  });

  test('a device can pair again, also before it has received anything', () async {
    final phone = TestDevice(store, key)..spend('Bus');
    final writer = phone.device.state.writer;
    phone.device.join(welcome());
    expect(phone.device.state.writer, isNot(writer));
    await syncAll([mac, phone]);
    expectSame([mac, phone]);
  });

  test('a device that forgot where it belongs can pair again if it has the same ledger', () async {
    final phone = TestDevice(store, key);
    await phone.sync();
    phone.spend('Bus');
    phone.close();
    File(phone.statePath).deleteSync();
    Directory(phone.marks).listSync().forEach((file) => file.deleteSync());
    await expectLater(phone.sync(), throwsA(isA<NotJoinedException>()));
    phone.device.join(welcome());
    await syncAll([mac, phone]);
    expectSame([mac, phone]);
  });

  test('a new key doesn’t make it another ledger', () async {
    final phone = TestDevice(store, key)..spend('Bus');
    await phone.sync();
    mac.key = await Sync(mac.device, store, key).replaceKeys(recovery);
    phone.key = mac.key;
    phone.device.join(welcome(to: mac.key));
    await syncAll([mac, phone]);
    expectSame([mac, phone]);
  });

  test('devices whose clocks are more than a day apart don’t meet', () {
    final phone = TestDevice(store, key), now = DateTime.now();
    for (final days in [-2, 2]) {
      expect(
        () => phone.device.join(welcome(now: now.add(Duration(days: days)))),
        throwsA(isA<ClocksDifferException>().having((e) => e.until, 'until', isNull)),
      );
    }
    phone.device.join(welcome(now: now.add(const Duration(hours: 23))));
  });

  test('nor does one that made changes while its clock was far ahead', () {
    final phone = TestDevice(store, key)..spend('Bus');
    final later = DateTime.now().subtract(const Duration(days: 3));
    expect(
      () => phone.device.join(welcome(now: later), now: later),
      throwsA(
        isA<ClocksDifferException>().having(
          (e) => e.until!.isAfter(later.add(const Duration(days: 1))),
          'until is still to come',
          isTrue,
        ),
      ),
    );
  });

  test('a welcome that is damaged, or from another version, is refused', () {
    final text = welcome().text;
    expect(() => Welcome.parse(sodium, '{}'), throwsFormatException);
    expect(() => Welcome.parse(sodium, text.substring(1)), throwsFormatException);
    final inside = jsonDecode(text) as Map<String, Object?>;
    final short = jsonDecode(inside['key']! as String) as Map<String, Object?>;
    inside['key'] = jsonEncode(short..['key'] = base64Encode([1, 2, 3]));
    expect(() => Welcome.parse(sodium, jsonEncode(inside)), throwsFormatException);
  });

  test('a damaged mark only makes it go on under a new name', () async {
    final phone = TestDevice(store, key)..spend('Bus');
    await phone.sync();
    final name = phone.ledger.changes.device;
    phone.close();
    File('${phone.marks}/device.json').writeAsStringSync('{"dev');
    expect(phone.ledger.changes.device, isNot(name));
    phone.spend('Rice');
    await syncAll([mac, phone]);
    expectSame([mac, phone]);
  });

  test('a ledger that takes the place of the shared one doesn’t belong to it', () async {
    mac.close();
    expect(mac.device.vault, key.vault);
    mac.close();

    final other = await alone();
    other.close();
    File('${other.folder}/ledger.fin').copySync('${mac.folder}/ledger.fin');
    expect(mac.device.vault, isNull);
    await expectLater(mac.sync(), throwsA(isA<NotJoinedException>()));
    expect(mac.payees, {'Its own'});
  });

  test('a recovery key can follow from another secret', () {
    final one = RecoveryKey.of(sodium, 'secret one');
    expect(one.text, RecoveryKey.of(sodium, 'secret one').text);
    expect(one.text, isNot(RecoveryKey.of(sodium, 'secret two').text));
    expect(RecoveryKey.parse(one.text).text, one.text);
    // Never change how it is made: what is shared couldn't be opened any more.
    expect(one.text, 'a0b6-bfea-cfb5-d1d1-01fb-ebd7-be3e-fb3e-4134');
  });

  test('a device doesn’t sync twice at once', () async {
    final first = mac.sync();
    await expectLater(mac.sync(), throwsStateError);
    expect((await first).isClean, isTrue);
    expect((await mac.sync()).isClean, isTrue);
  });

  test('the ledger only keeps the bytes of a file that it knows', () {
    final bytes = utf8.encode('A file nobody imported');
    expect(mac.ledger.keepFile('0' * 64, bytes), isFalse);
    expect(mac.ledger.fileBytes('0' * 64), isNull);
    final id = '${sha256.convert(bytes)}';
    expect(mac.ledger.keepFile(id, bytes), isFalse);
    expect(mac.ledger.fileBytes(id), isNull);
  });

  group('a folder', () {
    late Directory dir;
    late FolderStore folder;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('folder');
      folder = FolderStore('${dir.path}/vault');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('is a store that two devices can share', () async {
      final key = await startVault(sodium, folder, recovery);
      final a = TestDevice(folder, key, mergeAt: 4), b = TestDevice(folder, key);
      for (var i = 0; i < 5; i++) {
        a.spend('Shop $i');
        await a.sync();
      }
      b.spend('Bus');
      await syncAll([a, b]);
      expectSame([a, b]);
      final left = [for (final file in await folder.list()) file.name];
      expect(left.where((name) => name.contains(a.device.state.writer)), hasLength(2));
      expect(Directory(folder.folder).listSync(), hasLength(left.length));
    });

    test('says what is missing, and never leaves itself', () async {
      expect(await folder.list(), isEmpty);
      await expectLater(folder.get('3-a'), throwsA(isA<StoreException>()));
      File('${dir.path}/5-out').writeAsStringSync('hello');
      for (final id in ['../5-out', '5-../../5-out', '5-out/../x', '.5-out', '']) {
        await expectLater(folder.get(id), throwsA(isA<StoreException>()), reason: id);
        await expectLater(folder.delete(id), throwsA(isA<StoreException>()), reason: id);
      }
      await expectLater(folder.put('../out', utf8.encode('x')), throwsA(isA<StoreException>()));
      expect(File('${dir.path}/5-out').readAsStringSync(), 'hello');
    });
  });
}

class _Cut implements Exception {
  const _Cut();
}
