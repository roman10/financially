import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';

import '../ledger/awaiting.dart';
import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import 'device_of.dart';

/// Where the host of a shared ledger keeps what belongs to sharing, next to the ledger itself.
class SharingFiles {
  const SharingFiles(this.folder);
  final String folder;

  /// The sealed files, which paired devices can reach.
  String get sealed => p.join(folder, 'shared');

  /// Whose log is whose. Paired devices can't see it.
  String get owners => p.join(folder, 'owners.json');

  /// Must not be in a backup, see [Device.open].
  String get unsaved => p.join(folder, 'this-device');

  /// Says which vault the ledger here came from, if a phone gave it. See [ReceiveLedger].
  File get _source => File(p.join(unsaved, 'ledger-from'));
  bool _isFrom(VaultKey key) => _source.existsSync() && _source.readAsStringSync() == key.vault;

  /// One of those that share the ledger of [shared].
  Device _sharedOf(Ledger ledger, SharedLedger shared, VaultKey key) {
    final device = _of(ledger, key.sodium);
    if (device.vault != key.vault) {
      // It forgot, for instance because only the ledger came from a backup.
      device.join(Welcome(key, ledgerId: shared.ledgerId, now: DateTime.now()));
    }
    return device;
  }

  Device _of(Ledger ledger, Sodium sodium) => deviceOf(ledger, () {
    Directory(unsaved).createSync(recursive: true);
    return Device.open(
      ledger,
      sodium: sodium,
      statePath: p.join(folder, 'sync.sqlite'),
      markPath: p.join(unsaved, 'mark.json'),
    );
  });
}

/// What the host has to keep in its Keychain to go on sharing.
class SharedLedger {
  const SharedLedger({required this.key, required this.ledgerId});

  /// A [VaultKey.text], which opens everything that is shared.
  final String key;

  /// The ledger that was shared, so that another one that takes its place is never mixed with it.
  /// Null while the host is empty and waits for the ledger of a phone.
  final String? ledgerId;
}

/// Begins to share the ledger. If it is shared already, this only finds the key again, so it can be
/// asked for whenever a device is to be paired.
class StartSharing extends LedgerChange<SharedLedger> {
  const StartSharing(this.files, {required this.ledgerKey, this.awaitsLedger = false});
  final SharingFiles files;

  /// The key that the ledger itself is encrypted with. The recovery key of what is shared follows
  /// from it, so a person never has two. Null for a ledger to try things with.
  final String? ledgerKey;

  /// Whether the ledger is still empty and a phone is to fill it. From then on nothing else can be
  /// put into it, until [ReceiveLedger] or [StopAwaiting].
  final bool awaitsLedger;

  @override
  bool get worksWhileAwaiting => true;

  @override
  Future<SharedLedger> make(LedgerNow now, void Function(Object) tell) => _inWords(() async {
    final ledgerId = now.ledger.id;
    if (awaitsLedger) {
      if (ledgerId != null) {
        throw const LedgerTrouble(
          'There is something in your ledger on this computer already, and the two would be mixed.',
        );
      }
      setAwaiting(now.ledger, isOn: true);
    } else if (ledgerId == null) {
      throw const LedgerTrouble('Your ledger is still empty, so import or add something first.');
    }
    final sodium = await _sodium, store = FolderStore(files.sealed);
    final recovery = _recoveryOf(sodium, ledgerKey);
    final device = files._of(now.ledger, sodium);
    final old = await findKey(sodium, store, recovery);
    if (old != null && old.vault == device.vault) {
      return SharedLedger(key: old.text, ledgerId: ledgerId);
    }
    await _putAside();
    final key = await startVault(sodium, store, recovery);
    device.startSharing(key);
    return SharedLedger(key: key.text, ledgerId: ledgerId);
  });

  /// What nobody has the key of any more, or what belongs to another ledger. It is only kept in case
  /// somebody finds out more, since each device holds all that it wrote.
  Future<void> _putAside() async {
    final sealed = Directory(files.sealed);
    if (!await sealed.exists()) return;
    await sealed.rename('${files.sealed}-until-${DateTime.now().millisecondsSinceEpoch}');
  }
}

/// Goes on sharing after a restart. It has to be the first change after a ledger was opened, because
/// it notices one that was put back from a backup, see [Device.open]. It is quick, and [SyncShared]
/// can then wait until the person sees something.
class OpenShared extends LedgerChange<void> {
  const OpenShared(this.files);
  final SharingFiles files;

