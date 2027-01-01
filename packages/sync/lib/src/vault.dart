import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:sodium/sodium.dart';

import 'file_store.dart';
import 'format.dart';

/// What a person writes down and keeps away from every device. Whoever has it and can reach the
/// store can read everything, and can shut a device out.
class RecoveryKey {
  RecoveryKey._(this._bytes);
  factory RecoveryKey.make(Sodium sodium) => RecoveryKey._(sodium.randombytes.buf(16));

  /// The one that follows from another [secret] of the person, which it doesn't give away. It has to
  /// be as hard to guess as a key.
  factory RecoveryKey.of(Sodium sodium, String secret) => RecoveryKey._(
    sodium.crypto.genericHash(
      message: utf8.encode('pursefolk recovery key from 1 $secret'),
      outLen: 16,
    ),
  );

  /// Throws a [FormatException] if [text] has a mistake in it.
  factory RecoveryKey.parse(String text) {
    final digits = text.toLowerCase().replaceAll(RegExp('[ -]'), '');
    if (RegExp(r'^[0-9a-f]{36}$').hasMatch(digits)) {
      final key = RecoveryKey._(
        Uint8List.fromList([
          for (var i = 0; i < 32; i += 2) int.parse(digits.substring(i, i + 2), radix: 16),
        ]),
      );
      if (key._digits == digits) return key;
    }
    throw const FormatException(
      'This recovery key has a mistake in it, so check it against what you wrote down.',
    );
  }

  final Uint8List _bytes;

  /// The last four digits only catch mistakes in the others.
  String get _digits => '${_hex(_bytes)}${'${sha256.convert(_bytes)}'.substring(0, 4)}';

  String get text => [for (var i = 0; i < 36; i += 4) _digits.substring(i, i + 4)].join('-');

  SecureKey _key(Sodium sodium) => sodium.secureCopy(
    sodium.crypto.genericHash(
      message: utf8.encode('pursefolk recovery key 1 ${_hex(_bytes)}'),
      outLen: 32,
    ),
  );
}

/// The key that all devices share, until one of them is removed and the rest get the next one.
class VaultKey {
  VaultKey._(this.sodium, this.vault, this.epoch, this.id, this._master)
    : _contents = _derive(sodium, _master, 1),
      _names = _derive(sodium, _master, 2);

  factory VaultKey._make(Sodium sodium, String vault, int epoch) =>
      VaultKey._(sodium, vault, epoch, _randomId(sodium), sodium.crypto.kdf.keygen());

  /// Reads what [text] gave.
  factory VaultKey.parse(Sodium sodium, String text) {
    final json = jsonDecode(text);
    if (json is Map<String, Object?>) {
      checkFormat(json, keys: _keys, version: _keyVersion, ifNewer: _newerKey);
    }
    if (json
        case {
          'vault': final String vault,
          'epoch': final int epoch,
          'id': final String id,
          'key': final String key,
        }
        when epoch > 0 && _id.hasMatch(vault) && _id.hasMatch(id)) {
      return VaultKey._(sodium, vault, epoch, id, _secureCopy(sodium, key));
    }
    throw const FormatException('This isn’t the key of a shared ledger.');
  }

  final Sodium sodium;

  /// Which shared ledger this opens. Later keys of the same one have it too.
  final String vault;

  /// 1 for the first key, and one more for each that replaced another.
  final int epoch;
  final String id;
  final SecureKey _master, _contents, _names;

  static SecureKey _derive(Sodium sodium, SecureKey master, int number) =>
      sodium.crypto.kdf.deriveFromKey(
        masterKey: master,
        context: 'fin-sync',
        subkeyId: BigInt.from(number),
        subkeyLen: 32,
      );

  /// For the keychain, and for a device that is paired. It holds the key itself, so it must never
  /// go anywhere that isn't encrypted.
  String get text => jsonEncode({
    'v': _keyVersion,
    'vault': vault,
    'epoch': epoch,
    'id': id,
    'key': base64Encode(_master.extractBytes()),
  });

  static const _keys = {'v', 'vault', 'epoch', 'id', 'key'};
  static const _keyVersion = 1;
  static const _newerKey = 'This key was made by a newer version of Pursefolk, so update the app.';

  String get _fileName => 'key.$epoch.$id';

  /// [name] is sealed in, so a file that was given another name can't be opened.
  Uint8List seal(String name, Uint8List contents) => _seal(sodium, _contents, name, contents);

  /// What [seal] makes of contents with this [length].
  int sealedSize(int length) {
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    return 1 + aead.nonceBytes + length + aead.aBytes;
  }

  /// Throws a [FormatException] if anyone without the key has made or changed it.
  Uint8List open(String name, Uint8List sealed) => _open(sodium, _contents, name, sealed);

