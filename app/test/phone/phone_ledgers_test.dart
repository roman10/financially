import 'dart:async';
import 'dart:io';

import 'package:paired_store/paired_store.dart' show LanPairing;
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/phone/phone_ledgers.dart';
import 'package:pursefolk/src/phone/phone_start.dart';
import 'package:pursefolk/src/phone/phone_sync.dart';
import 'package:pursefolk/src/phone/trouble.dart';
import 'package:pursefolk/src/review/answers.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart' show VaultKey, Welcome, Welcomes;

import '../sharing_support.dart';
import '../support.dart';
import 'several_mac.dart';

/// A phone with several ledgers, and Macs that give them to it. Real isolates, files and TLS
/// connections, without the screens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final network = PretendedNetwork();
  late Directory root;
  late SeveralMac mac;
  late _Phone phone;
  setUpAll(() => HttpOverrides.global = null);
  setUp(() async {
    network.start();
    root = Directory.systemTemp.createTempSync('phone_ledgers_test');
    mac = SeveralMac('${root.path}/mac');
    await mac.fill({'Family': 'Owl', 'Acme': 'Heron'});
    await mac.start('Family');
    phone = _Phone('${root.path}/phone');
    await phone.start();
  });
  tearDown(() async {
    await phone.quit();
    await mac.quit();
    root.deleteSync(recursive: true);
  });

  /// Once the phone has all of what it was given.
  Future<void> settled() => until(
    () =>
        phone.ledgers.ledgers.isNotEmpty &&
        phone.ledgers.ledgers.every((l) => phone.ledgers.stateOf(l).lastSync != null),
  );

  Future<void> pairBoth() async {
    expect(await phone.scan(await mac.code({'Family', 'Acme'})), isNull);
    await until(() => phone.ledgers.isMany);
    await settled();
  }

  test('one scan brings all of them, each with its own', () async {
    expect((phone.ledgers.isMany, phone.ledgers.open!.sync.hasLedger), (false, false));
    await pairBoth();
    expect(phone.names, ['Family', 'Acme']);
    expect(phone.ledgers.ledgers.last.kind, LedgerKind.company);
    expect(phone.ledgers.current!.name, 'Family', reason: 'The one that is open on the Mac.');
    expect(await phone.payees('Family'), {'Owl'});
    expect(await phone.payees('Acme'), {'Heron'});
    await until(() => mac.sharing.devices!.length == 1);

    await phone.quit();
    await phone.start();
    expect(phone.names, ['Family', 'Acme']);
    expect(await phone.payees('Acme'), {'Heron'});
  });

  test(
    'one that began here stays beside those of the Mac, with a name, until it is removed',
    () async {
      await phone.ledgers.open!.sync.beginHere();
      await phone.ledgers.open!.model.make(const Spend('Alone'));
      expect(await phone.scan(await mac.code({'Family'})), isNull);
      await until(() => phone.ledgers.isMany);
      expect(phone.names, unorderedEquals(['My ledger', 'Family']));
      await until(() => phone.ledgers.current!.name == 'Family');
      await until(() => phone.ledgers.open!.sync.lastSync != null);
      final own = phone.ledgers.ledgers.firstWhere((ledger) => ledger.name == 'My ledger');
      expect(phone.ledgers.stateOf(own).isOwn, isTrue);
      expect(await phone.payees('My ledger'), {'Alone'});
      expect(await phone.payees('Family'), {'Owl'});

      await phone.quit();
      await phone.start();
      expect(phone.ledgers.stateOf(own), (lastSync: null, hasTrouble: false, isOwn: true));
      expect(await phone.payees('My ledger'), {'Alone'});
      expect(await mac.payees, {'Owl'});
      await phone.ledgers.remove(own.id);
      expect(phone.names, ['Family']);
    },
  );

  test('one that began here says so when it can’t be opened any more', () async {
    await phone.ledgers.open!.sync.beginHere();
    await phone.ledgers.open!.model.make(const Spend('Alone'));
    await phone.quit();
    phone.keys.remove(NamedLedger.first);
    await phone.start();
    final open = phone.ledgers.open!;
    expect((open.isAnew, open.wasOwn, open.sync.hasLedger), (true, true, false));
    expect(open.sync.canBegin, isTrue);
  });

  test('another one is shown, and is the one after a restart', () async {
    await pairBoth();
    var told = 0;
    phone.ledgers.onSwitched = () async => told++;
    await phone.show('Acme');
    expect((phone.ledgers.current!.name, told), ('Acme', 1));
    expect(await phone.onScreen, {'Heron'});
    await phone.show('Family');
    await phone.show('Acme');
    await phone.quit();
    await phone.start();
    expect(phone.ledgers.current!.name, 'Acme');
  });

  test('answers that are still on their way get into the ledger that is left', () async {
    await pairBoth();
    final answers = Answers.of(phone.ledgers.open!.model);
    // One at a time, so the last waits for those before it.
    for (final payee in ['First', 'Second', 'Third']) {
      answers.give(payee, _Answer(payee));
    }
    await phone.show('Acme');
    expect(await phone.payees('Family'), {'Owl', 'First', 'Second', 'Third'});
    expect(await phone.onScreen, {'Heron'});
  });

  test('what is added to one that isn’t on screen goes there only, and to the Mac', () async {
    await pairBoth();
    final acme = await phone.ledgers.borrow(phone.idOf('Acme'));
    await acme.model.make(const Spend('Lunch'));
    await phone.ledgers.giveBack(acme, sync: true);
    expect(await phone.onScreen, {'Owl'});
    await mac.show('Acme');
    await untilAsync(() async => (await mac.payees).contains('Lunch'));

    // And back.
    await mac.link.change(const Spend('Dinner'));
    await untilAsync(() async {
      // If it missed the Mac once, the others wait until it is found again.
      await phone.ledgers.open!.sync.sync();
      await phone.ledgers.visitOthers();
      return (await phone.payees('Acme')).contains('Dinner');
    });
    expect(await phone.payees('Family'), {'Owl'});
  });

  test('what was added while the Mac was away goes over once it is back', () async {
    await pairBoth();
    await mac.quit();
    final acme = await phone.ledgers.borrow(phone.idOf('Acme'));
    await acme.model.make(const Spend('Lunch'));
    await phone.ledgers.giveBack(acme, sync: true);
    await phone.ledgers.open!.sync.sync();
    expect(phone.ledgers.open!.sync.isAway, isTrue);
    network.port = null;
    await mac.start('Acme');
    await until(() => network.port != null);
    // Only the one on screen asks for it.
    await phone.ledgers.open!.sync.sync();
    await untilAsync(() async => (await mac.payees).contains('Lunch'));
  });

  test('a bank file for one that isn’t on screen gets to the Mac with its rows, once', () async {
    await pairBoth();
    final file = Demo(months: 1).files.first;
    final files = await _read(phone.ledgers.open!.model, file, phone.root);
    final acme = phone.ledgers.ledgers.last;
    final saved = await phone.ledgers.save(acme, SaveFiles(files));
    expect(saved.report.added, greaterThan(0));
    expect(saved.accounts.single.title, startsWith('DBS'));
    await mac.show('Acme');
    Future<List<FileInList>> onMac() => mac.link.ask(const FilesQuery());
    await untilAsync(() async {
      if (await onMac() case [final only]) {
        final shown = await mac.link.ask(FileQuery(only.id));
        return shown!.source is! NoSource;
      }
      return false;
    });
    expect(await phone.onScreen, {'Owl'}, reason: 'Nothing of it is here.');

    // And it goes there too when it is taken back.
    await phone.ledgers.takeBack(acme.id, saved.report.batches);
    await untilAsync(() async => (await onMac()).isEmpty);
  });

  test('another ledger waits for what the one on screen still has to do', () async {
    await pairBoth();
    final steps = <String>[];
    phone.ledgers
      ..onLeaving = () async {
        await phone.ledgers.open!.model.make(const Spend('Last'));
        steps.add('left ${phone.ledgers.current!.name}');
      }
      ..onSwitched = () async => steps.add('on ${phone.ledgers.current!.name}');
    await phone.show('Acme');
    expect(steps, ['left Family', 'on Acme']);
    expect(await phone.payees('Family'), {'Owl', 'Last'});
  });

  test('one that is given later comes by itself, and a new name too', () async {
    expect(await phone.scan(await mac.code({'Family'})), isNull);
    await settled();
    expect(phone.names, ['Family']);
    await mac.sharing.give(mac.sharing.devices!.single.id, {mac.idOf('Family'), mac.idOf('Acme')});
    await phone.ledgers.open!.sync.sync();
    await until(() => phone.ledgers.isMany);
    await settled();
    expect(await phone.payees('Acme'), {'Heron'});

    await mac.switcher.edit({mac.idOf('Acme'): ('Nori', LedgerKind.household)});
    await untilAsync(() async {
      await phone.ledgers.open!.sync.sync();
      return phone.names.last == 'Nori';
    });
    expect(phone.ledgers.ledgers.last.kind, LedgerKind.household);
  });

  test('one that is taken away stays until it is removed, and comes again if given', () async {
    await pairBoth();
    final id = mac.sharing.devices!.single.id;
    await mac.sharing.give(id, {mac.idOf('Family')});
    await phone.show('Acme');
    await until(() => phone.ledgers.open!.sync.trouble == notGivenTrouble);
    expect(await phone.onScreen, {'Heron'});
    await phone.show('Family');
    expect(phone.ledgers.stateOf(phone.ledgers.ledgers.last).hasTrouble, isTrue);

    await phone.show('Acme');
    final acme = phone.idOf('Acme'), folder = Directory('${phone.folder}/ledgers/$acme');
    expect(folder.existsSync(), isTrue);
    await phone.ledgers.remove(acme);
    expect(phone.names, ['Family']);
    expect(phone.ledgers.current!.name, 'Family');
    expect(folder.existsSync(), isFalse);
    expect(phone.keys.containsKey(acme), isFalse);
    await phone.ledgers.remove(phone.idOf('Family'));
    expect(phone.names, ['Family'], reason: 'The last one stays.');

    await mac.sharing.give(id, {mac.idOf('Family'), mac.idOf('Acme')});
    await phone.ledgers.open!.sync.sync();
    await until(() => phone.ledgers.isMany);
    await settled();
    expect(await phone.payees('Acme'), {'Heron'});
  });

  test('the first one can be removed too', () async {
    await pairBoth();
    await mac.sharing.give(mac.sharing.devices!.single.id, {mac.idOf('Acme')});
    await phone.ledgers.open!.sync.sync();
    await phone.ledgers.remove(phone.idOf('Family'));
    expect(phone.names, ['Acme']);
    expect(await phone.onScreen, {'Heron'});
    await phone.quit();
    await phone.start();
    expect(phone.names, ['Acme']);
    expect(await phone.onScreen, {'Heron'});
  });

  test('a ledger of another Mac comes beside the others, and both go on', () async {
    await pairBoth();
    final other = SeveralMac('${root.path}/other');
    await other.fill({'Family': 'Kite'});
    await other.start('Family');
    addTearDown(other.quit);
    expect(await phone.scan(await other.code({'Family'})), isNull);
    expect(phone.names, ['Family', 'Acme', 'Family 2']);
    expect(phone.ledgers.current!.name, 'Family 2', reason: 'It was just scanned.');
    await until(() => phone.ledgers.open!.sync.hasLedger);
    expect(await phone.onScreen, {'Kite'});
    expect(await phone.payees('Family'), {'Owl'});
    expect(mac.sharing.devices, hasLength(1));
  });

  test('scanning again moves all of them over, and the Mac lists the phone once', () async {
    await pairBoth();
    final before = mac.sharing.devices!.single.id;
    expect(await phone.scan(await mac.code({'Family', 'Acme'})), isNull);
    await until(() => mac.sharing.devices!.length == 1 && mac.sharing.devices!.single.id != before);
    await phone.show('Acme');
    await phone.ledgers.open!.sync.sync();
    expect(phone.ledgers.open!.sync.trouble, isNull);
    expect(phone.names, ['Family', 'Acme']);
  });

  test('scanning for only one of them doesn’t cut the others off', () async {
    await pairBoth();
    expect(await phone.scan(await mac.code({'Family'})), isNull);
    await phone.show('Acme');
    await phone.ledgers.open!.sync.sync();
    expect(phone.ledgers.open!.sync.trouble, isNull);
  });

  test('two pairings with one Mac become one, and nothing is cut off', () async {
    await pairBoth();
    // Family moves to a pairing of its own, and then either has both.
    expect(await phone.scan(await mac.code({'Family'})), isNull);
    await until(() => mac.sharing.devices!.length == 2);
    final both = {mac.idOf('Family'), mac.idOf('Acme')};
    for (final device in [...mac.sharing.devices!]) {
      await mac.sharing.give(device.id, both);
    }
    for (var i = 0; i < 3; i++) {
      await Future.wait([phone.ledgers.open!.sync.sync(), phone.ledgers.visitOthers()]);
    }
    await until(() => mac.sharing.devices!.length == 1);
    for (final name in ['Acme', 'Family']) {
      await phone.show(name);
      await phone.ledgers.open!.sync.sync();
      expect(phone.ledgers.open!.sync.trouble, isNull, reason: name);
    }
  });

  test('what was heard over a pairing that has ended moves nothing', () async {
    await pairBoth();
    final sodium = await SodiumInit.init();
    final heard = Welcomes([
      for (final name in phone.names)
        Welcome(
          VaultKey.parse(
            sodium,
            (await PhoneSync.sharedIn(phone.secretsOf(phone.idOf(name))))!.key,
          ),
          ledgerId: 'any',
          now: DateTime.now(),
          name: 'Late $name',
        ),
    ]);
    phone.ledgers.heard(
      heard,
      const LanPairing(hostId: 'host', peerId: 'gone', fingerprint: 'none'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(phone.names, ['Family', 'Acme']);
    await phone.ledgers.open!.sync.sync();
    expect(phone.ledgers.open!.sync.trouble, isNull);
  });

  test('an empty Mac gets the one on screen, and the others stay as they are', () async {
    await pairBoth();
    await phone.show('Acme');
    final other = SeveralMac('${root.path}/other');
    await other.start('');
    addTearDown(other.quit);
    await other.sharing.getLedger();
    expect(
      await phone.ledgers.open!.sync.pair(other.sharing.code!, mayMove: (_) async => true),
      isNull,
    );
    await until(() => !other.sharing.isAwaiting);
    expect(await other.payees, {'Heron'});
    await phone.show('Family');
    await phone.ledgers.open!.sync.sync();
    expect(phone.ledgers.open!.sync.trouble, isNull);
    expect(phone.names, ['Family', 'Acme']);

    // The Mac it came from has no say in it any more.
    await mac.switcher.edit({
      mac.idOf('Acme'): ('Old', LedgerKind.company),
      mac.idOf('Family'): ('Home', LedgerKind.household),
    });
    await untilAsync(() async {
      await phone.ledgers.open!.sync.sync();
      return phone.names.first == 'Home';
    });
    expect(phone.names.last, 'Acme');
  });

  test('one whose key is lost is put aside and comes again by itself', () async {
    await pairBoth();
    final acme = phone.idOf('Acme');
    await phone.quit();
    phone.keys.remove(acme);
    await phone.start();
    await untilAsync(() async {
      // Opening it all the time would keep the visit from getting it.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return (await phone.payees('Acme')).contains('Heron');
    });
    expect(await phone.payees('Family'), {'Owl'});
  });

  test('an iPhone that knows ledgers of an app that was deleted begins again', () async {
    await pairBoth();
    await phone.quit();
    Directory(phone.folder).deleteSync(recursive: true);
    await phone.start();
    expect(phone.ledgers.isMany, isFalse);
    expect(phone.ledgers.open!.sync.hasLedger, isFalse);
    expect(phone.ledgers.open!.sync.isPaired, isFalse);
    await pairBoth();
    expect(phone.names, ['Family', 'Acme']);
  });

  test('whoever wants a ledger doesn’t wait for a Mac that doesn’t answer', () async {
    await pairBoth();
    await mac.quit();
    final watch = Stopwatch()..start();
    unawaited(phone.ledgers.visitOthers());
    await phone.show('Acme');
    await phone.show('Family');
    await phone.show('Acme');
    expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    await mac.start('Family');
  });
}

Future<FilesRead> _read(LedgerModel model, DemoFile file, String folder) {
  final path = '$folder/${file.name}';
  File(path).writeAsBytesSync(file.bytes);
  return model.make(ReadFiles([path], areApart: true));
}

class _Phone {
  _Phone(this.root);
  final String root;
  final keys = <String, String>{};
  late PhoneLedgers ledgers;

  String get folder => '$root/files';
  TrialSecrets secretsOf(String id) => TrialSecrets('$root/secrets-$id.json');
  List<String> get names => [for (final ledger in ledgers.ledgers) ledger.name];
  String idOf(String name) => ledgers.ledgers.firstWhere((ledger) => ledger.name == name).id;
  Future<Set<String?>> get onScreen => ledgers.open!.model.ask(const Payees());
  Future<void> show(String name) => ledgers.switchTo(idOf(name));
  Future<Trouble?> scan(String code) => ledgers.open!.sync.pair(code);

  Future<Set<String?>> payees(String name) async {
    final ledger = await ledgers.borrow(idOf(name));
    try {
      return await ledger.model.ask(const Payees());
    } finally {
      await ledgers.giveBack(ledger);
    }
  }

  Future<void> start() async {
    ledgers = PhoneLedgers(
      PhoneSetup.ledgersIn(
        folder,
        unsaved: '$folder/unsaved',
        list: KeptItem(keys, 'list'),
        keysOf: (id) => KeptItem(keys, id),
        secretsOf: secretsOf,
        hostSecrets: TrialSecrets('$root/this-phone.json'),
        forgetSecrets: (id) async {
          final own = File('$root/secrets-$id.json');
          if (own.existsSync()) own.deleteSync();
        },
      ),
      folder: folder,
      unsaved: '$folder/unsaved',
      names: testNames,
      deviceName: () async => 'phone',
      toasts: Toasts(),
      today: () => Demo.defaultToday,
      wait: const Duration(milliseconds: 20),
    );
    await ledgers.start();
  }

  Future<void> quit() => ledgers.close();
}

/// An answer that leaves something to find in the ledger. It takes a while, as in a long one.
class _Answer extends LedgerChange<Answered> {
  const _Answer(this.payee);
  final String payee;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    sleep(const Duration(milliseconds: 400));
    Spend(payee).make(now, tell);
    return Answered('Answered', now.ledger);
  }
}