  @override
  Future<void> make(LedgerNow now, void Function(Object) tell) async {
    files._of(now.ledger, await _sodium);
  }
}

/// Goes on waiting for a phone's ledger after a restart. Has to be the first change, see
/// [Device.open]. False if there is another ledger by now, so that nothing should be waited for.
class GoOnAwaiting extends LedgerChange<bool> {
  const GoOnAwaiting(this.files, this.shared);
  final SharingFiles files;
  final SharedLedger shared;

  @override
  Future<bool> make(LedgerNow now, void Function(Object) tell) async {
    final key = VaultKey.parse(await _sodium, shared.key);
    files._of(now.ledger, key.sodium);
    final isAwaiting = now.ledger.id == null || files._isFrom(key);
    setAwaiting(now.ledger, isOn: isAwaiting);
    return isAwaiting;
  }
}

/// What came of a [ReceiveLedger].
typedef Received = ({String? ledgerId, String? trouble});

/// Takes the ledger that a phone has put into the sealed files of this empty host. Call it once the
/// phone said that all of it is there.
///
/// Until then nothing of it is in the ledger, so waiting can be stopped at any time. After it, this
/// is a shared ledger like any other.
class ReceiveLedger extends LedgerChange<Received> {
  const ReceiveLedger(this.files, this.shared);
  final SharingFiles files;
  final SharedLedger shared;

  @override
  bool get worksWhileAwaiting => true;

  @override
  Future<Received> make(LedgerNow now, void Function(Object) tell) => _inWords(() async {
    final ledger = now.ledger, key = VaultKey.parse(await _sodium, shared.key);
    final device = files._of(ledger, key.sodium);
    if (ledger.id != null && !files._isFrom(key)) {
      // The lock should have prevented it, but nothing takes two mixed ledgers apart.
      throw const LedgerTrouble(
        'Something else was put into the ledger on this computer, so the one from your phone '
        'wasn’t added to it.',
      );
    }
    // Now it is empty. If the app stops halfway, this says that what is here may be gone on with.
    files._source.writeAsStringSync(key.vault, flush: true);
    if (device.vault != key.vault) {
      device.join(Welcome(key, ledgerId: ledger.id, now: DateTime.now()));
    }
    // Only this host has made a key for it so far.
    final report = await Sync(device, FolderStore(files.sealed), key, isKeyCurrent: true).run();
    if (ledger.id != null) setAwaiting(ledger, isOn: false);
    return (ledgerId: ledger.id, trouble: SyncShared._trouble(report, 0));
  });
}

/// Lets the ledger be used without a phone's. With [started], what [StartSharing] gave, everything
/// that a phone has sent is thrown away. The phone still has it.
class StopAwaiting extends LedgerChange<void> {
  const StopAwaiting(this.files, {this.started});
  final SharingFiles files;
  final SharedLedger? started;

  @override
  bool get worksWhileAwaiting => true;

  @override
  Future<void> make(LedgerNow now, void Function(Object) tell) async {
    setAwaiting(now.ledger, isOn: false);
    if (started == null || now.ledger.id != null) return;
    try {
      await Directory(files.sealed).delete(recursive: true);
    } on FileSystemException {
      // [StartSharing] puts aside what is left.
    }
  }
}

/// How many bank files of the ledger aren't on this computer.
class FilesToComeQuery extends LedgerQuery<int> {
  const FilesToComeQuery();

  @override
  int answer(LedgerNow now) =>
      now.ledger.changes.all('file').where((file) => !now.ledger.hasFile(file.id)).length;
}

/// How a sync went, for the person.
class SyncNews {
  const SyncNews({
    required this.received,
    required this.sent,
    this.trouble,
    this.isWhole = true,
    this.isKeyInDoubt = false,
  });

  /// Batches that were new here, and batches that others can get now.
  final int received, sent;

  /// What the person can do about something that didn't work. Null if all is well.
  final String? trouble;

  /// Whether everything went over. If not, the next sync goes on.
  final bool isWhole;

  /// Whether nothing was done, because there may be a newer key. [SettleKey] finds out.
  final bool isKeyInDoubt;
}

