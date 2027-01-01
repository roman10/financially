import 'package:views/views.dart' show LedgerTrouble;

import 'device_secrets.dart';

/// Where the key of the ledger is kept.
abstract interface class KeyStore {
  /// Null only if there is none. Throws a [LedgerTrouble] if it isn't known, because then a new key
  /// must not take its place.
  Future<String?> read();
  Future<void> write(String key);

  /// Whatever was encrypted with it can never be read again.
  Future<void> delete();
}

/// Where the keys are kept that a person got for sources of prices, by the id of the source. They
/// are never in the ledger, so they don't go along when it is synced or exported.
abstract interface class SourceKeys {
  Future<String?> read(String sourceId);

  /// Null takes it away.
  Future<void> write(String sourceId, String? key);
}

/// The keys in [DeviceSecrets]. Another Mac needs the recovery key, and the keys for prices again.
class Keychain implements KeyStore {
  /// The key of the [ledger] with that id, or of the one that was there before there could be others.
  const Keychain(this.service, {this.ledger})
    : account = ledger == null ? 'ledger' : 'ledger-$ledger',
      _what = 'the key of your ledger';

  /// Not a key, but the names of the ledgers.
  const Keychain.list(this.service)
    : ledger = null,
      account = 'ledgers',
      _what = 'the list of your ledgers';

  /// The name of the item.
  final String service;
  final String? ledger;

  /// Which item of [service] it is.
  final String account;
  final String _what;

  /// The name for the secrets of sharing, which each ledger has its own of.
  String get sharingService => ledger == null ? service : '$service.$ledger';

  /// The keys for prices, beside the one of the ledger.
  SourceKeys get sourceKeys => _KeychainSourceKeys(this);

  @override
  Future<String?> read() => _read(account, _what);

  @override
  Future<void> write(String key) => _write(account, key, _what);

  @override
  Future<void> delete() => _write(account, null, _what);

  /// [what] is what a person calls it.
  Future<String?> _read(String account, String what) =>
      DeviceSecrets(service).read(account, orElse: 'didn’t give the app $what.');

  Future<void> _write(String account, String? key, String what) =>
      DeviceSecrets(service).write(account, key, orElse: 'didn’t take $what.');
}

class _KeychainSourceKeys implements SourceKeys {
  const _KeychainSourceKeys(this._keychain);
  final Keychain _keychain;

  static const _what = 'your key for prices';

  @override
  Future<String?> read(String sourceId) => _keychain._read('prices-$sourceId', _what);

  @override
  Future<void> write(String sourceId, String? key) =>
      _keychain._write('prices-$sourceId', key, _what);
}

/// Forgets them when the app is closed, for trying something out.
class PassingSourceKeys implements SourceKeys {
  final _keys = <String, String>{};

  @override
  Future<String?> read(String sourceId) async => _keys[sourceId];

  @override
  Future<void> write(String sourceId, String? key) async =>
      key == null ? _keys.remove(sourceId) : _keys[sourceId] = key;
}
