import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';

/// Who a device is: a key pair of its own that signs what it writes, so that no other device can
/// write in its name, even though all of them share the vault's key.
///
/// The device's name in a [Batch] and its writer's name in the store both follow from the public
/// half. So whoever has a signed change can check it alone, wherever it came from, and nobody has to
/// keep a list of keys. The secret half is in the ledger's file, never leaves the device, and is
/// replaced whenever the device takes a new name.
class Identity {
  Identity._(this._sodium, this._public, this._secret);

  factory Identity._from(Sodium sodium, Uint8List seed) {
    final KeyPair(:publicKey, :secretKey) = sodium.crypto.sign.seedKeyPair(sodium.secureCopy(seed));
    return Identity._(sodium, publicKey, secretKey);
  }

  /// The one kept in [ledger]. Null if it has none, as before it was first shared.
  static Identity? of(Sodium sodium, Ledger ledger) {
    if (ledger.local.get(_kind, _id) case {'seed': final String seed}) {
      return Identity._from(sodium, base64Decode(seed));
    }
    return null;
  }

  /// Gives the device of [ledger] a new name with a key of its own. What is there keeps the old one.
  factory Identity.renew(Sodium sodium, Ledger ledger) {
    // Only the key at hand can sign what was made with the old name and wasn't sent yet.
    of(sodium, ledger)?.prove(ledger, ledger.changes.since(const {}));
    final seed = sodium.randombytes.buf(sodium.crypto.sign.seedBytes);
    final identity = Identity._from(sodium, seed);
    ledger.changes.together(() {
      ledger.local.put(_kind, {
        _id: {'seed': base64Encode(seed)},
      }, isShown: false);
      ledger.changes.startAsNewDevice(identity.device);
    });
    return identity;
  }

  static const _kind = 'signing-key', _id = 'this-device', _proofs = 'proof';

  final Sodium _sodium;
  final Uint8List _public;
  final SecureKey _secret;

  /// What this device is called in a [Batch].
  late final String device = _deviceOf(_public);

  /// A new name for a log of this device. Each has one, because a device begins a new log whenever
  /// it is paired.
  String newWriter() {
    final start = _letters(_sodium.randombytes.buf(_writerStart));
    return '$start${_writerEnd(start, _public)}';
  }

  /// Whether [writer] is a name that [newWriter] gave this device.
  bool isWriter(String writer) => _isWriter(writer, _public);

  /// The line that a part with the contents [json] is kept as in the log of [writer].
  String signPart(String writer, String json) => '${_sign(_partMessage(writer, json))} $json';

  /// Signs those of [batches] that nobody has signed yet, and keeps that in [ledger].
  ///
  /// Those made before the ledger was shared have the name of a device without a key. For them this
  /// device vouches: their proof tells who brought them, not who made them.
  void prove(Ledger ledger, Iterable<Batch> batches) {
    ledger.local.put(_proofs, {
      for (final batch in batches)
        if ((batch.device == device || !_hasKey(batch.device)) &&
            ledger.local.get(_proofs, batch.id) == null)
          batch.id: {'by': _sign(_batchMessage(batch))},
    }, isShown: false);
  }

  /// What came with [batch], or what [prove] made. Whoever sends a change on sends this with it.
  static String proofOf(Ledger ledger, Batch batch) =>
      switch (ledger.local.get(_proofs, batch.id)) {
        {'by': final String proof} => proof,
        _ => throw StateError('Nobody has signed the change ${batch.id}.'),
      };

  /// Keeps the proofs that came with changes from other devices.
  static void keep(Ledger ledger, Map<String, String> proofs) => ledger.local.put(_proofs, {
    for (final MapEntry(key: id, value: proof) in proofs.entries)
      if (ledger.local.get(_proofs, id) == null) id: {'by': proof},
  }, isShown: false);

  String _sign(Uint8List message) => base64Encode([
    ..._public,
    ..._sodium.crypto.sign.detached(message: message, secretKey: _secret),
  ]);
}

/// Throws a [FormatException] unless the device that [batch] names has signed it. If that one has no
/// key, any device can have.
void checkBatch(Sodium sodium, Batch batch, String proof) {
  final public = _signerOf(sodium, proof, _batchMessage(batch));
  if (_hasKey(batch.device) && batch.device != _deviceOf(public)) throw _forged;
}

/// The contents of a part's [line] in the log of [writer]. Throws a [FormatException] unless the
/// device that began this log has signed it.
String openPart(Sodium sodium, String writer, String line) {
  final end = line.indexOf(' ');
  if (end < 0) throw _forged;
  final json = line.substring(end + 1);
  final public = _signerOf(sodium, line.substring(0, end), _partMessage(writer, json));
  if (!_isWriter(writer, public)) throw _forged;
  return json;
}

const _forged = FormatException('It wasn’t written by the device that it names.');

/// The public key in [proof], which has signed [message].
Uint8List _signerOf(Sodium sodium, String proof, Uint8List message) {
  final sign = sodium.crypto.sign, bytes = base64Decode(proof);
  if (bytes.length != sign.publicKeyBytes + sign.bytes) throw _forged;
  final public = bytes.sublist(0, sign.publicKeyBytes);
  final isRight = sign.verifyDetached(
    message: message,
    signature: bytes.sublist(sign.publicKeyBytes),
    publicKey: public,
  );
  return isRight ? public : throw _forged;
}

// The first words keep a signature for one thing from counting for another. None of this can change
// once a version was released.

Uint8List _batchMessage(Batch batch) =>
    utf8.encode('pursefolk change 1\n${jsonEncode(_sorted(batch.toJson()))}');

Uint8List _partMessage(String writer, String json) =>
    utf8.encode('pursefolk part 1\n$writer\n$json');

/// The order of keys in an object means nothing, and needn't be the same on another device.
Object? _sorted(Object? json) => switch (json) {
  final Map<String, Object?> map => {
    for (final key in map.keys.toList()..sort()) key: _sorted(map[key]),
  },
  final List<Object?> list => [...list.map(_sorted)],
  _ => json,
};

/// No name that `IdMaker` gives begins with a k, because that would be a time in the far future.
String _deviceOf(Uint8List public) => 'k${_hash('device', '', public, 25)}';
final _keyed = RegExp(r'^k[0-9a-hj-km-np-tv-z]{25}$');
bool _hasKey(String device) => _keyed.hasMatch(device);

const _writerStart = 10;
String _writerEnd(String start, Uint8List public) => _hash('writer', start, public, 16);
bool _isWriter(String writer, Uint8List public) =>
    writer.length == _writerStart + 16 &&
    writer.substring(_writerStart) == _writerEnd(writer.substring(0, _writerStart), public);

String _hash(String what, String start, Uint8List public, int length) => _letters(
  sha256
      .convert(utf8.encode('pursefolk $what 1 $start ${base64Encode(public)}'))
      .bytes
      .take(length),
);

/// Five bits of each byte.
String _letters(Iterable<int> bytes) =>
    bytes.map((byte) => '0123456789abcdefghjkmnpqrstvwxyz'[byte & 31]).join();
