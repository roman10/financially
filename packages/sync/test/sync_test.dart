import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/src/log_file.dart';
import 'package:sync/sync.dart';
import 'package:test/test.dart';

import 'devices.dart';
import 'faulty_store.dart';
import 'memory_store.dart';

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
  List<MapEntry<String, (String, Uint8List)>> logs() => [
    for (final file in store.files.entries)
      if (file.value.$1.startsWith('parts.')) file,
  ];

  group('merging', () {
    test('two devices that were offline keep both entries', () async {
      final mac = device(), phone = device();
      mac.spend('Tea');
      phone.spend('Bus');
      await syncAll([mac, phone]);
      expect(mac.payees, {'Tea', 'Bus'});
      expectSame([mac, phone]);
    });

    test('three devices edit one entry, and the latest edit of a field wins', () async {
      final a = device(), b = device(), c = device(), devices = [a, b, c];
      final id = a.spend('Tea');
      await syncAll(devices);
      a.edit(id, payee: 'Tea house');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      b.edit(id, payee: 'Tea shop');
      c.edit(id, narration: 'With a friend');
      await syncAll(devices);
      expectSame(devices);
      final entry = a.ledger.entry(id)! as Transaction;
      expect((entry.payee, entry.narration), ('Tea shop', 'With a friend'));
      // The edit that lost is still in the history.
      expect(
        a.ledger.changes.history('entry', id).expand((b) => b.changes).map((c) => c.patch['payee']),
        contains('Tea house'),
      );
    });

    test('a new device gets everything from the store and the recovery key alone', () async {
      final mac = device();
      for (var i = 0; i < 70; i++) {
        mac.spend('Shop $i');
        await mac.sync();
      }
      await mac.sync();
      expect(logs().length, 2 + 70 % 32);
      final found = await findKey(sodium, store, RecoveryKey.parse(recovery.text));
      final phone = TestDevice(store, found!);
      expect((await phone.sync()).isClean, isTrue);
      expectSame([mac, phone]);
    });

    test('a group too large to open stays as it is, and is still read', () async {
      // A device opens its own files to merge them and to send them on, so one that grew past what
      // any device may open would cost this device every sync it had left. This is
      // S13 of the security review of sync.
      final mac = TestDevice(store, key, mergeAt: 4, mergeLimit: 100);
      for (var i = 0; i < 8; i++) {
        mac.spend('Shop $i');
        await mac.sync();
      }
      await mac.sync();
      // Both groups of four were left alone, so every part is still its own file.
      expect(logs().length, 8);
      final phone = device();
      expect((await phone.sync()).isClean, isTrue);
      expectSame([mac, phone]);
    });

    test('a device that is far behind reads on from the middle of a merged file', () async {
      final mac = device(), phone = device();
      for (var i = 0; i < 40; i++) {
        mac.spend('Shop $i');
        await mac.sync();
        if (i == 9) await phone.sync();
      }
      final report = await phone.sync();
      expect((report.received, report.isClean), (30, true));
      expectSame([mac, phone]);
    });
  });

  group('a store that misbehaves', () {
    for (var seed = 0; seed < 40; seed++) {
      test('all devices end with the same, seed $seed', () async {
        final random = Random(seed);
        final stores = [for (var i = 0; i < 3; i++) FaultyStore(store, random)];
        final devices = [for (final store in stores) TestDevice(store, key, mergeAt: 4)];
        final ids = <String>[];
        var stops = 0;
        for (var i = 0; i < 120; i++) {
          final device = devices[random.nextInt(3)];
          switch (random.nextInt(4)) {
            case 0:
              ids.add(device.spend('Shop $i'));
            case 1 when ids.isNotEmpty:
              final id = ids[random.nextInt(ids.length)];
              if (device.ledger.entry(id) != null) device.edit(id, payee: 'Changed $i');
            default:
              var left = random.nextInt(12);
              try {
                await device.sync(
                  onStep: (_) => left-- == 0 && random.nextBool() ? throw _Stopped() : null,
                );
              } on StoreException {
                // The listing failed.
              } on _Stopped {
                stops++;
                device.close();
              }
          }
        }
        for (final store in stores) {
          store.isFaulty = false;
        }
        await syncAll(devices);
        expectSame(devices);
        for (final device in devices) {
          expect({for (final e in device.ledger.entries) e.id}, containsAll(ids));
          final before = device.contents;
          device.ledger.changes.rebuild();
          expect(device.contents, before);
        }
        final fresh = TestDevice(store, key);
        await fresh.sync();
        expectSame([devices.first, fresh]);
        expect(stops + stores.expand((s) => s.faults.values).fold(0, (a, b) => a + b), isPositive);
      });
    }

    test('stopping between any two steps loses nothing and repeats nothing', () async {
      final steps = <String>{};
      for (var stopAt = 0; ; stopAt++) {
        final shared = MemoryStore();
        final key = await startVault(sodium, shared, recovery);
        final mac = TestDevice(shared, key, mergeAt: 4), phone = TestDevice(shared, key);
        // One short of a merge, so that the sync that is stopped also merges and deletes.
        for (var i = 0; i < 3; i++) {
          mac.spend('Shop $i');
          await mac.sync();
        }
        phone.spend('Bus');
        await phone.sync();
        mac.spend('Last');
        var step = 0, stopped = false;
        for (var i = 0; i < 2 && !stopped; i++) {
          try {
            await mac.sync(
              onStep: (name) {
                steps.add(name);
                if (step++ == stopAt) throw _Stopped();
              },
            );
          } on _Stopped {
            stopped = true;
            mac.close();
          }
        }
        await syncAll([mac, phone]);
        expectSame([mac, phone]);
        // Besides these there is what the app opened by itself.
        expect(mac.ledger.changes.log().where((b) => b.actor == Actor.person), hasLength(5));
        expect(shared.files.values.where((f) => f.$1.startsWith('parts.')), hasLength(2));
        if (!stopped) break;
      }
      expect(steps, {
        'batches received, not noted',
        'file read',
        'settled',
        'new files saved, not sent',
        'mark saved',
        'file sent',
        'old file deleted',
      });
    });
  });

  group('noticed', () {
    late TestDevice mac, phone;
    setUp(() async {
      mac = device();
      phone = device();
      for (final text in ['Tea', 'Bus', 'Book']) {
        mac.spend(text);
        await mac.sync();
      }
    });

    test('a changed byte anywhere, and it is put right by the device that wrote it', () async {
      final MapEntry(key: id, value: (name, bytes)) = logs()[1];
      for (final at in [0, 1, 30, bytes.length - 1]) {
        final changed = Uint8List.fromList(bytes)..[at] ^= 1;
        store.files[id] = (name, changed);
        final report = await phone.sync();
        expect(report.damaged.keys.single, startsWith(name));
        expect(report.missing.values.single, 'read up to 1 of 3');
      }
      expect(phone.payees, {'Tea'});
      store.files[id] = (name, bytes.sublist(0, 40));
      await mac.sync();
      expect((await phone.sync()).missing, isEmpty);
      expect(phone.payees, {'Tea', 'Bus', 'Book'});
    });

    test('two files that swapped their names', () async {
      final [_, second, third] = logs();
      store.files[second.key] = (second.value.$1, third.value.$2);
      store.files[third.key] = (third.value.$1, second.value.$2);
      expect((await phone.sync()).damaged, hasLength(1));
      expect(phone.payees, {'Tea'});
    });

    test('a file made with another key', () async {
      final other = VaultKey.parse(
        sodium,
        jsonEncode({
          ...jsonDecode(key.text) as Map<String, Object?>,
          'key': base64Encode(sodium.randombytes.buf(32)),
        }),
      );
      final stranger = TestDevice(store, other);
      expect((await stranger.sync()).damaged, isNotEmpty);
      expect(stranger.ledger.entries, isEmpty);
    });

    test('a missing file in the middle, and at the end once anyone has read it', () async {
      final [_, second, third] = logs();
      store.files.remove(second.key);
      expect((await phone.sync()).missing.values.single, 'read up to 1 of 3');
      store.files[second.key] = second.value;
      expect((await phone.sync()).isClean, isTrue);
      phone.spend('Rice');
      await phone.sync();

      store.files.remove(third.key);
      expect((await phone.sync()).missing.values.single, 'the store only has up to 2 of 3');
      // A new device has never seen the file, but the phone wrote down that it was there.
      expect((await device().sync()).missing.values.single, 'read up to 2 of 3');
      for (final file in logs()) {
        if (file.value.$1.contains(mac.device.state.writer)) store.files.remove(file.key);
      }
      expect((await device().sync()).missing.values.single, 'read up to 0 of 3');
      await mac.sync();
      expect((await device().sync()).isClean, isTrue);
    });

    test('a part that doesn’t follow the one before', () async {
      final name = LogName(key.id, mac.device.state.writer, 4, 4);
      final Device(:identity, :state) = mac.device;
      final part = Part.make(identity, state.writer, 4, 'something else', {}, [], []);
      await store.put('$name', sealLines(key, name, [part.line]));
      expect((await phone.sync()).damaged.values.single, contains('doesn’t follow'));
    });

    test('a change from a newer app waits, and only what follows it', () async {
      final identity = mac.device.identity, writer = identity.newWriter();
      final name = LogName(key.id, writer, 1, 1);
      final batch = mac.ledger.changes.log().last.toJson()..['mood'] = 'good';
      final line = jsonEncode({
        'part': 1,
        'after': '',
        'heads': <String, int>{},
        'batches': [batch],
        // Nothing says what a newer version signs, so this isn't looked at.
        'proofs': [''],
      });
      await store.put('$name', sealLines(key, name, [identity.signPart(writer, line)]));
      final report = await phone.sync();
      expect(report.refused[writer], isA<NewerVersionException>());
      expect(phone.payees, {'Tea', 'Bus', 'Book'});
    });
  });

  group('keys', () {
    test('a recovery key with a mistake is refused, and another one opens nothing', () async {
      final text = recovery.text;
      final wrong = text.replaceRange(0, 1, text[0] == '0' ? '1' : '0');
      expect(() => RecoveryKey.parse(wrong), throwsFormatException);
      expect(await findKey(sodium, store, RecoveryKey.make(sodium)), isNull);
      expect(() => startVault(sodium, store, RecoveryKey.make(sodium)), throwsStateError);
    });

    test('a removed phone reads and adds nothing more, and the others have everything', () async {
      final mac = device(), phone = device(), tablet = device();
      mac.spend('Tea');
      phone.spend('Bus');
      await syncAll([mac, phone, tablet]);
      tablet.spend('Offline');

      final next = await Sync(mac.device, store, key).replaceKeys(recovery);
      mac
        ..key = next
        ..spend('Secret');
      await mac.sync();

      phone.spend('Thief');
      await expectLater(phone.sync(), throwsA(isA<NewerKeyException>()));
      expect(phone.payees, isNot(contains('Secret')));
      // It could go on with the old key all the same, but nobody reads that.
      final identity = phone.device.identity;
      final batches = phone.ledger.changes.log().take(1).toList();
      final forged = LogName(key.id, identity.newWriter(), 1, 1);
      identity.prove(phone.ledger, batches);
      final part = Part.make(identity, forged.writer, 1, '', {}, batches, [
        Identity.proofOf(phone.ledger, batches.single),
      ]);
      await store.put('$forged', sealLines(key, forged, [part.line]));
      for (final MapEntry(:key, value: (name, bytes)) in store.files.entries) {
        if (name.startsWith('parts.${next.id}')) {
          expect(() => phone.key.open(name, bytes), throwsFormatException, reason: key);
        }
      }

      await expectLater(tablet.sync(), throwsA(isA<NewerKeyException>()));
      tablet.key = await Sync(tablet.device, store, key).catchUp(recovery);
      await syncAll([mac, tablet]);
      expect(mac.payees, {'Tea', 'Bus', 'Offline', 'Secret'});
      final fresh = TestDevice(store, (await findKey(sodium, store, recovery))!);
      await fresh.sync();
      expectSame([mac, tablet, fresh]);
    });

    test('a false newer key stops sync until the recovery key shows that it is false', () async {
      final mac = device()..spend('Tea');
      await store.put('key.7.00000000000000aa', Uint8List(80));
      await expectLater(mac.sync(), throwsA(isA<NewerKeyException>()));
      expect(await Sync(mac.device, store, key).catchUp(recovery), same(key));
      expect((await mac.sync()).added, isPositive);
      expect((await mac.sync()).added, 0);
    });

    test('of two keys made at the same time, every device takes the same one', () async {
      final a = device()..spend('Tea'), b = device()..spend('Bus');
      await syncAll([a, b]);
      final keys = [await replaceKey(store, recovery, key), await replaceKey(store, recovery, key)];
      a.key = keys[0];
      b.key = keys[1];
      for (final device in [a, b]) {
        try {
          await device.sync();
        } on NewerKeyException {
          device.key = await Sync(device.device, store, device.key).catchUp(recovery);
        }
      }
      expect(a.key.id, b.key.id);
      await syncAll([a, b]);
      expectSame([a, b]);
    });
  });

  group('a device put back from a backup', () {
    test('goes on under a new name, and loses nothing', () async {
      final mac = device(), phone = device();
      phone.spend('Tea');
      await phone.sync();
      phone.spend('In the backup, not in the store');
      phone.backUp();
      phone.spend('After the backup');
      await phone.sync();
      await mac.sync();
      final name = phone.ledger.changes.device;

      phone.restore(phone);
      expect(phone.ledger.changes.device, isNot(name));
      phone.spend('After putting it back');
      await syncAll([mac, phone]);
      expectSame([mac, phone]);
      expect(phone.payees, {
        'Tea',
        'In the backup, not in the store',
        'After the backup',
        'After putting it back',
      });
    });

    test('gets everything back if only the ledger itself came from it', () async {
      final mac = device()..spend('Tea'), phone = device();
      await syncAll([mac, phone]);
      final file = File('${phone.folder}/ledger.fin');
      phone.close();
      final backup = file.readAsBytesSync();
      // Nothing of its own since then, so its mark can't tell.
      mac.spend('From the Mac');
      await syncAll([mac, phone]);
      phone.close();
      file.writeAsBytesSync(backup);
      expect(phone.payees, {'Tea'});
      await syncAll([mac, phone]);
      expect(phone.payees, {'Tea', 'From the Mac'});
      expectSame([mac, phone]);
    });

    test('on another device sends what only the backup had', () async {
      final mac = device(), lost = device();
      await syncAll([mac, lost]);
      lost.spend('Never sent');
      lost.backUp();
      final name = lost.ledger.changes.device;
      final phone = device()..restore(lost);
      expect(phone.ledger.changes.device, isNot(name));
      phone.spend('New');
      await syncAll([mac, phone]);
      expect(mac.payees, {'Never sent', 'New'});
      expectSame([mac, phone]);
    });

    test('keeps its name if nothing left it since', () async {
      final phone = device()..spend('Tea');
      await phone.sync();
      phone.backUp();
      final name = phone.ledger.changes.device;
      phone
        ..spend('Never sent')
        ..restore(phone);
      expect(phone.ledger.changes.device, name);
    });

    test('is new after installing again', () async {
      final phone = device()..spend('Tea');
      await phone.sync();
      final again = device();
      expect(again.ledger.changes.device, isNot(phone.ledger.changes.device));
      await again.sync();
      expect(again.payees, {'Tea'});
    });

    test('sends nothing if even its mark was copied', () async {
      final mac = device()..spend('Tea');
      await mac.sync();
      mac.backUp();
      final copy = device()..restore(mac);
      copy.copyFolder(mac.marks, copy.marks);
      mac.spend('Here');
      await mac.sync();
      copy.spend('There');
      final before = store.files.length;
      await expectLater(copy.sync(), throwsA(isA<CopiedDeviceException>()));
      expect(store.files, hasLength(before));

      // Also if the store hides that file, once another device has read it.
      final phone = device()..spend('Bus');
      await phone.sync();
      store.files.remove(logs()[1].key);
      await expectLater(copy.sync(), throwsA(isA<CopiedDeviceException>()));
    });

    test('may lose what it remembers of syncing', () async {
      final mac = device(), phone = device();
      phone.spend('Tea');
      await syncAll([mac, phone]);
      phone.close();
      File('${phone.folder}/sync.sqlite').deleteSync();
      phone.spend('Bus');
      await syncAll([mac, phone]);
      expect(mac.payees, {'Tea', 'Bus'});
      expectSame([mac, phone]);
    });
  });

  group('bank files', () {
    StatementFile file(String name, String bank, List<(int, String)> rows) => StatementFile(
      name: name,
      bytes: utf8.encode('An invented file called $name'),
      format: 'sg.kestrel.account',
      statements: [
        Statement(
          account: BankAccount(bank: bank, number: '700001234', ledgerAccount: 'Assets:$bank'),
          currency: 'SGD',
          rows: [
            for (final (i, (day, amount)) in rows.indexed)
              StatementRow(
                line: i + 2,
                day: Day(2026, 3, day),
                amount: Decimal.parse(amount),
                text: 'Row $day',
              ),
          ],
          proof: Proof.noBalance,
        ),
      ],
    );

    test('settling on every device comes to rest, with the same ledger', () async {
      final a = device(), b = device(), c = device(), devices = [a, b, c];
      a.ledger.importStatements([
        file('one', 'Kestrel', [(3, '-100.00'), (4, '-7.50')]),
      ]);
      b.ledger.importStatements([
        file('two', 'Heron', [(3, '100.00'), (9, '-3.00')]),
      ]);
      c.ledger.importStatements([
        file('one', 'Kestrel', [(3, '-100.00'), (4, '-7.50')]),
      ]);
      expect(await syncAll(devices), lessThan(6));
      expectSame(devices);
      expect(a.ledger.entries.whereType<Transaction>(), hasLength(4));
    });

    test('open on a device that didn’t import them, once they are sent too', () async {
      final mac = device(), phone = device();
      mac.ledger.importStatements([
        file('one', 'Kestrel', [(3, '-7.50')]),
      ]);
      await syncAll([mac, phone]);
      final entry = phone.ledger.entries.whereType<Transaction>().single;
      final evidence = phone.ledger.evidenceFor(entry.id!).single;
      expect((evidence.fileName, evidence.place['line']), ('one', 2));
      // The place is known, but there is nothing to show it on.
      expect(phone.ledger.fileBytes(evidence.fileId), isNull);

      final there = SourceFiles(phone.ledger, store, key);
      expect(await there.fetchAll(), (done: 0, failed: 1));
      expect(await SourceFiles(mac.ledger, store, key).send(), (done: 1, failed: 0));
      expect(await SourceFiles(mac.ledger, store, key).send(), (done: 0, failed: 0));
      final bytes = await there.fetch(evidence.fileId);
      expect(utf8.decode(bytes!), 'An invented file called one');
      expect(phone.ledger.fileBytes(evidence.fileId), bytes);
      expect(await there.fetchAll(), (done: 0, failed: 0));
      // It can send the file itself now, if the store ever loses it.
      store.files.removeWhere((_, file) => file.$1.startsWith('file.'));
      expect(await there.send(), (done: 1, failed: 0));
      expect(store.files.values.where((f) => f.$1.contains(evidence.fileId)), isEmpty);
    });
  });
}

class _Stopped implements Exception {}
