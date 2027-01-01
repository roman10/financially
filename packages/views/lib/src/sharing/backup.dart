import 'dart:io';
import 'dart:isolate';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';

import '../ledger/ledger_key.dart';
import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';

export 'package:sync/sync.dart' show shortestBackupPassword;

/// Makes and opens backups, which are sealed with a password. The long work is done away from the screen.
///
/// Whatever it needs for that is in [folder], which must not be in a backup of the phone. Nothing there
/// can be read without a password, or a key that is only in memory.
class BackupWork {
  const BackupWork(this.folder);
  final String folder;

  /// Has to be called once a backup is done with, and when the app starts, which may have been killed.
  void clear() {
    final all = Directory(folder);
    if (all.existsSync()) all.deleteSync(recursive: true);
  }

  Future<String> _empty(String file) async {
    clear();
    await Directory(folder).create(recursive: true);
    return p.join(folder, file);
  }

  /// Seals the ledger that [make] changes, and gives the path of the backup, which is called [name].
  Future<String> seal(
    Future<void> Function(LedgerChange<void> change) make,
    String password, {
    required String name,
  }) async {
    // The ledger's own key stays where it is.
    final copy = await _empty('copy'), to = p.join(folder, name), key = LedgerKey.random();
    await make(CopyLedger(copy, key: key));
    await _apart(
      () => sealBackup(copy: copy, key: key, password: password, to: to),
      orElse: 'The backup couldn’t be made. Check that there is enough free space.',
    );
    return to;
  }

  /// Throws a [LedgerTrouble] if [backup] can't be one, before anybody is asked for its password.
  static void check(String backup) {
    try {
      checkBackup(backup);
    } on FileSystemException {
      throw const LedgerTrouble(_unread);
    } on FormatException catch (e) {
      throw LedgerTrouble(e.message);
    }
  }

  static const _unread =
      'The backup couldn’t be read. Check that there is enough free space, then try again.';

  /// Opens [backup], and gives the path of the ledger in it and the new key that opens that. It goes on
  /// as a new device, so that nothing added to it gets a number that the phone it is from used too.
  Future<({String path, String key})> open(String backup, String password) async {
    final first = await _empty('opened'), path = p.join(folder, 'ledger'), key = LedgerKey.random();
    final sealedWith = await _apart(
      () => openBackup(backup: backup, password: password, to: first),
      orElse: _unread,
    );
    await _apart(() async {
      final ledger = Ledger.open(first, key: sealedWith);
      try {
        if (ledger.id == null) throw const LedgerTrouble('There is nothing in this backup.');
        Identity.renew(await SodiumInit.init(), ledger);
        ledger.copyTo(path, key: key);
      } finally {
        ledger.close();
      }
    });
    return (path: path, key: key);
  }

  /// Does [work] in another isolate. What the system says of a file is no use to a person, so they hear
  /// [orElse] then.
  static Future<T> _apart<T>(Future<T> Function() work, {String? orElse}) => Isolate.run(() async {
    try {
      return await work();
    } on FileSystemException catch (e, stack) {
      throw orElse == null ? LedgerTrouble.from(e, stack) : LedgerTrouble(orElse);
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    }
  });
}

/// Writes a copy of the ledger as it is now to [path], which only [key] opens.
class CopyLedger extends LedgerChange<void> {
  const CopyLedger(this.path, {required this.key});
  final String path, key;

  @override
  void make(LedgerNow now, void Function(Object) tell) {
    if (now.ledger.id == null) {
      throw const LedgerTrouble(
        'There is nothing in your ledger yet, so there is nothing to save.',
      );
    }
    now.ledger.copyTo(path, key: key);
  }
}
