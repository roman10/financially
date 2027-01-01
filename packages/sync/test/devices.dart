import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:test/test.dart';

late final Sodium sodium;

/// A phone or a Mac: its files, and what it was told.
class TestDevice {
  TestDevice(this.store, this.key, {this.mergeAt = 32, this.mergeLimit = mergeBytesLimit})
    : root = Directory.systemTemp.createTempSync('sync') {
    Directory(folder).createSync();
    Directory(marks).createSync();
    addTearDown(() {
      close();
      root.deleteSync(recursive: true);
    });
  }

  final Directory root;
  final FileStore store;
  final int mergeAt, mergeLimit;
  VaultKey key;
  Device? _open;

  /// What a backup has, and what it leaves out.
  String get folder => '${root.path}/data';
  String get marks => '${root.path}/marks';

  String get statePath => '$folder/sync.sqlite';

  /// The first time, it joins while its ledger is empty, as a new phone does.
  Device get device {
    if (_open case final open?) return open;
    final isNew = !File('$folder/ledger.fin').existsSync();
    final device = Device.open(
      Ledger.open('$folder/ledger.fin', key: 'the key of this file'),
      sodium: sodium,
      statePath: statePath,
      markPath: '$marks/device.json',
    );
    if (isNew) device.join(Welcome(key, ledgerId: null, now: DateTime.now()));
    return _open = device;
  }

  Ledger get ledger => device.ledger;

  void close() {
    _open?.close();
    _open?.ledger.close();
    _open = null;
  }

  Future<SyncReport> sync({void Function(String)? onStep}) =>
      Sync(device, store, key, mergeAt: mergeAt, mergeLimit: mergeLimit, onStep: onStep).run();

  void copyFolder(String from, String to) {
    Directory(to).createSync(recursive: true);
    for (final file in Directory(to).listSync()) {
      file.deleteSync();
    }
    for (final file in Directory(from).listSync().whereType<File>()) {
      file.copySync('$to/${file.uri.pathSegments.last}');
    }
  }

  void backUp() {
    close();
    copyFolder(folder, '${root.path}/backup');
  }

  /// Puts the backup of [other] on this device.
  void restore(TestDevice other) {
    close();
    copyFolder('${other.root.path}/backup', folder);
  }

  /// Returns the id of a new entry.
  String spend(String text, {String amount = '4.20', String category = 'Expenses:Food'}) => ledger
      .save('Added $text', [
        Transaction(
          Head(Day(2026, 3, 5)),
          payee: text,
          postings: [
            Posting('Assets:Cash', number: -Decimal.parse(amount), currency: 'SGD'),
            Posting(category, number: Decimal.parse(amount), currency: 'SGD'),
          ],
        ),
      ])!
      .changes
      .last
      .id;

  void edit(String id, {String? payee, String? narration}) {
    final old = ledger.entry(id)! as Transaction;
    ledger.save('Edited', [
      Transaction(
        old.head,
        flag: old.flag,
        payee: payee ?? old.payee,
        narration: narration ?? old.narration,
        postings: old.postings,
      ),
    ]);
  }

  Set<String?> get payees => {for (final t in ledger.entries.whereType<Transaction>()) t.payee};

  /// Everything saved, history included.
  String get contents {
    final batches = ledger.changes.log();
    return jsonEncode([
      for (final batch in batches) batch.toJson(),
      for (final kind in {
        for (final b in batches) ...b.changes.map((c) => c.kind),
      }.toList()..sort())
        for (final Item(:id, :fields) in ledger.changes.all(kind, evenDeleted: true))
          [kind, id, fields],
      ledger.exportBeancount(),
    ]);
  }
}

/// Syncs until a whole round brings nothing new to anyone.
Future<int> syncAll(List<TestDevice> devices) async {
  for (var round = 1; ; round++) {
    var isDone = true;
    for (final device in devices) {
      final report = await device.sync();
      if (report.received + report.added > 0 || !report.isClean) isDone = false;
    }
    if (isDone) return round;
    if (round == 50) fail('The devices never agree.');
  }
}

void expectSame(List<TestDevice> devices) {
  for (final device in devices.skip(1)) {
    expect(device.contents, devices.first.contents);
  }
}