  /// The same name for the same [text] on every device, which tells the store nothing.
  String nameFor(String text) =>
      _hex(sodium.crypto.genericHash(message: utf8.encode(text), outLen: 16, key: _names));

  /// Whether this key counts and [other] doesn't. Of two made at the same time, all devices take
  /// the same one.
  bool _isAfter(int otherEpoch, String otherId) =>
      epoch != otherEpoch ? epoch > otherEpoch : id.compareTo(otherId) < 0;
}

/// Starts a vault in an empty store. Everything in it can be read with [recovery] alone.
Future<VaultKey> startVault(Sodium sodium, FileStore store, RecoveryKey recovery) async {
  if ((await store.list()).any((file) => _keyName.hasMatch(file.name))) {
    throw StateError('There is a ledger here already, so join that one.');
  }
  return _putKey(store, recovery, VaultKey._make(sodium, _randomId(sodium), 1));
}

/// Makes the key that counts from now on instead of [old].
///
/// Only [recovery] can vouch for it. If the old key could, a lost device could shut out the others.
Future<VaultKey> replaceKey(FileStore store, RecoveryKey recovery, VaultKey old) =>
    _putKey(store, recovery, VaultKey._make(old.sodium, old.vault, old.epoch + 1));

Future<VaultKey> _putKey(FileStore store, RecoveryKey recovery, VaultKey key) async {
  final name = key._fileName, secret = recovery._key(key.sodium);
  await store.put(name, _seal(key.sodium, secret, name, utf8.encode(key.text)));
  return key;
}

/// The names of keys that would count instead of [key], if they are real. Only the recovery key can
/// tell.
Set<String> newerKeys(VaultKey key, List<Stored> listed) => {
  for (final file in listed)
    if (_keyName.firstMatch(file.name) case final match?)
      if (match[2] != key.id && !key._isAfter(int.parse(match[1]!), match[2]!)) file.name,
};

/// The key that counts now, for a new device or one that has to catch up. Null if [recovery] opens
/// none of those listed.
Future<VaultKey?> findKey(Sodium sodium, FileStore store, RecoveryKey recovery) async {
  VaultKey? newest;
  final secret = recovery._key(sodium);
  for (final file in await store.list()) {
    final match = _keyName.firstMatch(file.name);
    if (match == null) continue;
    final epoch = int.parse(match[1]!), id = match[2]!;
    if (newest != null && newest._isAfter(epoch, id)) continue;
    final bytes = await store.get(file.id);
    try {
      final key = VaultKey.parse(sodium, utf8.decode(_open(sodium, secret, file.name, bytes)));
      if (key.epoch == epoch && key.id == id) newest = key;
    } on FormatException {
      // Cut short, or made by somebody else.
    }
  }
  return newest;
}

final _keyName = RegExp(r'^key\.([1-9]\d{0,8})\.([0-9a-f]{16})$');

final _id = RegExp(r'^[0-9a-f]{16}$');
String _randomId(Sodium sodium) => _hex(sodium.randombytes.buf(8));

SecureKey _secureCopy(Sodium sodium, String base64) {
  final bytes = base64Decode(base64);
  if (bytes.length != sodium.crypto.kdf.keyBytes) {
    throw const FormatException('The key has the wrong length.');
  }
  return sodium.secureCopy(bytes);
}

String _hex(Uint8List bytes) =>
    [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();

/// The first byte says how the rest is laid out: a nonce, and what XChaCha20-Poly1305 gives.
const _layout = 1;

Uint8List _seal(Sodium sodium, SecureKey key, String name, Uint8List contents) {
  final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
  // 24 random bytes, which is long enough never to come up twice.
  final nonce = sodium.randombytes.buf(aead.nonceBytes);
  final sealed = aead.encrypt(
    message: contents,
    nonce: nonce,
    key: key,
    additionalData: utf8.encode('$_layout $name'),
  );
  return (BytesBuilder(copy: false)
        ..addByte(_layout)
        ..add(nonce)
        ..add(sealed))
      .takeBytes();
}

Uint8List _open(Sodium sodium, SecureKey key, String name, Uint8List sealed) {
  final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
  final start = 1 + aead.nonceBytes;
  if (sealed.length < start + aead.aBytes || sealed.first != _layout) {
    throw const FormatException('It is cut short, or from a newer version of Pursefolk.');
  }
  try {
    return aead.decrypt(
      cipherText: Uint8List.sublistView(sealed, start),
      nonce: Uint8List.sublistView(sealed, 1, start),
      key: key,
      additionalData: utf8.encode('$_layout $name'),
    );
  } on SodiumException {
    throw const FormatException('It was changed, or made with another key.');
  }
}
