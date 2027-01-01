import 'dart:convert';

import 'package:sodium/sodium.dart';

import 'format.dart';
import 'vault.dart';

/// What a device is told of a ledger that it may have. It holds the key, so it may only go through an
/// encrypted connection.
class Welcome {
  const Welcome(
    this.key, {
    required this.ledgerId,
    required this.now,
    this.name = '',
    this.kind = '',
  });

  /// Throws a [FormatException] if [text] isn't what [text] gave on the other device.
  factory Welcome.parse(Sodium sodium, String text) => Welcome._from(sodium, jsonDecode(text));

  factory Welcome._from(Sodium sodium, Object? json) {
    if (json is Map<String, Object?>) {
      checkFormat(json, keys: _keys, version: _welcomeVersion, ifNewer: _otherVersion);
    }
    if (json case {
      'key': final String key,
      'ledger': final String? ledgerId,
      'now': final int now,
      'name': final String name,
      'kind': final String kind,
    }) {
      return Welcome(
        VaultKey.parse(sodium, key),
        ledgerId: ledgerId,
        now: DateTime.fromMillisecondsSinceEpoch(now),
        name: name,
        kind: kind,
      );
    }
    throw const FormatException(_otherVersion);
  }

  final VaultKey key;

  /// The `Ledger.id` on the other device. Null if its ledger is empty.
  final String? ledgerId;

  /// The other device's clock, so make a new one each time.
  final DateTime now;

  /// What the person calls the ledger there, and what sort it is. Empty if they haven't said. Another
  /// version can know other kinds.
  final String name, kind;

  String get text => jsonEncode(_json);

  Map<String, Object?> get _json => {
    'v': _welcomeVersion,
    'key': key.text,
    'ledger': ledgerId,
    'now': now.millisecondsSinceEpoch,
    'name': name,
    'kind': kind,
  };

  static const _keys = {'v', 'key', 'ledger', 'now', 'name', 'kind'};
  static const _welcomeVersion = 1;
}

/// All ledgers that a device may have, the one to begin with first. It asks for this each time it
/// syncs, because the person can change it.
class Welcomes {
  const Welcomes(this.ledgers);

  /// Throws a [FormatException] if [text] isn't what [text] gave on the other device.
  factory Welcomes.parse(Sodium sodium, String text) {
    final json = jsonDecode(text);
    if (json is Map<String, Object?>) {
      checkFormat(json, keys: const {'v', 'ledgers'}, version: _version, ifNewer: _otherVersion);
    }
    if (json case {'ledgers': final List<Object?> ledgers}) {
      return Welcomes([for (final ledger in ledgers) Welcome._from(sodium, ledger)]);
    }
    throw const FormatException(_otherVersion);
  }

  final List<Welcome> ledgers;

  /// The one with this [vault]. Null if the device may not have it, or not any more.
  Welcome? of(String vault) => ledgers.where((welcome) => welcome.key.vault == vault).firstOrNull;

  String get text => jsonEncode({
    'v': _version,
    'ledgers': [for (final welcome in ledgers) welcome._json],
  });

  static const _version = 1;
}

const _otherVersion =
    'The other device has another version of Pursefolk, so update both and pair again.';
