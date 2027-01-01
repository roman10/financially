import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:sync/sync.dart';
import 'package:sodium/sodium.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/sharing/device_of.dart';
import 'package:views/views.dart';

/// The host's own part of sharing, as the app asks for it: through the ledger's isolate.
void main() {
  late Directory root;
  late Sodium sodium;
  late SharingFiles files;
  setUpAll(() async => sodium = await SodiumInit.init());
  setUp(() {
    root = Directory.systemTemp.createTempSync('sharing_test');
    files = SharingFiles('${root.path}/sharing');
  });
  tearDown(() => root.deleteSync(recursive: true));

  final ledgerKey = LedgerKey.random();
  String path([String name = 'ledger']) => '${root.path}/$name.fin';

  Future<LedgerLink> open([String name = 'ledger']) async {
    final link = await LedgerWorker.open(path(name), key: ledgerKey);
    addTearDown(link.close);
    return link;
  }

  Future<SharedLedger> share(LedgerLink link) =>
      link.change(StartSharing(files, ledgerKey: ledgerKey));

  /// Another device that reaches the same sealed files.
  Future<(Ledger, Future<SyncReport> Function())> phone(SharedLedger shared) async {
    final ledger = Ledger.inMemory();
    final device = Device.open(
      ledger,
      sodium: sodium,
      statePath: '${root.path}/phone.sqlite',
      markPath: '${root.path}/phone.json',
    );
    addTearDown(() {
      device.close();
      ledger.close();
    });
    final key = VaultKey.parse(sodium, shared.key);
    device.join(Welcome(key, ledgerId: shared.ledgerId, now: DateTime.now()));
    return (ledger, () => Sync(device, FolderStore(files.sealed), key).run());
  }

  List<String?> payees(Ledger ledger) => [
    for (final t in ledger.entries.whereType<Transaction>()) t.payee,
  ];

  test('an empty ledger can’t be shared yet, because nothing says which one it is', () async {
    await expectLater(
      share(await open()),
      throwsA(isA<LedgerTrouble>().having((t) => t.message, 'message', contains('still empty'))),
    );
  });

  test('changes go both ways, and the screens hear of those that arrive', () async {
    final link = await open();
    await link.change(const _Spend('Mac'));
    final shared = await share(link);
    var news = await link.change(SyncShared(files, shared));
    expect((news.received, news.trouble), (0, null));
    expect(news.sent, isPositive);

    final (ledger, sync) = await phone(shared);
    await sync();
    expect(payees(ledger), ['Mac']);
    ledger.enter('Added Phone', _spending('Phone'));
    await sync();

    var changed = 0;
    link.changed.listen((_) => changed++);
    news = await link.change(SyncShared(files, shared));
    expect(news.received, isPositive);
    expect(await link.ask(const _Payees()), unorderedEquals(['Mac', 'Phone']));
    expect(changed, 1);
    // And then it is quiet, or the app would sync for ever.
    news = await link.change(SyncShared(files, shared));
    expect((news.received, news.sent, changed), (0, 0, 1));
  });

  test('bank files go along', () async {
    final link = await open();
    await link.change(const _FillDemo());
    final shared = await share(link);
    expect((await link.change(SyncShared(files, shared))).trouble, isNull);
    final (ledger, sync) = await phone(shared);
    await sync();
    final source = SourceFiles(
      ledger,
      FolderStore(files.sealed),
      VaultKey.parse(sodium, shared.key),
    );
    // Another phone gave one of them something else to hold, and the Mac puts that right.
    final key = source.key, one = ledger.changes.all('file').first.id;
    final name = 'file.${key.id}.${key.nameFor(one)}', store = FolderStore(files.sealed);
    Future<Stored> there() async => (await store.list()).singleWhere((file) => file.name == name);
    await store.delete((await there()).id);
    await store.put(name, key.seal(name, Uint8List(1)));
    expect((await link.change(SyncShared(files, shared))).trouble, isNull);
    expect((await there()).size, isNot(key.sealedSize(1)));

    final fetched = await source.fetchAll();
    expect(fetched.done, isPositive);
    expect(fetched.failed, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('asking again gives the same key, so phones stay paired', () async {
    var link = await open();
    await link.change(const _Spend('Mac'));
    final shared = await share(link);
    await link.change(SyncShared(files, shared));
    expect((await share(link)).key, shared.key);
    await link.close();
    link = await open();
    expect((await share(link)).key, shared.key);
    expect((await link.change(SyncShared(files, shared))).sent, 0);
  });

  test('it starts again if the app stopped before it had begun', () async {
    final link = await open();
    await link.change(const _Spend('Mac'));
    // The sealed files got their key, and nothing else happened.
    await startVault(sodium, FolderStore(files.sealed), RecoveryKey.of(sodium, ledgerKey));
    final shared = await share(link);
    expect((await link.change(SyncShared(files, shared))).trouble, isNull);
    expect(
      Directory(files.folder).listSync().where((f) => f.path.contains('-until-')),
      hasLength(1),
    );
  });

  test('another ledger in its place is never mixed with it, and can be shared anew', () async {
    final first = await open();
    await first.change(const _Spend('First'));
    final shared = await share(first);
    await first.change(SyncShared(files, shared));
    await first.close();

    final second = await open('second');
    await second.change(const _Spend('Second'));
    await expectLater(second.change(SyncShared(files, shared)), throwsA(isA<LedgerTrouble>()));
    expect(await second.ask(const _Payees()), ['Second']);

    final anew = await share(second);
    expect(anew.key, isNot(shared.key));
    await second.change(SyncShared(files, anew));
    final (ledger, sync) = await phone(anew);
    await sync();
    expect(payees(ledger), ['Second']);
  });

  test('a ledger that came back from a backup gets what it had already sent', () async {
    var link = await open();
    await link.change(const _Spend('Old'));
    final shared = await share(link);
    await link.change(SyncShared(files, shared));
    await link.close();
    final backup = File(path()).readAsBytesSync();
    link = await open();
    await link.change(SyncShared(files, shared));
    await link.change(const _Spend('New'));
    await link.change(SyncShared(files, shared));
    await link.close();
    File(path()).writeAsBytesSync(backup);

    link = await open();
    final news = await link.change(SyncShared(files, shared));
    expect(news.trouble, isNull);
    expect(await link.ask(const _Payees()), unorderedEquals(['Old', 'New']));
  });

  test('one from a backup is noticed before anything is added, even if it syncs later', () async {
    var link = await open();
    await link.change(const _Spend('Old'));
    final shared = await share(link);
    await link.change(SyncShared(files, shared));
    await link.close();
    final backup = File(path()).readAsBytesSync();
    link = await open();
    await link.change(OpenShared(files));
    await link.change(const _Spend('New'));
    await link.change(SyncShared(files, shared));
    await link.close();
    File(path()).writeAsBytesSync(backup);

    link = await open();
    await link.change(OpenShared(files));
    // Under the old name, this would have the number of the one that was sent already.
    await link.change(const _Spend('Another'));
    expect((await link.change(SyncShared(files, shared))).trouble, isNull);
    expect(await link.ask(const _Payees()), unorderedEquals(['Old', 'New', 'Another']));
  });

  test('syncs go on with the same device until the ledger is closed', () async {
    final ledger = Ledger.inMemory(), desk = LedgerDesk(ledger);
    await desk.change(const _Spend('Mac'));
    final shared = await share(desk);
    await desk.change(SyncShared(files, shared));
    Device never() => fail('It is open.');
    final device = deviceOf(ledger, never);
    await desk.change(const _Spend('Later'));
    expect((await desk.change(SyncShared(files, shared))).sent, isPositive);
    expect(deviceOf(ledger, never), same(device));

    // Another process that uses the same file.
    ledger.changes.startAsNewDevice();
    await desk.change(const _Spend('Under a new name'));
    expect((await desk.change(SyncShared(files, shared))).trouble, isNull);
    final next = deviceOf(ledger, never);
    expect(next, isNot(same(device)));

    await desk.close();
    expect(() => next.vault, throwsStateError);
  });

  group('an empty ledger that waits for a phone’s', () {
    Future<SharedLedger> wait(LedgerLink link) =>
        link.change(StartSharing(files, ledgerKey: ledgerKey, awaitsLedger: true));

    /// What a phone would have put into the sealed files.
    Future<void> give(SharedLedger shared) async {
      final ledger = Ledger.inMemory()..enter('Added Phone', _spending('Phone'));
      final device = Device.open(
        ledger,
        sodium: sodium,
        statePath: '${root.path}/giver.sqlite',
        markPath: '${root.path}/giver.json',
      );
      final key = VaultKey.parse(sodium, shared.key);
      device.join(Welcome(key, ledgerId: null, now: DateTime.now()), movesHere: true);
      await Sync(device, FolderStore(files.sealed), key).run();
      device.close();
      ledger.close();
    }

    Matcher refuses(String why) =>
        throwsA(isA<LedgerTrouble>().having((t) => t.message, 'message', contains(why)));

    test('takes nothing but that, also after a restart', () async {
      var link = await open();
      final shared = await wait(link);
      expect(shared.ledgerId, isNull);
      await expectLater(link.change(const _Spend('Mixed')), refuses('getting your ledger'));
      await expectLater(link.change(const _FillDemo()), refuses('getting your ledger'));
      await link.close();
      link = await open();
      expect(await link.change(GoOnAwaiting(files, shared)), isTrue);
      await expectLater(link.change(const _Spend('Mixed')), refuses('getting your ledger'));
      expect((await wait(link)).key, shared.key);

      await give(shared);
      final (:ledgerId, :trouble) = await link.change(ReceiveLedger(files, shared));
      expect(ledgerId, isNotNull);
      expect(trouble, isNull);
      await link.change(const _Spend('Mac'));
      expect(await link.ask(const _Payees()), unorderedEquals(['Phone', 'Mac']));
    });

    test('goes on if the app stopped right after it had come', () async {
      var link = await open();
      final shared = await wait(link);
      await give(shared);
      await link.change(ReceiveLedger(files, shared));
      await link.close();
      link = await open();
      // The Keychain still says that it waits.
      expect(await link.change(GoOnAwaiting(files, shared)), isTrue);
      final (:ledgerId, :trouble) = await link.change(ReceiveLedger(files, shared));
      expect(ledgerId, isNotNull);
      expect(trouble, isNull);
      expect(await link.ask(const _Payees()), ['Phone']);
      await link.change(const _Spend('Mac'));
    });

    test('is never mixed with a ledger that took its place', () async {
      final link = await open();
      final shared = await wait(link);
      await give(shared);
      await link.close();
      Ledger.open(path(), key: ledgerKey)
        ..enter('Added Other', _spending('Other'))
        ..close();

      final other = await open();
      await expectLater(other.change(ReceiveLedger(files, shared)), refuses('Something else'));
      expect(await other.ask(const _Payees()), ['Other']);
      expect(await other.change(GoOnAwaiting(files, shared)), isFalse);
      await other.change(const _Spend('Goes on'));
    });

    test('is an ordinary one again if nothing is to come', () async {
      final link = await open();
      final shared = await wait(link);
      await give(shared);
      await link.change(StopAwaiting(files, started: shared));
      expect(Directory(files.sealed).existsSync(), isFalse);
      await link.change(const _Spend('Mac'));
      final own = await share(link);
      expect(own.key, isNot(shared.key));
      expect((await link.change(SyncShared(files, own))).trouble, isNull);
      expect(await link.ask(const _Payees()), ['Mac']);
    });

    test('doesn’t throw away what was shared before', () async {
      final link = await open();
      await link.change(const _Spend('Mac'));
      final shared = await share(link);
      await expectLater(wait(link), refuses('already'));
      await link.change(StopAwaiting(files, started: shared));
      expect(Directory(files.sealed).existsSync(), isTrue);
      await link.change(const _Spend('Goes on'));
    });
  });

  group('the key', () {
    late LedgerLink link;
    late SharedLedger shared;
    setUp(() async {
      link = await open();
      await link.change(const _Spend('Mac'));
      shared = await share(link);
      await link.change(SyncShared(files, shared));
    });

    Future<SharedLedger> settle({bool replaces = false, bool evenIfMissing = false}) => link.change(
      SettleKey(
        files,
        shared,
        ledgerKey: ledgerKey,
        replaces: replaces,
        evenIfMissing: evenIfMissing,
      ),
    );

    test('is settled without asking the person if a file only looks like a newer one', () async {
      File('${files.sealed}/80-key.9.${'a' * 16}').writeAsBytesSync(List.filled(80, 0));
      await link.change(const _Spend('Later'));
      expect((await link.change(SyncShared(files, shared))).isKeyInDoubt, isTrue);
      expect((await settle()).key, shared.key);
      final news = await link.change(SyncShared(files, shared));
      expect((news.isKeyInDoubt, news.isWhole, news.trouble), (false, true, null));
      expect(news.sent, isPositive);
    });

    test('is replaced, and what comes later can’t be read with the old one', () async {
      final (ledger, sync) = await phone(shared);
      await sync();
      final next = await settle(replaces: true);
      expect(next.ledgerId, shared.ledgerId);
      await link.change(const _Spend('Secret'));
      expect((await link.change(SyncShared(files, next))).trouble, isNull);
      await expectLater(sync(), throwsA(isA<NewerKeyException>()));
      expect(payees(ledger), ['Mac']);
      final old = VaultKey.parse(sodium, shared.key), key = VaultKey.parse(sodium, next.key);
      expect((key.vault, key.epoch), (old.vault, 2));
      for (final file in await FolderStore(files.sealed).list()) {
        if (!file.name.contains(key.id)) continue;
        final bytes = await FolderStore(files.sealed).get(file.id);
        expect(() => old.open(file.name, bytes), throwsFormatException, reason: file.name);
      }
      expect((await share(link)).key, next.key, reason: 'The next phone gets the new one.');
    });

    test('is found again if the app stopped before it was kept', () async {
      final next = await settle(replaces: true);
      expect((await link.change(SyncShared(files, shared))).isKeyInDoubt, isTrue);
      expect((await settle()).key, next.key);
    });

    test('and then what a phone sent meanwhile with the old one is read too', () async {
      final (ledger, sync) = await phone(shared);
      await sync();
      ledger.enter('Added Phone', _spending('Phone'));
      // The new key was made, but nobody has heard of it.
      final hidden = '${root.path}/hidden';
      final next = await settle(replaces: true);
      final file = Directory(files.sealed)
          .listSync()
          .whereType<File>()
          .singleWhere((file) => file.path.contains('-key.2.'));
      final path = file.path;
      file.renameSync(hidden);
      await sync();
      File(hidden).renameSync(path);

      expect((await settle()).key, next.key);
      await link.change(SyncShared(files, next));
      expect(await link.ask(const _Payees()), unorderedEquals(['Mac', 'Phone']));
    });

    test('says what to do if nothing opens it', () async {
      for (final file in Directory(files.sealed).listSync()) {
        if (file.path.contains('-key.')) file.deleteSync();
      }
      await expectLater(
        settle(),
        throwsA(isA<LedgerTrouble>().having((t) => t.message, 'message', contains('Pair your'))),
      );
    });
  });

  test('says in words what is wrong with the files', () async {
    final link = await open();
    await link.change(const _Spend('Mac'));
    final shared = await share(link);
    await link.change(SyncShared(files, shared));
    final (ledger, sync) = await phone(shared);
    ledger.enter('Added Phone', _spending('Phone'));
    await sync();
    final log = Directory(files.sealed)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.contains('-parts.'))
        .reduce((a, b) => a.statSync().modified.isAfter(b.statSync().modified) ? a : b);
    final bytes = log.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 1;
    log.writeAsBytesSync(bytes);
    final news = await link.change(SyncShared(files, shared));
    expect(news.trouble, contains('aren’t all here yet'));
    expect(await link.ask(const _Payees()), ['Mac']);
  });
}

Transaction _spending(String payee) => Transaction(
  Head(Day(2030, 1, 1)),
  flag: '*',
  payee: payee,
  postings: [
    Posting('Expenses:Food', number: Decimal.one, currency: 'SGD'),
    Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
  ],
);

class _Spend extends LedgerChange<void> {
  const _Spend(this.payee);
  final String payee;
  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.enter('Added $payee', _spending(payee));
}

class _FillDemo extends LedgerChange<void> {
  const _FillDemo();
  @override
  void make(LedgerNow now, void Function(Object) tell) => Demo().fill(now.ledger);
}

class _Payees extends LedgerQuery<List<String?>> {
  const _Payees();
  @override
  List<String?> answer(LedgerNow now) => [
    for (final t in now.ledger.entries.whereType<Transaction>()) t.payee,
  ];
}
