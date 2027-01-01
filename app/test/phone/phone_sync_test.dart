import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:paired_store/paired_store.dart';
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/phone/phone_sync.dart';
import 'package:pursefolk/src/phone/trouble.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:wifi/wifi.dart';

import '../sharing_support.dart';
import '../support.dart';

/// A phone and a Mac, each as the app runs them: ledgers in isolates of their own, real files and
/// real TLS connections. Only Bonjour and the permission are pretended.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final network = PretendedNetwork();
  late Directory root;
  late LedgerLink mac;
  late DesktopSharing sharing;

  /// In front of the names of all that belongs to the Mac, so that there can be a new one.
  var mark = '';

  /// How long the Mac shows codes that is opened next.
  var showsCodes = const Duration(minutes: 5);
  setUpAll(() => HttpOverrides.global = null);

  Future<void> openMac() async {
    mac = await LedgerWorker.open('${root.path}/${mark}mac.fin');
    sharing = sharingOf(
      mac,
      folder: '${root.path}/${mark}sharing',
      secrets: _MacSecrets('${root.path}/${mark}mac-secrets.json'),
      computerName: '${mark}Mac',
      showsCodes: showsCodes,
    );
    await sharing.start();
  }

  Future<void> closeMac() async {
    await closeSharing(sharing);
    await mac.close();
  }

  setUp(() async {
    mark = '';
    showsCodes = const Duration(minutes: 5);
    network.start();
    root = Directory.systemTemp.createTempSync('phone_sync_test');
    addTearDown(() => root.deleteSync(recursive: true));
    await openMac();
    addTearDown(closeMac);
    await mac.change(const Spend('Mac'));
  });

  Future<String> code() async {
    await sharing.showCode();
    expect(sharing.trouble, isNull);
    return sharing.code!;
  }

  Future<_Phone> openPhone([
    String name = 'phone',
    Duration wait = const Duration(milliseconds: 20),
  ]) async {
    final phone = _Phone(root, name, wait);
    await phone.open();
    addTearDown(phone.close);
    return phone;
  }

  Future<_Phone> pairedPhone() async {
    final phone = await openPhone();
    expect(await phone.sync.pair(await code()), isNull);
    await until(() => phone.sync.lastSync != null && !phone.sync.isSyncing);
    return phone;
  }

  Future<bool> macHas(String payee) async => (await mac.ask(const Payees())).contains(payee);

  test('one scan gets the whole ledger, and from then on everything goes by itself', () async {
    final phone = await openPhone();
    expect((phone.sync.hasLedger, phone.sync.isPaired), (false, false));
    expect(await phone.sync.pair(await code()), isNull);
    await until(() => phone.sync.hasLedger);
    expect(await phone.payees, {'Mac'});
    expect((phone.sync.trouble, phone.sync.isAway), (null, false));
    await until(() => sharing.devices!.single.lastSync != null);
    expect(sharing.devices!.single.name, 'phone');

    await phone.link.change(const Spend('Phone'));
    await untilAsync(() => macHas('Phone'));

    await mac.change(const Spend('Later'));
    await untilAsync(() async {
      phone.sync
        ..pause()
        ..resume();
      return (await phone.payees).contains('Later');
    });
  });

  group('a ledger that begins on the phone', () {
    test('is there at once, empty and with nothing wrong, also after a restart', () async {
      final phone = await openPhone();
      expect((phone.sync.canBegin, phone.sync.hasLedger, phone.sync.isOwn), (true, false, false));
      await phone.sync.beginHere();
      for (var i = 0; i < 2; i++) {
        expect((phone.sync.canBegin, phone.sync.hasLedger, phone.sync.isOwn), (false, true, true));
        expect((phone.sync.trouble, phone.sync.isPaired), (null, false));
        await phone.close();
        await phone.open();
      }
      await phone.link.change(const Spend('Alone'));
      await phone.sync.sync();
      await phone.close();
      await phone.open();
      expect((phone.sync.isOwn, phone.sync.trouble), (true, null));
      expect(await phone.payees, {'Alone'});
    });

    test('is still known for one if what was remembered is lost', () async {
      final phone = await openPhone();
      await phone.sync.beginHere();
      await phone.link.change(const Spend('Alone'));
      await phone.close();
      File('${phone.folder}/phone.json').deleteSync();
      await phone.open();
      expect((phone.sync.isOwn, phone.sync.trouble), (true, null));
    });

    test('takes the one of the Mac while it is empty', () async {
      final phone = await openPhone();
      await phone.sync.beginHere();
      expect(await phone.sync.pair(await code()), isNull);
      await until(() => phone.sync.lastSync != null && !phone.sync.isSyncing);
      expect((phone.sync.isOwn, phone.sync.hasLedger), (false, true));
      expect(await phone.payees, {'Mac'});
      await phone.close();
      await phone.open();
      expect((phone.sync.isOwn, phone.sync.isPaired), (false, true));
    });

    test('is never mixed with the one of a Mac', () async {
      final phone = await openPhone();
      await phone.sync.beginHere();
      // Since it was opened, so the phone has to look again.
      await phone.link.change(const Spend('Alone'));
      expect(await phone.sync.pair(await code()), isNotNull);
      expect((phone.sync.isOwn, phone.sync.hasLedger, phone.sync.trouble), (true, true, null));
      expect(await phone.payees, {'Alone'});
      expect(await macHas('Alone'), isFalse);
    });

    test('can’t begin where there is one, or where the phone was removed', () async {
      final phone = await pairedPhone();
      await phone.sync.beginHere();
      expect((phone.sync.isOwn, phone.sync.isPaired), (false, true));
      await sharing.remove(sharing.devices!.single.id);
      await phone.sync.sync();
      expect((phone.sync.canBegin, phone.sync.isOwn), (false, false));
    });
  });

  test('a phone that finds it can’t have the ledger isn’t called paired', () async {
    await pairedPhone();
    final other = await openPhone('other');
    await other.link.change(const Spend('Its own'));
    final trouble = await other.sync.pair(await code());
    expect(trouble?.fix, Fix.newCode);
    await until(() => sharing.notJoined != null);
    expect((sharing.notJoined, sharing.joined), ('other', null));
    expect([for (final device in sharing.devices!) device.name], ['phone']);
    await sharing.showNewCode();
    expect(sharing.notJoined, isNull);
    expect(sharing.code, isNotNull);
  });

  test('an entry made while the Mac is away goes over later, also after a restart', () async {
    final phone = await pairedPhone(), last = phone.sync.lastSync;
    await closeMac();
    await phone.link.change(const Spend('Offline'));
    expect(await phone.payees, {'Mac', 'Offline'});
    await phone.sync.sync();
    expect(phone.sync.isAway, isTrue);
    expect(phone.sync.trouble, isNull, reason: 'Being offline is normal.');

    await phone.close();
    await phone.open();
    expect(phone.sync.lastSync?.millisecondsSinceEpoch, last?.millisecondsSinceEpoch);
    expect(await phone.payees, {'Mac', 'Offline'});

    await openMac();
    await until(() => network.port != null);
    await phone.sync.sync();
    expect((phone.sync.isAway, phone.sync.trouble), (false, null));
    await untilAsync(() => macHas('Offline'));
  });

  test('what was kept of the pairing is damaged, and the phone still opens', () async {
    // P2 of the security review of sync. The phone can be the only other copy of the bank files,
    // which a new Mac gets from it, so an error screen that never goes away costs them.
    // Scanning the code again writes both items afresh.
    final phone = await pairedPhone();
    await phone.close();
    const damaged = {'shared-ledger': 'not json at all', 'pairing': 'nor this'};
    File(phone.secrets).writeAsStringSync(jsonEncode(damaged));
    await phone.open();
    expect(phone.sync.isPaired, isFalse);
    expect(phone.sync.trouble, lostTrouble, reason: 'scanning the code again is the way back');
    expect(await phone.payees, {'Mac'}, reason: 'the ledger is still here');
  });

  test('a phone that was removed keeps its ledger, says so, and comes back with a scan', () async {
    final phone = await pairedPhone();
    await sharing.remove(sharing.devices!.single.id);
    await phone.sync.sync();
    expect(phone.sync.trouble, removedTrouble);
    expect(await phone.payees, {'Mac'});
    await phone.link.change(const Spend('Meanwhile'));

    await phone.close();
    await phone.open();
    expect((phone.sync.trouble, phone.sync.isRemoved), (removedTrouble, true));

    expect(await phone.sync.pair(await code()), isNull);
    await until(() => !phone.sync.isSyncing);
    expect(phone.sync.trouble, isNull);
    await untilAsync(() => macHas('Meanwhile'));
    expect(await phone.payees, {'Mac', 'Meanwhile'});
  });

  group('when a phone is removed,', () {
    late _Phone kept, lost;
    File keptBy(_Phone phone) => File(phone.secrets);
    String sharedBy(File secrets) =>
        (jsonDecode((jsonDecode(secrets.readAsStringSync()) as Map)['shared-ledger'] as String)
                as Map)['key']
            as String;
    String macKey() => sharedBy(File('${root.path}/mac-secrets.json'));
    String idOf(String name) => sharing.devices!.singleWhere((device) => device.name == name).id;

    setUp(() async {
      kept = await pairedPhone();
      lost = await openPhone('lost');
      expect(await lost.sync.pair(await code()), isNull);
      await until(() => lost.sync.lastSync != null && !lost.sync.isSyncing);
      await until(() => sharing.devices!.length == 2);
    });

    test('the others go on with a new key, without a scan, and nothing is lost', () async {
      final old = macKey();
      expect({sharedBy(keptBy(kept)), sharedBy(keptBy(lost))}, {old});
      await sharing.remove(idOf('lost'));
      // Made with the old key, or before the phone heard of the new one.
      await kept.link.change(const Spend('Kept'));
      await until(() => macKey() != old);
      await mac.change(const Spend('Secret'));
      await untilAsync(() async {
        await kept.sync.sync();
        return await macHas('Kept') && (await kept.payees).contains('Secret');
      });
      expect(sharedBy(keptBy(kept)), macKey());
      expect((kept.sync.trouble, sharing.trouble, sharing.keepsOldKey), (null, null, false));
      await lost.sync.sync();
      expect(lost.sync.isRemoved, isTrue);
      expect(sharedBy(keptBy(lost)), old);

      // Both remember it.
      await kept.close();
      await closeMac();
      await openMac();
      await kept.open();
      await kept.link.change(const Spend('After'));
      await untilAsync(() => macHas('After'));
      expect(sharing.keepsOldKey, isFalse);
    });

    test('its claims about others keep the old key only until the person says so', () async {
      // It wrote two parts, and took the first one away again. See S2.
      final sodium = await SodiumInit.init(), key = VaultKey.parse(sodium, macKey());
      final store = FolderStore('${root.path}/sharing/shared'), thief = Ledger.inMemory();
      final device = Device.open(
        thief,
        sodium: sodium,
        statePath: '${root.path}/thief.sqlite',
        markPath: '${root.path}/thief.json',
      )..join(Welcome(key, ledgerId: null, now: DateTime.now()));
      addTearDown(() {
        device.close();
        thief.close();
      });
      final before = {for (final file in await store.list()) file.id};
      await Sync(device, store, key).run();
      thief.enter('Added One', spending('One'));
      await Sync(device, store, key).run();
      final first = (await store.list()).where((file) => !before.contains(file.id)).single;
      thief.enter('Added Two', spending('Two'));
      await Sync(device, store, key).run();
      await store.delete(first.id);

      await sharing.remove(idOf('lost'));
      await until(() => sharing.keepsOldKey);
      expect(macKey(), key.text);
      expect(sharing.trouble, isNotNull);

      // Nor is it forgotten if the app stops.
      await closeMac();
      await openMac();
      await until(() => sharing.keepsOldKey);
      await sharing.replaceKey();
      expect((sharing.keepsOldKey, sharing.trouble), (false, null));
      expect(macKey(), isNot(key.text));
      await kept.link.change(const Spend('Kept'));
      await untilAsync(() => macHas('Kept'));
      expect(kept.sync.trouble, isNull);
    });

    test('a file that only looks like a newer key stops neither side', () async {
      final old = macKey();
      File('${root.path}/sharing/shared/80-key.9.${'a' * 16}').writeAsBytesSync(Uint8List(80));
      await kept.link.change(const Spend('Kept'));
      await untilAsync(() => macHas('Kept'));
      expect((kept.sync.trouble, sharing.trouble, macKey()), (null, null, old));
      await sharing.remove(idOf('lost'));
      await until(() => macKey() != old);
      await kept.link.change(const Spend('Later'));
      await untilAsync(() => macHas('Later'));
      expect(kept.sync.trouble, isNull);
    });
  });

  test('a ledger that was taken away stays, says so, and goes on once it is given again', () async {
    final phone = await pairedPhone(), id = sharing.devices!.single.id;
    await sharing.give(id, {});
    await phone.sync.sync();
    expect((phone.sync.trouble, phone.sync.isAway), (notGivenTrouble, false));
    expect(phone.sync.isPaired, isTrue);
    expect(await phone.payees, {'Mac'});
    await phone.link.change(const Spend('Meanwhile'));

    await sharing.give(id, {'first'});
    await phone.sync.sync();
    expect(phone.sync.trouble, isNull);
    await untilAsync(() => macHas('Meanwhile'));
  });

  test('scanning again when nothing is wrong doesn’t list the phone twice', () async {
    final phone = await pairedPhone();
    expect(await phone.sync.pair(await code()), isNull);
    await until(() => sharing.devices!.length == 1 && !phone.sync.isSyncing);
    await phone.link.change(const Spend('Phone'));
    await untilAsync(() => macHas('Phone'));
  });

  test('a phone installed anew starts from the beginning', () async {
    final phone = await pairedPhone();
    await phone.close();
    // An iPhone keeps the Keychain.
    Directory(phone.folder).deleteSync(recursive: true);
    await phone.open();
    expect((phone.sync.isPaired, phone.sync.hasLedger, phone.sync.trouble), (false, false, null));
    expect(await phone.sync.pair(await code()), isNull);
    await until(() => phone.sync.hasLedger);
    expect(await phone.payees, {'Mac'});
  });

  test('a ledger whose way to the Mac is lost asks for the code again', () async {
    final phone = await pairedPhone();
    await phone.close();
    File(phone.secrets).deleteSync();
    await phone.open();
    expect((phone.sync.hasLedger, phone.sync.trouble), (true, lostTrouble));
    expect(await phone.sync.pair(await code()), isNull);
    expect(phone.sync.trouble, isNull);
  });

  test('a bank file comes from the Mac when it is asked for', () async {
    await mac.change(const _FillDemo());
    final phone = await openPhone();
    // Out of sight, none comes by itself.
    phone.sync.pause();
    expect(await phone.sync.pair(await code()), isNull);
    await until(() => phone.sync.lastSync != null && !phone.sync.isSyncing);
    final ids = await phone.link.ask(const _FileIds());
    Future<FileSource> source(String id) async => (await phone.link.ask(FileQuery(id)))!.source;
    expect(await source(ids.first), isA<NoSource>());
    expect(await phone.sync.fetchFile(ids.first), isNull);
    expect(await source(ids.first), isNot(isA<NoSource>()));
    await closeMac();
    expect((await phone.sync.fetchFile(ids.last))!.text, contains('didn’t answer'));
    expect(await source(ids.first), isNot(isA<NoSource>()));
    await openMac();
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('bank files come by themselves', () {
    setUp(() => mac.change(const _FillDemo()));
    bool hasAll(_Phone phone) =>
        phone.sync.bankFiles!.all > 0 && phone.sync.bankFiles!.missing.isEmpty;

    test('and are there when the Mac isn’t, also after a restart', () async {
      final phone = await pairedPhone();
      await phone.link.change(const Spend('Meanwhile'));
      await untilAsync(() => macHas('Meanwhile'));
      await until(() => hasAll(phone));
      expect(phone.sync.awaitsFiles, isFalse);
      await closeMac();
      await phone.close();
      await phone.open();
      expect(hasAll(phone), isTrue);
      for (final id in await phone.link.ask(const _FileIds())) {
        expect((await phone.link.ask(FileQuery(id)))!.source, isNot(isA<NoSource>()));
      }
      await openMac();
    });

    test('and go on later if the Mac goes away in between', () async {
      final phone = await pairedPhone();
      await until(() => phone.sync.bankFiles!.here > 0);
      await closeMac();
      final before = phone.sync.bankFiles!.here;
      await phone.sync.sync();
      expect(phone.sync.trouble, isNull);
      await openMac();
      await until(() => network.port != null);
      await untilAsync(() async {
        // As every so often in the app, because one that doesn't find the Mac fetches nothing.
        await phone.sync.sync();
        return hasAll(phone);
      });
      expect(before, lessThan(phone.sync.bankFiles!.all), reason: 'It was cut off halfway.');
    });

    test('and go on after the Mac reset a connection that was just made', () async {
      // Long, so that nothing else connects between the first sync and the bank files.
      final phone = await openPhone('phone', const Duration(minutes: 1));
      expect(await phone.sync.pair(await code()), isNull);
      await until(() => phone.sync.isSyncing);
      final reset = _ResetOnce(when: () => !phone.sync.isSyncing);
      HttpOverrides.global = reset;
      addTearDown(() => HttpOverrides.global = null);
      await until(() => reset.isDone);
      await phone.sync.settled;
      expect((phone.sync.trouble, phone.sync.bankFiles!.here), (null, 0));

      await phone.sync.sync();
      await phone.sync.settled;
      expect(hasAll(phone), isTrue, reason: 'The next sync goes on with all of them.');
    });

    test('and one that the Mac doesn’t have isn’t asked for again and again', () async {
      final text = await code();
      final sealed = Directory('${root.path}/sharing/shared');
      final lost = sealed.listSync().firstWhere((f) => f.path.contains('file.')) as File;
      final bytes = lost.readAsBytesSync();
      lost.deleteSync();
      final phone = await openPhone();
      expect(await phone.sync.pair(text), isNull);
      await until(() => phone.sync.bankFiles?.missing.length == 1);
      expect(phone.sync.awaitsFiles, isTrue);
      await untilAsync(() async {
        await phone.sync.sync();
        return !phone.sync.awaitsFiles;
      });
      expect(phone.sync.trouble, isNull);

      // Whoever comes back to the app may have repaired it.
      lost.writeAsBytesSync(bytes);
      phone.sync
        ..pause()
        ..resume();
      await until(() => hasAll(phone));
    });
  });

  group('it says plainly why it can’t pair:', () {
    late _Phone phone;
    setUp(() async => phone = await openPhone());

    Future<void> isRefused(String text, String why, [Fix? fix]) async {
      final trouble = await phone.sync.pair(text);
      expect(trouble?.text, contains(why));
      expect(trouble?.fix, fix);
      expect((phone.sync.isPaired, phone.sync.hasLedger), (false, false));
    }

    test('something else was scanned', () => isRefused('https://example.com', 'isn’t a code'));

    test('the code was used already', () async {
      final text = await code(), other = await openPhone('other');
      expect(await other.sync.pair(text), isNull);
      await isRefused(text, 'too old');
    });

    test('the Mac is asleep or closed', () async {
      final text = await code();
      await closeMac();
      await isRefused(text, 'didn’t answer');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        // An iPhone doesn't say that the person refused it.
        await isRefused(text, 'local network', Fix.settings);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await openMac();
    });

    test('the local network is refused, and it works once that is allowed', () async {
      final text = await code();
      network.access = network.accessWhenAsked = 'denied';
      await isRefused(text, 'may not use your local network', Fix.allow);
      network.access = network.accessWhenAsked = 'blocked';
      await isRefused(text, 'may not use your local network', Fix.settings);
      expect((await phone.sync.allowNetwork())?.fix, Fix.settings);
      network.accessWhenAsked = 'granted';
      expect(await phone.sync.allowNetwork(), isNull);
      expect(await phone.sync.pair(text), isNull);
    });

    test('it has a ledger of its own', () async {
      final text = await code();
      await phone.link.change(const Spend('Mine'));
      final trouble = await phone.sync.pair(text);
      expect(trouble!.text, contains('another ledger'));
      expect(phone.sync.isPaired, isFalse);
      expect(await phone.payees, {'Mine'});
      // The Mac forgets it again.
      await until(() => sharing.devices!.isEmpty);
    });

    test('a clock is wrong', () async {
      final sodium = await SodiumInit.init();
      final store = FolderStore('${root.path}/late');
      final key = await startVault(sodium, store, RecoveryKey.of(sodium, 'late'));
      final late =
          WifiHost(
              names: testNames,
              secrets: TrialSecrets('${root.path}/late.json'),
              hostId: key.vault,
            )
            ..ledgers = {
              key.vault: HostedLedger(
                store: store,
                owners: File('${root.path}/late-owners.json'),
                welcome: () => Welcome(
                  key,
                  ledgerId: 'late',
                  now: DateTime.now().subtract(const Duration(days: 3)),
                ),
              ),
            };
      addTearDown(late.close);
      await isRefused(await late.invite({key.vault}), 'clocks', Fix.newCode);
    });
  });

  group('a new Mac', () {
    /// The old one is gone for good.
    Future<void> openNewMac() async {
      await closeMac();
      mark = 'New ';
      await openMac();
    }

    Future<String> waitingCode() async {
      await sharing.getLedger();
      expect(sharing.trouble, isNull);
      return sharing.code!;
    }

    Future<bool> yes(String? name) async => name == 'New Mac';
    Future<void> arrival() => until(() => !sharing.isAwaiting && !sharing.isPairing);

    test('gets the ledger and every bank file, and then the other phone', () async {
      await mac.change(const _FillDemo());
      final phone = await pairedPhone(), other = await openPhone('other');
      expect(await other.sync.pair(await code()), isNull);
      await until(() => other.sync.lastSync != null && !other.sync.isSyncing);
      await until(() => phone.sync.bankFiles!.missing.isEmpty);
      final everything = await mac.ask(const _Everything());
      await openNewMac();
      await phone.link.change(const Spend('Meanwhile'));
      await other.link.change(const Spend('On the other'));

      expect(await phone.sync.pair(await waitingCode(), mayMove: yes), isNull);
      await arrival();
      expect(await mac.ask(const Payees()), await phone.payees);
      expect(await macHas('Meanwhile'), isTrue);
      expect((await mac.ask(const _Everything())).containsAll(everything), isTrue);
      await until(() => !phone.sync.sendsFiles);
      await untilAsync(() async => await mac.ask(const FilesToComeQuery()) == 0);
      await until(() => sharing.filesToCome == 0);

      // From here on it is a Mac like any other.
      await mac.change(const Spend('On the new Mac'));
      await untilAsync(() async {
        await phone.sync.sync();
        return (await phone.payees).contains('On the new Mac');
      });
      expect(await other.sync.pair(await code()), isNull, reason: 'It has the same ledger.');
      await untilAsync(() => macHas('On the other'));
      await untilAsync(() async {
        await other.sync.sync();
        return (await other.payees).containsAll({'Meanwhile', 'On the new Mac'});
      });
      expect(other.sync.trouble, isNull);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('gets a ledger that began on a phone, with its bank files', () async {
      final phone = await openPhone();
      await phone.sync.beginHere();
      await phone.sync.addingFiles(() => phone.link.change(const _FillDemo()));
      expect(phone.sync.isOwn, isTrue);
      await openNewMac();
      int? files;
      expect(
        await phone.sync.pair(
          await waitingCode(),
          mayMove: (_) async {
            files = phone.sync.bankFiles?.all;
            return true;
          },
        ),
        isNull,
      );
      expect(files, greaterThan(0), reason: 'The question says how many aren’t here.');
      await arrival();
      expect((phone.sync.isOwn, phone.sync.isPaired), (false, true));
      expect(await mac.ask(const Payees()), await phone.payees);
      await until(() => !phone.sync.sendsFiles);
      await untilAsync(() async => await mac.ask(const FilesToComeQuery()) == 0);
      await phone.link.change(const Spend('Afterwards'));
      await untilAsync(() => macHas('Afterwards'));
      await phone.close();
      await phone.open();
      expect((phone.sync.isOwn, phone.sync.trouble), (false, null));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('says so if nothing is in the one that began on a phone', () async {
      final phone = await openPhone();
      await phone.sync.beginHere();
      await openNewMac();
      final trouble = await phone.sync.pair(await waitingCode(), mayMove: yes);
      expect(trouble?.text, contains('there is none on this phone'));
      expect((phone.sync.isOwn, phone.sync.hasLedger), (true, true));
    });

    test('gets nothing if the person says no, and shows another code', () async {
      final phone = await pairedPhone();
      await openNewMac();
      final first = await waitingCode();
      final asked = <String?>[];
      final trouble = await phone.sync.pair(
        first,
        mayMove: (name) async {
          asked.add(name);
          return false;
        },
      );
      expect(trouble, declinedTrouble);
      expect(asked, ['New Mac']);
      await until(() => sharing.code != null && sharing.code != first);
      expect(sharing.isAwaiting, isTrue);
      expect(sharing.devices, isEmpty);
      expect(await mac.ask(const Payees()), isEmpty);
      expect(Directory('${root.path}/New sharing/shared').listSync(), hasLength(1));

      // The old Mac still knows the phone.
      await closeMac();
      mark = '';
      await openMac();
      await phone.link.change(const Spend('Still'));
      await untilAsync(() async {
        await phone.sync.sync();
        return macHas('Still');
      });
    });

    test('waits on after a restart of both, and takes nothing else', () async {
      final phone = await pairedPhone();
      await openNewMac();
      await sharing.getLedger();
      await closeMac();
      await openMac();
      expect(sharing.isAwaiting, isTrue);
      await expectLater(mac.change(const Spend('Mixed')), throwsA(isA<LedgerTrouble>()));
      await until(() => sharing.code != null);

      // The phone is let in, and its app stops before anything went over.
      network.port = null;
      final text = sharing.code!;
      phone.sync.pause();
      expect(await phone.sync.pair(text, mayMove: yes), isNull);
      await phone.close();
      await closeMac();
      await openMac();
      await phone.open();
      await untilAsync(() async {
        await phone.sync.sync();
        return !sharing.isAwaiting;
      });
      expect(await mac.ask(const Payees()), {'Mac'});
      await mac.change(const Spend('Now it can'));
    });

    test('takes nothing before all of it is there', () async {
      final phone = await pairedPhone();
      await openNewMac();
      final text = await waitingCode();
      // The person takes the phone along in the middle of it.
      final sealed = Directory('${root.path}/New sharing/shared');
      Set<String> files() => {for (final file in sealed.listSync()) file.path};
      final before = files();
      phone.sync.pause();
      expect(await phone.sync.pair(text, mayMove: yes), isNull);
      // Not with Directory.watch: macOS has only so many watches for all apps together, and says
      // nothing if there are none left.
      await until(() => files().difference(before).isNotEmpty);
      expect(await mac.ask(const Payees()), anyOf(isEmpty, {'Mac'}));
      await untilAsync(() async {
        await phone.sync.sync();
        return !sharing.isAwaiting;
      });
      expect(await mac.ask(const Payees()), {'Mac'});
    });

    test('can stop waiting, is a Mac of its own then, and can begin again', () async {
      final phone = await pairedPhone();
      await openNewMac();
      await sharing.getLedger();
      await sharing.stopAwaiting();
      expect((sharing.isAwaiting, sharing.code, sharing.trouble), (false, null, null));
      expect(network.port, isNull);
      expect(Directory('${root.path}/New sharing/shared').existsSync(), isFalse);

      expect(await phone.sync.pair(await waitingCode(), mayMove: yes), isNull);
      await arrival();
      expect(await macHas('Mac'), isTrue);
      await closeMac();

      mark = 'Third ';
      await openMac();
      await sharing.getLedger();
      await sharing.stopAwaiting();
      await mac.change(const Spend('Its own'));
      await closeMac();
      await openMac();
      expect(sharing.isAwaiting, isFalse);
      await until(() => sharing.devices?.isEmpty ?? false);
      expect(await phone.sync.pair(await code(), mayMove: yes), isNotNull);
      expect(await phone.payees, {'Mac'}, reason: 'Two ledgers are never mixed.');
      expect(await mac.ask(const Payees()), {'Its own'});
    });

    test('S10: waits on without a code once they ran out, and shows one when asked', () async {
      final phone = await pairedPhone();
      showsCodes = const Duration(milliseconds: 600);
      await openNewMac();
      final first = await waitingCode();
      await until(() => sharing.hasCodeRunOut);
      expect((sharing.code, sharing.isAwaiting), (null, true));
      expect(await phone.sync.pair(first, mayMove: yes), oldCodeTrouble);
      // As when somebody comes back to the app. That is no wish for a code.
      await sharing.refresh();
      expect((sharing.code, sharing.hasCodeRunOut), (null, true));
      await expectLater(mac.change(const Spend('Mixed')), throwsA(isA<LedgerTrouble>()));

      await sharing.showNewCode();
      expect(sharing.trouble, isNull);
      expect((sharing.hasCodeRunOut, sharing.isAwaiting), (false, true));
      // The person takes longer to answer than codes are shown.
      expect(
        await phone.sync.pair(
          sharing.code!,
          mayMove: (_) async {
            await until(() => sharing.hasCodeRunOut);
            return true;
          },
        ),
        isNull,
      );
      await arrival();
      expect(await mac.ask(const Payees()), {'Mac'});
      expect(sharing.hasCodeRunOut, isFalse);
    });

    test('S10: a phone that goes away again doesn’t give codes more time', () async {
      final phone = await pairedPhone();
      showsCodes = const Duration(seconds: 1);
      await openNewMac();
      final trouble = await phone.sync.pair(
        await waitingCode(),
        mayMove: (_) async {
          await until(() => sharing.hasCodeRunOut);
          return false;
        },
      );
      expect(trouble, declinedTrouble);
      await until(() => sharing.devices!.isEmpty);
      await sharing.refresh();
      expect((sharing.code, sharing.hasCodeRunOut, sharing.isAwaiting), (null, true, true));
    });

    test('doesn’t remove the phone that it waits for', () async {
      final phone = await pairedPhone();
      await openNewMac();
      final text = await waitingCode();
      phone.sync.pause();
      expect(
        await phone.sync.pair(
          text,
          mayMove: (_) async {
            await until(() => sharing.devices!.isNotEmpty);
            await sharing.remove(sharing.devices!.single.id);
            return true;
          },
        ),
        isNull,
      );
      expect(sharing.devices, hasLength(1));
      await untilAsync(() async {
        await phone.sync.sync();
        return !sharing.isAwaiting;
      });
      expect(await mac.ask(const Payees()), {'Mac'});
    });

    test('stays locked while something is wrong, and shows a code again after it', () async {
      await openNewMac();
      _MacSecrets.isLocked = true;
      addTearDown(() => _MacSecrets.isLocked = false);
      await sharing.getLedger();
      expect(sharing.trouble, isNotNull);
      expect((sharing.isAwaiting, sharing.code), (true, null));
      await sharing.getLedger();
      expect(sharing.isAwaiting, isTrue);
      await expectLater(mac.change(const Spend('Mixed')), throwsA(isA<LedgerTrouble>()));
      _MacSecrets.isLocked = false;
      await sharing.refresh();
      expect(sharing.trouble, isNull);
      expect(sharing.code, isNotNull);
    });

    test('that has a ledger doesn’t wait for another', () async {
      await sharing.getLedger();
      expect(sharing.trouble, contains('already'));
      expect((sharing.isAwaiting, sharing.code), (false, null));
      await mac.change(const Spend('Goes on'));
    });

    test('says so to a phone that has no ledger either', () async {
      await openNewMac();
      final phone = await openPhone();
      final trouble = await phone.sync.pair(await waitingCode(), mayMove: yes);
      expect(trouble!.text, contains('there is none on this phone'));
      await until(() => sharing.devices!.isEmpty && sharing.code != null);
    });

    test('hears how many bank files nobody has any more', () async {
      await mac.change(const _FillDemo());
      final phone = await openPhone();
      // Out of sight, none comes by itself.
      phone.sync.pause();
      expect(await phone.sync.pair(await code()), isNull);
      await until(() => phone.sync.lastSync != null && !phone.sync.isSyncing);
      await until(() => phone.sync.bankFiles != null);
      final (:here, :all, missing: _) = phone.sync.bankFiles!;
      expect(here, lessThan(all));
      await openNewMac();
      expect(await phone.sync.pair(await waitingCode(), mayMove: yes), isNull);
      phone.sync.resume();
      await arrival();
      await until(() => !phone.sync.sendsFiles && sharing.filesToCome == all - here);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  test('no words ever ask for a recovery key', () {
    final errors = [
      const FormatException(),
      const LanPairingExpired(),
      const LanAccessRevoked(),
      const LanNoWifi(),
      const LanPermissionDenied(blocked: false),
      const LanPermissionDenied(blocked: true),
      const LanIdentityMismatch(),
      const LanHostUnavailable(),
      const LanProtocolError(500),
      StateError('a mistake'),
    ];
    for (final error in errors) {
      for (final isPairing in [true, false]) {
        final text = wordsFor(error, isPairing: isPairing).text;
        expect(text, endsWith('.'));
        expect(text.toLowerCase(), isNot(anyOf(contains('recovery'), contains('exception'))));
      }
    }
  });
}

/// A Keychain that can refuse what lets phones connect.
class _MacSecrets extends TrialSecrets {
  _MacSecrets(super.path);
  static bool isLocked = false;

  @override
  Future<String?> read(String name) => isLocked && name.startsWith('sync.lan.')
      ? throw const LedgerTrouble('Unlock the Keychain.')
      : super.read(name);
}

/// Fails to connect once, as `dart:io` does if the other side resets a connection before this one has
/// heard that it was made: with an [OSError], which is no [IOException].
class _ResetOnce extends HttpOverrides {
  _ResetOnce({required this.when});
  final bool Function() when;
  bool isDone = false;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    if (isDone || !when()) return client;
    return client
      ..connectionFactory = (_, _, _) async {
        isDone = true;
        throw const OSError('Connection reset by peer', 104);
      };
  }
}

class _Phone {
  _Phone(this.root, this.name, this.wait);
  final Directory root;
  final String name;

  /// See [PhoneSync.wait].
  final Duration wait;
  late LedgerLink link;
  late PhoneSync sync;
  bool _isOpen = false;

  String get folder => '${root.path}/$name';
  String get secrets => '${root.path}/$name-secrets.json';
  Future<Set<String?>> get payees => link.ask(const Payees());

  Future<void> open() async {
    Directory('$folder/unsaved').createSync(recursive: true);
    link = await LedgerWorker.open('$folder/ledger.fin');
    sync = PhoneSync(
      link,
      names: testNames,
      files: JoinedFiles(folder: folder, unsaved: '$folder/unsaved'),
      secrets: TrialSecrets(secrets),
      deviceName: () async => name,
      wait: wait,
    );
    await sync.start();
    _isOpen = true;
  }

  Future<void> close() async {
    if (!_isOpen) return;
    _isOpen = false;
    await sync.close();
    await link.close();
  }
}

class _FillDemo extends LedgerChange<void> {
  const _FillDemo();
  @override
  void make(LedgerNow now, void Function(Object) tell) => Demo().fill(now.ledger);
}

class _FileIds extends LedgerQuery<List<String>> {
  const _FileIds();
  @override
  List<String> answer(LedgerNow now) => [
    for (final item in now.ledger.changes.all('file')) item.id,
  ];
}

/// The ids of all that was ever saved.
class _Everything extends LedgerQuery<Set<String>> {
  const _Everything();
  @override
  Set<String> answer(LedgerNow now) => {for (final batch in now.ledger.changes.log()) batch.id};
}
