import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

/// What a phone asks of the ledger's isolate. The Mac's sealed files stand for the connection to it.
void main() {
  late Directory root;
  late Sodium sodium;
  late LedgerLink mac, phone;
  late SharingFiles shared;
  late JoinedFiles joined;
  late SharedLedger key;
  late _Store store;
  setUpAll(() async => sodium = await SodiumInit.init());

  Future<LedgerLink> open(String name) async {
    final link = await LedgerWorker.open('${root.path}/$name.fin');
    addTearDown(link.close);
    return link;
  }

  Future<Joined> openPhone() async {
    phone = await open('phone');
    return phone.change(OpenJoined(joined));
  }

  Future<String> welcome({DateTime? now, String? ledgerId}) async => Welcome(
    VaultKey.parse(sodium, key.key),
    ledgerId: ledgerId ?? key.ledgerId,
    now: now ?? DateTime.now(),
  ).text;

  Future<SyncNews> syncMac() => mac.change(SyncShared(shared, key));
  Future<PhoneNews> syncPhone() =>
      lend(store, (port) => phone.change(SyncWithHost(joined, key, port)));

  setUp(() async {
    root = Directory.systemTemp.createTempSync('phone_test');
    addTearDown(() => root.deleteSync(recursive: true));
    shared = SharingFiles('${root.path}/sharing');
    joined = JoinedFiles(folder: root.path, unsaved: '${root.path}/unsaved');
    Directory(joined.unsaved).createSync();
    store = _Store(FolderStore(shared.sealed));
    mac = await open('mac');
    await mac.change(const _Spend('Mac'));
    key = await mac.change(StartSharing(shared, ledgerKey: null));
    await syncMac();
  });

  test('a phone gets the ledger, and changes go both ways', () async {
    expect(await openPhone(), (vault: null, ledgerId: null));
    final got = await phone.change(JoinShared(joined, await welcome()));
    expect((got.key, got.ledgerId), (key.key, key.ledgerId));
    var news = await syncPhone();
    expect((news.trouble, news.isWhole, news.needsCode), (null, true, false));
    expect(await phone.ask(const _Payees()), ['Mac']);

    await phone.change(const _Spend('Phone'));
    await syncPhone();
    await syncMac();
    expect(await mac.ask(const _Payees()), unorderedEquals(['Mac', 'Phone']));

    // And then it is quiet, or the phone would sync for ever.
    var changed = 0;
    phone.changed.listen((_) => changed++);
    news = await syncPhone();
    expect((news.received, news.sent, changed), (0, 0, 0));
  });

  test('it goes on after a restart, also with what was added offline', () async {
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    await syncPhone();
    await phone.change(const _Spend('Offline'));
    await phone.change(const CloseJoined());
    await phone.close();

    final found = await openPhone();
    expect(found.vault, VaultKey.parse(sodium, key.key).vault);
    expect(found.ledgerId, isNotNull);
    expect(await phone.ask(const _Payees()), unorderedEquals(['Mac', 'Offline']));
    await syncPhone();
    await syncMac();
    expect(await mac.ask(const _Payees()), unorderedEquals(['Mac', 'Offline']));
  });

  test('an entry never waits for a Mac that is slow to answer', () async {
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    store.gate = Completer();
    final syncing = syncPhone();
    await store.isAsked.future;
    await phone.change(const _Spend('Meanwhile')).timeout(const Duration(seconds: 5));
    expect(await phone.ask(const _Payees()), ['Meanwhile']);

    // Closing does wait for it, or it would write in a closed ledger.
    final closing = phone.close();
    store.gate!.complete();
    expect((await syncing).trouble, isNull);
    await closing;
    await openPhone();
    expect(await phone.ask(const _Payees()), unorderedEquals(['Mac', 'Meanwhile']));
  });

  test('what ended the connection comes out as it was thrown', () async {
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    store.fault = const SocketException('gone');
    await expectLater(syncPhone(), throwsA(isA<SocketException>()));
    // Nothing is stuck.
    store.fault = null;
    expect((await syncPhone()).received, isPositive);
  });

  test('a file that can’t be sent now goes with the next sync', () async {
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    await syncPhone();
    await phone.change(const _Spend('Phone'));
    store.failsPuts = true;
    expect((await syncPhone()).isWhole, isFalse);
    store
      ..failsPuts = false
      ..fault = const StoreException('No answer came.');
    final news = await syncPhone();
    expect((news.isWhole, news.trouble), (false, null));
    store.fault = null;
    expect((await syncPhone()).isWhole, isTrue);
    await syncMac();
    expect(await mac.ask(const _Payees()), contains('Phone'));
  });

  test('a bank file comes when somebody opens it, and stays', () async {
    await mac.change(const _FillDemo());
    await syncMac();
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    await syncPhone();
    final files = await phone.ask(const _Files());
    expect(files.values, everyElement(isFalse), reason: 'None comes by itself.');

    Future<bool> fetch(String id) => lend(store, (port) => phone.change(FetchFile(id, key, port)));
    expect(await fetch(files.keys.first), isTrue);
    store.fault = const SocketException('gone');
    expect(await fetch(files.keys.first), isTrue, reason: 'It is here now.');
    await expectLater(fetch(files.keys.last), throwsA(isA<SocketException>()));
    store
      ..fault = null
      ..isEmpty = true;
    expect(await fetch(files.keys.last), isFalse);
    expect((await phone.ask(const _Files())).values.where((isHere) => isHere), hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('the files that aren’t here are known, the newest first, and come together', () async {
    await mac.change(const _FillDemo());
    await syncMac();
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    await syncPhone();
    final before = await phone.ask(const FilesHereQuery());
    expect((before.here, before.missing.length), (0, before.all));
    final months = {
      for (final file in await phone.ask(const FilesQuery())) file.id: file.month?.toString() ?? '',
    };
    final inOrder = [for (final id in before.missing) months[id]!];
    expect(inOrder, [...inOrder]..sort((a, b) => b.compareTo(a)));

    var changed = 0;
    phone.changed.listen((_) => changed++);
    final some = before.missing.take(3).toList();
    await lend(store, (port) => phone.change(FetchFiles(some, key, port)));
    final after = await phone.ask(const FilesHereQuery());
    expect(after.here, 3);
    expect(after.missing, before.missing.skip(3));
    expect(changed, 0, reason: 'Or each file would begin another sync.');
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('it says plainly why it can’t join, and nothing has changed:', () {
    Future<void> isRefused(Future<String> text, String why) async {
      await expectLater(
        phone.change(JoinShared(joined, await text)),
        throwsA(
          isA<LedgerTrouble>()
              .having((t) => t.message, 'message', contains(why))
              .having((t) => t.details, 'details', isNull),
        ),
      );
      await phone.change(const CloseJoined());
      await phone.close();
      expect((await openPhone()).vault, isNull);
    }

    test('a wrong clock', () async {
      await openPhone();
      final now = DateTime.now().add(const Duration(days: 3));
      await isRefused(welcome(now: now), 'more than a day apart');
    });

    test('a ledger of its own', () async {
      await openPhone();
      await phone.change(const _Spend('Mine'));
      await isRefused(welcome(), 'already has another ledger');
      expect(await phone.ask(const _Payees()), ['Mine']);
    });

    group('an empty Mac', () {
      Future<String> empty() async =>
          Welcome(VaultKey.parse(sodium, key.key), ledgerId: null, now: DateTime.now()).text;

      test('and nothing here either', () async {
        await openPhone();
        await isRefused(empty(), 'there is none on this phone');
      });

      test('that the person didn’t say yes to', () async {
        await openPhone();
        await phone.change(const _Spend('Mine'));
        await isRefused(empty(), 'already has another ledger');
        expect(await phone.ask(const _Payees()), ['Mine']);
      });
    });
  });

  test('when only a new code helps, it says that, and never asks for a recovery key', () async {
    await openPhone();
    await phone.change(JoinShared(joined, await welcome()));
    await syncPhone();
    // Anyone can put one there that only looks like a newer key. The Mac says which one counts.
    await store.put('key.7.00000000000000aa', Uint8List(80));
    expect((await syncPhone()).needsCode, isFalse);

    final before = {for (final file in await store.list()) file.name};
    await phone.change(const _Spend('Phone'));
    await syncPhone();
    final own = (await store.list())
        .map((file) => file.name)
        .singleWhere((n) => !before.contains(n));
    // More than this phone has written.
    await store.put(own.replaceFirst(RegExp(r'[^.]+$'), '99-99'), Uint8List(80));
    final news = await syncPhone();
    expect(news.needsCode, isTrue);
    expect(news.trouble, contains('code'));
    expect(news.trouble, isNot(contains('recovery')));
  });
}

/// Something between the phone and the Mac, which can go wrong.
class _Store implements FileStore {
  _Store(this._real);
  final FileStore _real;
  Completer<void>? gate;
  final isAsked = Completer<void>();
  Exception? fault;
  bool failsPuts = false, isEmpty = false;

  Future<void> _pass() async {
    if (gate case final gate?) {
      if (!isAsked.isCompleted) isAsked.complete();
      await gate.future;
    }
    if (fault case final fault?) throw fault;
  }

  @override
  Future<List<Stored>> list() async {
    await _pass();
    return isEmpty ? [] : _real.list();
  }

  @override
  Future<Uint8List> get(String id) async {
    await _pass();
    return _real.get(id);
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    await _pass();
    if (failsPuts) throw const StoreException('It didn’t arrive.');
    await _real.put(name, bytes);
  }

  @override
  Future<void> delete(String id) async {
    await _pass();
    await _real.delete(id);
  }
}

class _Spend extends LedgerChange<void> {
  const _Spend(this.payee);
  final String payee;
  @override
  void make(LedgerNow now, void Function(Object) tell) => now.ledger.enter(
    'Added $payee',
    Transaction(
      Head(Day(2030, 1, 1)),
      flag: '*',
      payee: payee,
      postings: [
        Posting('Expenses:Food', number: Decimal.one, currency: 'SGD'),
        Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
      ],
    ),
  );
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

/// Each bank file, and whether its bytes are here.
class _Files extends LedgerQuery<Map<String, bool>> {
  const _Files();
  @override
  Map<String, bool> answer(LedgerNow now) => {
    for (final Item(:id) in now.ledger.changes.all('file')) id: now.ledger.hasFile(id),
  };
}
