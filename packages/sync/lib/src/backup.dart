import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

/// The shortest password that a backup gets. Whoever has the file can try as many as they like.
const shortestBackupPassword = 12;

/// Seals the ledger file [copy], which [key] opens, with a [password] into one new file at [to].
///
/// None of this can change once a version was released:
///
/// | Bytes | |
/// | --- | --- |
/// | 16 | `PURSEFOLK BACKUP` |
/// | 1 | The version, 1 |
/// | 4, 4 | How often Argon2id goes over its memory, and how many bytes that is, the lowest byte first |
/// | 16 | Its salt |
/// | 24 | The header of libsodium's secretstream (XChaCha20-Poly1305) |
/// | The rest | The contents in pieces of 65,536 bytes, each with 17 more. The last one can be shorter |
///
/// The contents are a line of JSON with the key of the ledger file, and then that file. Everything
/// before the header of the stream is sealed in with each piece, so that nobody can change it, and the
/// last piece says that it is the last.
Future<void> sealBackup({
  required String copy,
  required String key,
  required String password,
  required String to,
}) async {
  if (password.runes.length < shortestBackupPassword) {
    throw ArgumentError('The password needs at least $shortestBackupPassword characters.');
  }
  final sodium = await SodiumSumoInit.init(), hash = sodium.crypto.pwhash;
  final start = _Start(
    hash.opsLimitModerate,
    hash.memLimitModerate,
    sodium.randombytes.buf(hash.saltBytes),
  );
  final from = File(copy).openSync(), into = File(to).openSync(mode: FileMode.writeOnly);
  SecureKey? secret;
  try {
    secret = start.keyFrom(sodium, password);
    final line = utf8.encode('${jsonEncode({'key': key})}\n');
    into.writeFromSync(start.bytes);
    final sealed = sodium.crypto.secretStream.pushEx(
      key: secret,
      messageStream: _pieces(from, line, start.bytes),
    );
    await for (final piece in sealed) {
      into.writeFromSync(piece.message);
    }
    into.flushSync();
    if (into.lengthSync() > _Start._mostBytes) {
      throw const FormatException('Your ledger is too large for a backup.');
    }
  } finally {
    secret?.dispose();
    from.closeSync();
    into.closeSync();
  }
}

Stream<SecretStreamPlainMessage> _pieces(
  RandomAccessFile from,
  Uint8List line,
  Uint8List start,
) async* {
  var left = from.lengthSync(), before = line;
  do {
    final read = from.readSync(min(left, _pieceLength - before.length));
    if (read.isEmpty && left > 0) throw const FileSystemException('The copy got shorter');
    left -= read.length;
    yield SecretStreamPlainMessage(
      (BytesBuilder(copy: false)
            ..add(before)
            ..add(read))
          .takeBytes(),
      additionalData: start,
      tag: left == 0 ? SecretStreamMessageTag.finalPush : SecretStreamMessageTag.message,
    );
    before = Uint8List(0);
  } while (left > 0);
}

/// Throws a [FormatException] if the file at [path] can't be a backup that this version opens. It needs
/// no password for that, and says nothing about it.
void checkBackup(String path) {
  final from = File(path).openSync();
  try {
    _Start.read(from);
  } finally {
    from.closeSync();
  }
}

/// Opens what [sealBackup] made, writes the ledger file to [to] and gives the key that opens that.
///
/// Throws a [FormatException] with words for the person. What is at [to] is worth nothing then.
Future<String> openBackup({
  required String backup,
  required String password,
  required String to,
}) async {
  final sodium = await SodiumSumoInit.init(), stream = sodium.crypto.secretStream;
  final from = File(backup).openSync(), into = File(to).openSync(mode: FileMode.writeOnly);
  SecureKey? secret;
  String? key;
  try {
    final start = _Start.read(from);
    secret = start.keyFrom(sodium, password);
    final opened = stream.pullEx(
      key: secret,
      cipherStream: _sealedPieces(from, stream.headerBytes, stream.aBytes, start.bytes),
    );
    await for (final SecretStreamPlainMessage(:message) in opened) {
      if (key != null) {
        into.writeFromSync(message);
        continue;
      }
      final end = message.indexOf(_lineEnd);
      if (end < 0) throw _damaged;
      key = switch (jsonDecode(utf8.decode(message.sublist(0, end)))) {
        {'key': final String key} => key,
        _ => throw _damaged,
      };
      into.writeFromSync(message, end + 1);
    }
    into.flushSync();
    return key ?? (throw _damaged);
  } on SodiumException {
    // Only the first piece can tell whether the password is right.
    throw key != null
        ? _damaged
        : const FormatException(
            'This password doesn’t open the backup. If you’re sure that it’s right, the file is '
            'damaged.',
          );
  } on StreamClosedEarlyException {
    throw _damaged;
  } on StateError {
    // Something comes after the last piece.
    throw _damaged;
  } finally {
    secret?.dispose();
    from.closeSync();
    into.closeSync();
  }
}