/// Brings the ledger and the sealed files on this computer up to date with each other.
///
/// It has to be the first change after a ledger was opened, unless [OpenShared] was.
class SyncShared extends LedgerChange<SyncNews> {
  const SyncShared(this.files, this.shared);
  final SharingFiles files;
  final SharedLedger shared;

  @override
  Future<SyncNews> make(LedgerNow now, void Function(Object) tell) => _inWords(() async {
    // What a phone gives to an empty host only comes in through [ReceiveLedger].
    if (shared.ledgerId == null) throw StateError('The ledger isn’t here yet.');
    final key = VaultKey.parse(await _sodium, shared.key), store = FolderStore(files.sealed);
    final device = files._sharedOf(now.ledger, shared, key);
    try {
      final report = await Sync(device, store, key).run();
      final source = SourceFiles(now.ledger, store, key);
      final sent = await source.send(state: device.state);
      await source.fetchAll();
      return SyncNews(
        received: report.received,
        sent: report.added,
        trouble: _trouble(report, sent.failed),
        isWhole: report.isClean,
      );
    } on NewerKeyException {
      return const SyncNews(received: 0, sent: 0, isWhole: false, isKeyInDoubt: true);
    }
  });

  static String? _trouble(SyncReport report, int unsent) => switch (report) {
    SyncReport(:final refused) when refused.values.any((why) => why is ClockException) =>
      'A device made changes while its clock was wrong, so they can’t be added yet. Check the date '
          'and time on all your devices.',
    SyncReport(:final refused) when refused.isNotEmpty => refused.values.first.message,
    SyncReport(:final failed) when failed + unsent > 0 =>
      'Not everything could be saved for your other devices, so check that the disk isn’t full.',
    SyncReport(:final missing, :final damaged) when missing.isNotEmpty || damaged.isNotEmpty =>
      'Some changes from another device aren’t all here yet. Open Pursefolk on it.',
    _ => null,
  };
}

/// Finds out which key of the shared ledger counts, and with [replaces] makes a new one, so that
/// devices that were shut out have none that opens what comes from now on.
///
/// The host does this alone: the recovery key follows from the key of the ledger, so nobody has to
/// type it. Keep the key that this gives before anything else, then let other devices have it, and sync
/// with it.
class SettleKey extends LedgerChange<SharedLedger> {
  const SettleKey(
    this.files,
    this.shared, {
    required this.ledgerKey,
    this.replaces = false,
    this.evenIfMissing = false,
  });
  final SharingFiles files;
  final SharedLedger shared;

  /// See [StartSharing.ledgerKey].
  final String? ledgerKey;
  final bool replaces;

  /// See [Sync.replaceKeys]. Only if the person said so.
  final bool evenIfMissing;

  @override
  Future<SharedLedger> make(LedgerNow now, void Function(Object) tell) => _inWords(() async {
    final sodium = await _sodium, store = FolderStore(files.sealed);
    final recovery = _recoveryOf(sodium, ledgerKey);
    var key = VaultKey.parse(sodium, shared.key);
    final device = files._sharedOf(now.ledger, shared, key);
    final before = key;
    try {
      key = await Sync(device, store, key).catchUp(recovery);
    } on FormatException {
      throw const LedgerTrouble(
        'What this computer shares can’t be opened with the key of your ledger any more. Pair your '
        'phones again.',
      );
    }
    if (key.id != before.id) {
      // The app stopped before anyone heard of this key, so others may have gone on with the old one.
      try {
        await Sync(device, store, before, isKeyCurrent: true).run();
      } on SyncException {
        // What is left there comes again from whoever wrote it.
      }
    }
    if (replaces) {
      key = await Sync(device, store, key).replaceKeys(recovery, evenIfMissing: evenIfMissing);
    }
    return SharedLedger(key: key.text, ledgerId: shared.ledgerId);
  });
}

/// Anyone can read a ledger to try things with, so what it shares needs no secret either.
RecoveryKey _recoveryOf(Sodium sodium, String? ledgerKey) =>
    RecoveryKey.of(sodium, ledgerKey ?? 'trial');

/// One for each isolate.
final Future<Sodium> _sodium = Future.value(SodiumInit.init());

Future<T> _inWords<T>(Future<T> Function() body) async {
  try {
    return await body();
  } on SyncException catch (e) {
    throw LedgerTrouble('$e');
  }
}
