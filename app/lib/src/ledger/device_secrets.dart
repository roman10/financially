import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:views/views.dart';

import '../parts/this_device.dart';

/// What the system keeps secret for the app under the name [service]: the Keychain of an Apple device
/// or the Keystore of an Android one, on this device only. Nothing in it is copied to iCloud or into a
/// backup. On Linux it is the person's keyring, such as that of GNOME or KDE.
///
/// Nothing else in the app talks to the system about secrets. **Each [service] is apart from the
/// others:** the same name in two of them is two secrets, and [deleteAll] leaves the others alone. The
/// keys of all ledgers depend on that, so a system that doesn't do it by itself needs it done here. On Linux
/// `flutter_secure_storage` puts everything of the app into one item, whatever the [service] is, so
/// there the name of each secret begins with it.
///
/// On a Mac it is the person's login Keychain, which all apps share, so [service] has to start with
/// the bundle's id. Never change the [service] or the name of something that a release has kept.
class DeviceSecrets {
  const DeviceSecrets(this.service);
  final String service;

  FlutterSecureStorage get _storage => FlutterSecureStorage(
    // The other keychain needs an app that is signed with a team's certificate.
    mOptions: MacOsOptions(accountName: service, usesDataProtectionKeychain: false),
    iOptions: IOSOptions(
      accountName: service,
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    // Otherwise it would throw everything away when something can't be read, and then the ledger is
    // lost for good.
    aOptions: AndroidOptions(storageNamespace: service, resetOnError: false),
  );

  /// What the system calls the secret with this [name]. A [service] has no slash in it, so none of its
  /// secrets can be taken for those of another.
  String _named(String name) =>
      defaultTargetPlatform == TargetPlatform.linux ? '$service/$name' : name;

  /// Null only if there is none. If the system doesn't say, this throws a [LedgerTrouble] that goes on
  /// with [orElse] after the name of the Keychain or the phone, and so do the others.
  Future<String?> read(String name, {required String orElse}) =>
      _try(() => _storage.read(key: _named(name)), orElse);

  /// Null takes it away.
  Future<void> write(String name, String? value, {required String orElse}) => _try(
    () => value == null
        ? _storage.delete(key: _named(name))
        : _storage.write(key: _named(name), value: value),
    orElse,
  );

  /// Only those of this [service].
  Future<void> deleteAll({required String orElse}) => _try(() async {
    if (defaultTargetPlatform != TargetPlatform.linux) return _storage.deleteAll();
    // That would be all keys of all ledgers.
    for (final name in (await _storage.readAll()).keys) {
      if (name.startsWith(_named(''))) await _storage.delete(key: name);
    }
  }, orElse);

  static Future<T> _try<T>(Future<T> Function() ask, String orElse) async {
    try {
      return await ask();
    } on PlatformException catch (e) {
      final isMissing = defaultTargetPlatform == TargetPlatform.linux && e.code != 'KeyringLocked';
      throw LedgerTrouble(
        '${ThisDevice.theSecrets} $orElse '
        '${isMissing ? 'Check that one is running, such as GNOME Keyring or KWallet, and try again.' : ThisDevice.howToOpenSecrets}',
        details: '$e',
      );
    }
  }
}