Stream<SecretStreamCipherMessage> _sealedPieces(
  RandomAccessFile from,
  int headerBytes,
  int moreBytes,
  Uint8List start,
) async* {
  final header = from.readSync(headerBytes);
  if (header.length < headerBytes) throw _damaged;
  yield SecretStreamCipherMessage(header);
  while (true) {
    final piece = from.readSync(_pieceLength + moreBytes);
    if (piece.isEmpty) return;
    // Cut off within a piece.
    if (piece.length <= moreBytes) throw _damaged;
    yield SecretStreamCipherMessage(piece, additionalData: start);
  }
}

const _pieceLength = 65536, _lineEnd = 10;

const _damaged = FormatException(
  'This backup is damaged or not all there, so nothing was restored. Get the file again, or try '
  'another backup.',
);

/// What a backup begins with. Anybody can read it, and until a password has opened the first piece,
/// anybody can have written it.
class _Start {
  _Start(this.passes, this.memory, this.salt)
    : bytes =
          (BytesBuilder()
                ..add(_name)
                ..addByte(_version)
                ..add(
                  (ByteData(8)
                        ..setUint32(0, passes, Endian.little)
                        ..setUint32(4, memory, Endian.little))
                      .buffer
                      .asUint8List(),
                )
                ..add(salt))
              .takeBytes();

  factory _Start.read(RandomAccessFile from) {
    final bytes = from.readSync(_length), name = _name;
    if (bytes.length <= name.length) throw _other;
    for (final (i, byte) in name.indexed) {
      if (bytes[i] != byte) throw _other;
    }
    if (bytes[name.length] > _version) {
      throw const FormatException(
        'This backup is from a newer version of Pursefolk. Update the app, then try again.',
      );
    }
    if (bytes.length < _length || bytes[name.length] != _version) throw _damaged;
    final limits = ByteData.sublistView(bytes, name.length + 1);
    final passes = limits.getUint32(0, Endian.little), memory = limits.getUint32(4, Endian.little);
    // Otherwise a file could take all memory of the phone, or keep it busy for days.
    if (passes < 1 || passes > _mostPasses || memory < _leastMemory || memory > _mostMemory) {
      throw _damaged;
    }
    if (from.lengthSync() > _mostBytes) throw _damaged;
    return _Start(passes, memory, bytes.sublist(name.length + 9));
  }

  final int passes, memory;
  final Uint8List salt, bytes;

  SecureKey keyFrom(SodiumSumo sodium, String password) {
    try {
      return sodium.crypto.pwhash(
        outLen: sodium.crypto.secretStream.keyBytes,
        password: Int8List.sublistView(utf8.encode(password)),
        salt: salt,
        opsLimit: passes,
        memLimit: memory,
        alg: CryptoPwhashAlgorithm.argon2id13,
      );
    } on SodiumException {
      // The limits are fine, so nothing else can be wrong.
      throw const FormatException(
        'There isn’t enough free memory for this. Close other apps, then try again.',
      );
    }
  }

  static final _name = ascii.encode('PURSEFOLK BACKUP');
  static const _version = 1, _length = 16 + 1 + 8 + 16;

  /// What this version writes is 3 times over 256 MiB. A version that writes more needs another number.
  static const _mostPasses = 10, _leastMemory = 8 << 10, _mostMemory = 256 << 20;

  /// Of a whole backup. `Copies.kt` takes no more either.
  static const _mostBytes = 4 << 30;

  static const _other = FormatException('This file isn’t a backup of Pursefolk. Choose another.');
}
