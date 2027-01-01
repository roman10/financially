import 'dart:isolate';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';

import '../files/held.dart';
import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import 'device_of.dart';
import 'lent_store.dart';
import 'sharing.dart';

/// Where a phone keeps what belongs to syncing.
class JoinedFiles {
  const JoinedFiles({required this.folder, required this.unsaved});
  final String folder;

  /// Must not be in a backup, see [Device.open].
  final String unsaved;

  String get state => p.join(folder, 'sync.sqlite');
  String get mark => p.join(unsaved, 'mark.json');

  Device _of(Ledger ledger, Sodium sodium) =>
      deviceOf(ledger, () => Device.open(ledger, sodium: sodium, statePath: state, markPath: mark));
}

/// What a phone finds when it opens its ledger. [ledgerId] is the `Ledger.id`, null if it is empty.
typedef Joined = ({String? vault, String? ledgerId});

/// Has to be the first change after a phone's ledger was opened, each time. See [Device.open].
class OpenJoined extends LedgerChange<Joined> {
  const OpenJoined(this.files);
  final JoinedFiles files;

  @override
  Future<Joined> make(LedgerNow now, void Function(Object) tell) async =>
      (vault: files._of(now.ledger, await _sodium).vault, ledgerId: now.ledger.id);
}

/// The `Ledger.id` now. Null while it is empty.
class LedgerIdQuery extends LedgerQuery<String?> {
  const LedgerIdQuery();

  @override
  String? answer(LedgerNow now) => now.ledger.id;
}

/// Has to be the last one before it is closed.
class CloseJoined extends LedgerChange<void> {
  const CloseJoined();

  @override
  void make(LedgerNow now, void Function(Object) tell) => closeDeviceOf(now.ledger);
}

/// Makes the phone one of the devices that share the ledger, each time it is paired. If it throws,
/// nothing has changed.
class JoinShared extends LedgerChange<SharedLedger> {
  const JoinShared(this.files, this.welcome, {this.movesHere = false});
  final JoinedFiles files;

  /// Whether the person said that the ledger of this phone goes to a Mac that has none.
  final bool movesHere;

  /// A [Welcome.text].
  final String welcome;

  @override
  Future<SharedLedger> make(LedgerNow now, void Function(Object) tell) async {
    final welcome = Welcome.parse(await _sodium, this.welcome);
    // A Mac that has no ledger gets this one.
    final ledgerId = welcome.ledgerId ?? now.ledger.id;
    if (ledgerId == null) {
      throw const LedgerTrouble(
        'Your computer waits for a ledger, and there is none on this phone. Cancel that on your '
        'computer, and import or add something there first.',
      );
    }
    try {
      files._of(now.ledger, welcome.key.sodium).join(welcome, movesHere: movesHere);
    } on ClocksDifferException catch (e) {
      throw LedgerTrouble(
        e.until == null
            ? 'The clocks of this phone and your computer are more than a day apart. Check the '
                  'date and time on both, then scan the code again.'
            : 'Something was added on this phone while its clock was far ahead, so your computer '
                  'can’t take it yet. Check the date and time, and try again after '
                  '${_dayOf(e.until!).full}.',
      );
    } on OtherLedgerException {
      throw const LedgerTrouble(
        'This phone already has another ledger, and the two would be mixed. To use this one '
        'instead, delete Pursefolk from the phone, install it again and scan the code. What was '
        'only on this phone is then lost.',
      );
    }
    return SharedLedger(key: welcome.key.text, ledgerId: ledgerId);
  }
}

/// How a phone's sync went.
class PhoneNews extends SyncNews {
  const PhoneNews({
    required super.received,
    required super.sent,
    super.trouble,
    super.isWhole,
    this.needsCode = false,
  });

  /// Whether only scanning the Mac's code again helps.
  final bool needsCode;
}

/// Brings the phone's ledger and the files on the Mac up to date with each other.
class SyncWithHost extends LedgerChange<PhoneNews> {
  const SyncWithHost(this.files, this.shared, this.store, {this.clock});
  final JoinedFiles files;

  /// With the key that the Mac has just given, because only the Mac replaces it.
  final SharedLedger shared;

  /// See [lend].
  final SendPort store;

  /// What time it is on the Mac, if it said so.
  final DateTime? clock;

  @override
  bool get waitsForOthers => true;

  @override
  Future<PhoneNews> make(LedgerNow now, void Function(Object) tell) async {
    final key = VaultKey.parse(await _sodium, shared.key),
        device = files._of(now.ledger, key.sodium);
    try {
      if (device.vault != key.vault) {
        // It forgot, for instance because only the ledger came from a backup.
        device.join(Welcome(key, ledgerId: shared.ledgerId, now: clock ?? DateTime.now()));
      }
      return _newsOf(await Sync(device, BorrowedStore(store), key, isKeyCurrent: true).run());
    } on StoreException {
      // The connection broke off halfway, so the next sync goes on.
      return const PhoneNews(received: 0, sent: 0, isWhole: false);
    } on SyncException catch (e) {
      return PhoneNews(
        received: 0,
        sent: 0,
        trouble: _wordsFor(e),
        isWhole: false,
        needsCode: true,
      );
    }
  }

