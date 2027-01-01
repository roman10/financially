import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';

import 'file_store.dart';
import 'identity.dart';
import 'sync_state.dart';
import 'vault.dart';
import 'welcome.dart';

/// Two ledgers were about to be mixed, and nothing could take them apart again.
class OtherLedgerException implements SyncException {
  @override
  String toString() =>
      'This device has a ledger of its own, which would be mixed with the shared one, so nothing '
      'was joined.';
}

/// The devices would refuse each other's changes. See [ClockException].
class ClocksDifferException implements SyncException {
  const ClocksDifferException() : until = null;
  const ClocksDifferException.madeAhead(DateTime this.until);

  /// If the clock is right now, but was ahead when changes were made: when they'll be accepted.
  final DateTime? until;

  @override
  String toString() => until == null
      ? 'The clocks of the two devices are more than a day apart, so check the date and time on '
            'both.'
      : 'Changes were made here while the clock was far ahead, so other devices can’t take them '
            'yet.';
}

/// A ledger that syncs, and the check that it is still on the same device.
///
/// A ledger that is put back from a backup, or copied to another computer, has the name of the
/// device it came from. Numbers it gives to new batches may have been used already, and then no
/// other device can tell the two apart. So a mark outside the backup says how far this device got.
/// If ledger and mark don't agree, the ledger goes on under a new name.
class Device {
  Device._(this.ledger, this.state, this.identity, this._mark);

  /// Call this right after opening the ledger, each time and before anything is saved in it, from
  /// when it is first shared.
  ///
  /// The file at [statePath] may be backed up. The one at [markPath] must not be: on Android it
  /// belongs in `getNoBackupFilesDir`, and Apple lets a file be excluded.
  factory Device.open(
    Ledger ledger, {
    required Sodium sodium,
    required String statePath,
    required String markPath,
  }) {
    final file = File(markPath), mark = _Mark.read(file);
    // What is in the ledger keeps its old names, and is sent from here if the store lacks it.
    var identity = Identity.of(sodium, ledger);
    if (mark == null ||
        !ledger.changes.goesOnFrom(mark.ledger) ||
        identity?.device != ledger.changes.device) {
      identity = Identity.renew(sodium, ledger);
    }
    final state = SyncState.open(statePath)..newWriter = identity!.newWriter;
    final part = state.headOf(state.writer).$1;
    // It can come from a backup too, and would then use a part's number again.
    if (part > 0 && (mark == null || mark.writer != state.writer || part < mark.part)) {
      state.startAgain();
    } else if (!identity.isWriter(state.writer) || state.hasMoreThan(ledger)) {
      // Everything has to be read again, or what is gone would never come back.
      state.startAgain();
    }
    if (mark?.vault case final vault?) state.vault = vault;
    // Somebody put another ledger in the place of the one that is shared.
    final wasThere = mark?.ledgerId;
    if (wasThere != null && ledger.id != null && !ledger.changes.has(wasThere)) state.vault = null;
    return Device._(ledger, state, identity, file)..mark();
  }

  final Ledger ledger;
  final SyncState state;
  final Identity identity;
  final File _mark;

  /// Set by `Sync`, which can't run twice at once.
  bool isSyncing = false;

  /// The app may have stopped between receiving and settling, so the first sync always settles.
  var _isSettled = false;

  /// The shared ledger that this device belongs to. Null before it shares one.
  String? get vault => state.vault;

  /// Shares the ledger that is here. Only for the device that has just started the vault.
  void startSharing(VaultKey key) => _belongTo(key);

  /// Makes this device one of those that share a ledger. Call it each time it is paired, because
  /// the other device takes it for a new one, and wouldn't let it go on with its old log.
  ///
  /// If the other device is still empty, [movesHere] says that it is to get the ledger of this one.
  /// Only pass it if the person said so, because whoever has that device can then read everything.
  ///
  /// Throws an [OtherLedgerException] if another ledger is here, and a [ClocksDifferException].
  /// Then nothing has changed, so forget the pairing.
  void join(Welcome welcome, {bool movesHere = false, DateTime? now}) {
    const most = ChangeStore.furthestAhead;
    if ((now ?? DateTime.now()).difference(welcome.now).abs() > most) {
      throw const ClocksDifferException();
    }
    final latest = ledger.changes.latestTime;
    if (latest != null && latest.difference(welcome.now) > most) {
      throw ClocksDifferException.madeAhead(latest.subtract(most));
    }
    final isSame = switch (welcome.ledgerId) {
      final id? => ledger.changes.has(id),
      null => movesHere,
    };
    if (ledger.id != null && vault != welcome.key.vault && !isSame) throw OtherLedgerException();
    _belongTo(welcome.key);
  }

  void _belongTo(VaultKey key) {
    state
      ..vault = key.vault
      ..startAgain(key.id);
    mark();
  }

  /// Adds changes with what proves who made them, by id. All or none.
  int receive(List<Batch> batches, Map<String, String> proofs) {
    _isSettled = false;
    return ledger.changes.together(() {
      final added = ledger.receive(batches);
      Identity.keep(ledger, proofs);
      return added;
    });
  }

  void settle() {
    if (!_isSettled) ledger.settle();
    _isSettled = true;
  }

  /// Must be called before anything new leaves this device.
  void mark() => _Mark(
    ledger.changes.mark,
    ledgerId: ledger.id,
    vault: state.vault,
    writer: state.writer,
    part: state.headOf(state.writer).$1,
  ).write(_mark);

  /// The ledger stays open.
  void close() => state.close();
}

/// How far a device got.
class _Mark {
  const _Mark(
    this.ledger, {
    required this.ledgerId,
    required this.vault,
    required this.writer,
    required this.part,
  });
  final DeviceMark ledger;
  final String? ledgerId, vault;
  final String writer;
  final int part;

  /// Null if there is none, or if it is damaged. Then the device goes on under a new name.
  static _Mark? read(File file) {
    if (!file.existsSync()) return null;
    try {
      if (jsonDecode(file.readAsStringSync()) case {
        'device': final String device,
        'batch': final String? latest,
        'ledger': final String? ledgerId,
        'vault': final String? vault,
        'writer': final String writer,
        'part': final int part,
      }) {
        return _Mark(
          (device: device, latest: latest),
          ledgerId: ledgerId,
          vault: vault,
          writer: writer,
          part: part,
        );
      }
    } on FormatException {
      // Not text, or not JSON.
    }
    return null;
  }

  void write(File file) {
    final text = jsonEncode({
      'device': ledger.device,
      'batch': ledger.latest,
      'ledger': ledgerId,
      'vault': vault,
      'writer': writer,
      'part': part,
    });
    if (file.existsSync() && file.readAsStringSync() == text) return;
    File('${file.path}.new')
      ..writeAsStringSync(text, flush: true)
      ..renameSync(file.path);
  }
}
