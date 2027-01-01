import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:paired_store/paired_store.dart';
import 'package:sync/sync.dart' show StoreException;
import 'package:views/views.dart';

/// What helps against a [Trouble].
enum Fix {
  /// Scanning the code on the Mac again.
  scan,

  /// Another code from the Mac, because this one was used up although it didn't work.
  newCode,

  /// Asking the system for the local network again.
  allow,

  /// The settings of the phone, because the system doesn't ask twice.
  settings,
}

/// Why something with the Mac didn't work, in words for the person.
typedef Trouble = ({String text, Fix? fix});

const Trouble removedTrouble = (
  text:
      'This phone was removed on your computer. Your ledger stays here, but nothing is synced '
      'until you scan the code on your computer again.',
  fix: Fix.scan,
);

/// The ledger is here, and the way to the Mac isn't.
const Trouble lostTrouble = (
  text:
      'This phone isn’t paired with your computer any more. Scan the code on your computer again.',
  fix: Fix.scan,
);

/// The phone is still paired, for other ledgers or for none.
const Trouble notGivenTrouble = (
  text:
      'Your computer doesn’t share this ledger with this phone any more. What is here stays, but '
      'nothing is synced. To change that, open Devices in Pursefolk on your computer.',
  fix: null,
);

/// Thrown for [notGivenTrouble].
class NotGiven implements Exception {
  const NotGiven();
}

const Trouble declinedTrouble = (
  text: 'Nothing was put on that computer. This phone stays as it was.',
  fix: null,
);

const Trouble unfinishedTrouble = (
  text: 'Not everything has come over yet. Leave Pursefolk open on your computer for a while.',
  fix: null,
);

const Trouble noFileTrouble = (
  text: 'Your computer didn’t send this file. Check that Pursefolk is open on it, and try again.',
  fix: null,
);

/// Whether it only means that the Mac isn't there now.
bool isNormal(Object error) => switch (error) {
  LanHostUnavailable() || LanNoWifi() || TimeoutException() => true,
  // The connection broke off, for instance because the Mac went to sleep.
  LanTransferStalled() || LanProtocolError() || StoreException() => true,
  _ => false,
};

/// Whether [wordsFor] knows it, so that nobody has to repair the app.
bool isExpected(Object error) =>
    isNormal(error) ||
    switch (error) {
      NotGiven() ||
      LanPairingExpired() ||
      LanWifiProblem() ||
      FileStoreGone() ||
      FormatException() => true,
      _ => false,
    };

Trouble wordsFor(Object error, {required bool isPairing}) => switch (error) {
  LedgerTrouble(:final message) => (text: message, fix: null),
  NotGiven() => notGivenTrouble,
  FormatException() => otherCodeTrouble,
  LanPairingExpired() => oldCodeTrouble,
  LanAccessRevoked() => isPairing ? oldCodeTrouble : removedTrouble,
  LanNoWifi() => (
    text: 'This phone isn’t on Wi-Fi. Join the network that your computer is on, and try again.',
    fix: null,
  ),
  LanPermissionDenied(:final blocked) => (
    text: 'Pursefolk may not use your local network, so it can’t reach your computer.',
    fix: blocked ? Fix.settings : Fix.allow,
  ),
  LanIdentityMismatch() => (
    text:
        'Another computer answered instead of yours. Check that both are on the same Wi-Fi. If '
        'that doesn’t help, scan the code on your computer again.',
    fix: isPairing ? null : Fix.scan,
  ),
  // An iPhone doesn't say whether it was the person who refused the local network.
  LanHostUnavailable() when defaultTargetPlatform == TargetPlatform.iOS => (
    text: '$_silent If they are, allow the local network for Pursefolk in Settings.',
    fix: Fix.settings,
  ),
  LanHostUnavailable() => (text: _silent, fix: null),
  _ when isNormal(error) => (
    text: 'The connection to your computer broke off. Try again.',
    fix: null,
  ),
  _ => (text: 'Something went wrong in the app, so this wasn’t done. Try again.', fix: null),
};

const Trouble otherCodeTrouble = (
  text:
      'This isn’t a code from Pursefolk. On your computer, open Devices in Pursefolk and choose '
      '“Pair a phone”.',
  fix: null,
);

/// Below a trouble with [Fix.newCode].
const usedCode = 'This code is used up. To try again, scan a new one on your computer.';

const Trouble oldCodeTrouble = (
  text: 'This code is too old. Your computer shows a new one every two minutes, so scan that.',
  fix: null,
);

const _silent =
    'Your computer didn’t answer. Check that it is awake, that Pursefolk is open on it, and that '
    'both are on the same Wi-Fi.';
