import 'package:ledger/ledger.dart';
import 'package:sync/sync.dart';

/// One for each open ledger that is shared, so that one from a backup is noticed before anything is
/// saved in it, and a sync that finds nothing new doesn't work everything out again.
final _devices = Expando<Device>();

/// The device that [ledger] is on, which [open] opens the first time. It stays open until
/// [closeDeviceOf].
Device deviceOf(Ledger ledger, Device Function() open) {
  final known = _devices[ledger];
  if (known != null) {
    // Unless another process that uses the same file has given it a new name.
    if (known.identity.device == ledger.changes.device) return known;
    closeDeviceOf(ledger);
  }
  return _devices[ledger] = open();
}

/// Has to come before [ledger] is closed. Nothing happens if it isn't shared.
void closeDeviceOf(Ledger ledger) {
  _devices[ledger]?.close();
  _devices[ledger] = null;
}
