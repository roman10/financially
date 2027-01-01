import 'package:flutter/foundation.dart';

/// A phone that is paired with this Mac, and the ids of the ledgers that it gets.
///
/// The [name] is the one that the person gave it, or else what it calls itself. [pairedAt] is null if
/// that was before the Mac kept it.
typedef PairedDevice = ({
  String id,
  String name,
  DateTime? lastSync,
  DateTime? pairedAt,
  Set<String> ledgers,
});

/// The phones of this Mac, for the screen that shows them. Get it with
/// `App.of(context).sharing`.
abstract interface class Sharing implements Listenable {
  /// Null until they are known.
  List<PairedDevice>? get devices;

  /// Whether a code is shown, or will be in a moment, or has run out.
  bool get isPairing;

  /// What the QR code says that lets one more device in. Null while there is none.
  String? get code;

  /// Where the phone that scans [code] connects, for a firewall that has to let it through. Null
  /// before the first code.
  int? get port;

  /// Whether codes were shown for long enough, so that there is none until [showNewCode].
  bool get hasCodeRunOut;

  /// The device that has just used the code.
  PairedDevice? get joined;

  /// What the device is called that has just used the code and gave up before it got anything. It
  /// says why itself. Null once another code is asked for, or after [hideCode].
  String? get notJoined;

  /// Whether this Mac has a network that a phone could reach it through. While it has none there is no
  /// [code], and one comes by itself after that.
  bool get isOnNetwork;

  /// What the person can do about something that doesn't work. Null if all is well.
  String? get trouble;

  /// Shows a code until a device used it, until [hideCode], or for a few minutes. It is a new one now
  /// and then. The device gets the ledgers with these ids, or only the open one.
  Future<void> showCode([Set<String>? ledgers]);
  void hideCode();

  /// Shows a code again after they have run out, for the same as before.
  Future<void> showNewCode();

  /// Whether this Mac has no ledger yet and waits for the one of a phone. Then [code] lets that phone
  /// in, and it is in [devices] while its ledger comes. Nothing else can be put into the ledger. It
  /// waits on if [hasCodeRunOut].
  bool get isAwaiting;

  /// Begins to wait for a phone's ledger, or tries again if there was [trouble].
  Future<void> getLedger();

  /// Doesn't wait any longer. The ledger is still empty.
  Future<void> stopAwaiting();

  /// How many bank files of the ledger aren't on this Mac yet.
  int get filesToCome;

  /// Whether a device that was shut out still has the key of what is shared, because changes from
  /// another one are missing. As soon as they are here it is replaced by itself.
  bool get keepsOldKey;

  /// Replaces the key without them. What none of the other devices has is lost.
  Future<void> replaceKey();

  /// The ids of the ledgers that the device with this [id] gets once there is something in them.
  Set<String> promisedTo(String id);

  /// Changes which ledgers a device gets from now on. What it has already it keeps. Those that it was
  /// promised stay so if they are among [ledgers].
  Future<void> give(String id, Set<String> ledgers);

  /// Calls a device [name] on this Mac, whatever it calls itself. An empty one takes that back.
  Future<void> rename(String id, String name);

  /// Shuts a device out, and replaces the keys that it has. Does nothing while [isAwaiting].
  Future<void> remove(String id);
}