  static PhoneNews _newsOf(SyncReport report) {
    final SyncReport(:received, :added, :failed, :refused, :missing, :damaged) = report;
    final isTooNew = refused.values.any((why) => why is NewerVersionException);
    return PhoneNews(
      received: received,
      sent: added,
      isWhole: failed == 0 && refused.isEmpty && missing.isEmpty && damaged.isEmpty,
      trouble: refused.values.any((why) => why is ClockException)
          ? 'Changes arrived that seem to be from the future, so they can’t be added yet. Check '
                'the date and time on this phone and on your computer.'
          : isTooNew
          ? 'Your computer has a newer version of Pursefolk. Update it on this phone too.'
          : refused.values.firstOrNull?.message,
    );
  }

  static String _wordsFor(SyncException e) => switch (e) {
    OtherLedgerException() =>
      'This phone has another ledger than your computer now, so nothing was synced.',
    ClocksDifferException() =>
      'The clock of this phone was wrong when something was added. Check the date and time, then '
          'scan the code on your computer again.',
    _ =>
      'This phone and your computer have lost track of each other. Scan the code on your '
          'computer again.',
  };
}

/// Gets the bank file that somebody opens from the Mac, unless it is here. False if it didn't come.
class FetchFile extends LedgerChange<bool> {
  const FetchFile(this.fileId, this.shared, this.store);
  final String fileId;
  final SharedLedger shared;

  /// See [lend].
  final SendPort store;

  @override
  bool get waitsForOthers => true;

  @override
  Future<bool> make(LedgerNow now, void Function(Object) tell) async {
    final key = VaultKey.parse(await _sodium, shared.key);
    try {
      return await SourceFiles(now.ledger, BorrowedStore(store), key).fetch(fileId) != null;
    } on StoreException {
      return false;
    }
  }
}

/// How many bank files there are and how many of them are here, too.
typedef FilesHere = ({int here, int all, List<String> missing});

/// Which bank files aren't here yet, the newest first, because those are opened most.
class FilesHereQuery extends LedgerQuery<FilesHere> {
  const FilesHereQuery();

  @override
  FilesHere answer(LedgerNow now) {
    // The phone asks this before it shows anything, so nothing may be worked out for it.
    final files = now.ledger.changes.all('file'), months = monthsOfFiles(now.ledger);
    String monthOf(String id) => months[id] ?? '';
    final missing =
        [
          for (final Item(:id) in files)
            if (!now.ledger.hasFile(id)) id,
        ]..sort((a, b) {
          final byMonth = monthOf(b).compareTo(monthOf(a));
          return byMonth != 0 ? byMonth : a.compareTo(b);
        });
    return (here: files.length - missing.length, all: files.length, missing: missing);
  }
}

/// Gets some bank files from the Mac over one connection. Ask a [FilesHereQuery] which of them came.
class FetchFiles extends LedgerChange<void> {
  const FetchFiles(this.fileIds, this.shared, this.store);
  final List<String> fileIds;
  final SharedLedger shared;

  /// See [lend].
  final SendPort store;

  @override
  bool get waitsForOthers => true;

  @override
  Future<void> make(LedgerNow now, void Function(Object) tell) async {
    final key = VaultKey.parse(await _sodium, shared.key);
    await SourceFiles(now.ledger, BorrowedStore(store), key).fetchAll(fileIds);
  }
}

/// Sends some of the bank files that a Mac lacks after it got its ledger from this phone. False if
/// there may be more.
class SendFiles extends LedgerChange<bool> {
  const SendFiles(this.shared, this.store, {required this.most});
  final SharedLedger shared;

  /// See [lend].
  final SendPort store;

  /// So few at a time that it soon stops when the app is closed.
  final int most;

  @override
  bool get waitsForOthers => true;

  @override
  Future<bool> make(LedgerNow now, void Function(Object) tell) async {
    final key = VaultKey.parse(await _sodium, shared.key);
    final (:done, :failed) = await SourceFiles(
      now.ledger,
      BorrowedStore(store),
      key,
    ).send(most: most);
    if (failed > 0) {
      throw const LedgerTrouble('Not every bank file could be sent to your computer.');
    }
    return done < most;
  }
}

Day _dayOf(DateTime at) => Day(at.year, at.month, at.day);

final Future<Sodium> _sodium = Future.value(SodiumInit.init());
