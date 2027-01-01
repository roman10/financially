import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:ledger/ledger.dart';
import 'package:sodium/sodium.dart';

import 'format.dart';
import 'identity.dart';
import 'vault.dart';

/// The name of a file with parts [first] to [last] of one writer. The store can read it.
class LogName {
  const LogName(this.keyId, this.writer, this.first, this.last);
  final String keyId, writer;
  final int first, last;

  static final _pattern = RegExp(r'^parts\.([0-9a-f]{16})\.([0-9a-z]{26})\.(\d{1,9})-(\d{1,9})$');

  static LogName? parse(String name) {
    final match = _pattern.firstMatch(name);
    if (match == null) return null;
    return LogName(match[1]!, match[2]!, int.parse(match[3]!), int.parse(match[4]!));
  }

  @override
  String toString() => 'parts.$keyId.$writer.$first-$last';
}

/// What one writer added in one go, as the line it is kept as: a signature, and JSON.
///
/// The signature is of the device whose log it is, see [Identity]. Each change has one of its own
/// beside it, from the device that made it, because a log can also have changes of other devices, as
/// after a key was replaced or a new Mac got its ledger from a phone.
///
/// Each part names the one before it by its hash, so none can be left out, swapped or replaced. It
/// also says how far the writer had read every other one, so a device that is new can notice that
/// the store is holding something back.
class Part {
  Part._(this.line, this.number, this.after, this.heads, this._batches, this._proofs);

  /// [proofs] has one for each of [batches].
  factory Part.make(
    Identity identity,
    String writer,
    int number,
    String after,
    Map<String, int> heads,
    List<Batch> batches,
    List<String> proofs,
  ) {
    final json = jsonEncode({
      'v': _partVersion,
      'part': number,
      'after': after,
      'heads': heads,
      'batches': [for (final batch in batches) batch.toJson()],
      'proofs': proofs,
    });
    return Part._parse(identity.signPart(writer, json), json);
  }

  /// Throws a [FormatException] if [line] isn't from the log of [writer].
  factory Part.read(Sodium sodium, String writer, String line) =>
      Part._parse(line, openPart(sodium, writer, line));

  factory Part._parse(String line, String text) {
    final json = jsonDecode(text);
    if (json is Map<String, Object?>) {
      checkFormat(json, keys: _keys, version: _partVersion, ifNewer: _newerPart);
    }
    if (json
        case {
          'part': final int number,
          'after': final String after,
          'heads': final Map<String, Object?> heads,
          'batches': final List<Object?> batches,
          'proofs': final List<Object?> proofs,
        }
        when heads.values.every((last) => last is int) &&
            proofs.length == batches.length &&
            proofs.every((proof) => proof is String)) {
      return Part._(line, number, after, heads.cast(), [
        for (final batch in batches)
          batch is Map<String, Object?>
              ? batch
              : throw const FormatException('A change in it is damaged.'),
      ], proofs.cast());
    }
    throw const FormatException('A part of it is missing.');
  }

  final String line;
  final int number;
  final String after;
  final Map<String, int> heads;
  final List<Map<String, Object?>> _batches;
  final List<String> _proofs;

  String get hash => '${sha256.convert(utf8.encode(line))}';

  /// Throws a [NewerVersionException] if a newer version of the app made one of them.
  List<Batch> get batches => [for (final batch in _batches) Batch.fromJson(batch)];

  /// For each of [batches], by id, what proves who made it. Throws a [FormatException] if one doesn't.
  Map<String, String> checkedProofs(Sodium sodium) => {
    for (final (i, batch) in batches.indexed)
      batch.id: () {
        checkBatch(sodium, batch, _proofs[i]);
        return _proofs[i];
      }(),
  };

  static const _keys = {'v', 'part', 'after', 'heads', 'batches', 'proofs'};
  static const _partVersion = 1;
  static const _newerPart = 'A part of it is from a newer version of Pursefolk, so update the app.';
}

const _version = 'pursefolk log 1';

/// A writer puts batches in a part until it holds this much, and starts another, so only the one
/// batch that crossed it can make a part larger. [Sync] splits by it.
const partLength = 4000000;

/// The most a part may open to: sixteen parts' worth, which leaves room for a very large import
/// arriving as a single batch, and still refuses what no writer of this version could have made.
const partBytesLimit = partLength * 16;

/// The most a sealed file may be. A device may not send more than this in one body, so a larger
/// file could never be shared anyway, and the store is not asked to open it.
const sealedBytesLimit = 128 * 1024 * 1024;

/// The most a whole file may open to, however many parts its name claims: no more than a device may
/// send it as, so packing it gains nothing at all. [Sync] keeps the files it writes far below this
/// by leaving a group unmerged once it would come to more than [mergeBytesLimit].
const logBytesLimit = sealedBytesLimit;

/// The most a merged file may come to.
///
/// Files merge at 32 parts, then 1024, then 32768, and the largest would hold a writer's whole
/// history. A device opens its own files to merge them and to send them on, so one that grew past
/// what any device may open could never be read again — by the writer least of all. A group that
/// would come to more than this is left as it is instead: a few more files in the store, which is
/// all that merging was saving, and never a file that nothing can read. The spike measured 3,000
/// changes in 2.39 MB, so this is thousands of syncs' worth.
const mergeBytesLimit = 32 * 1024 * 1024;

Uint8List sealLines(VaultKey key, LogName name, List<String> lines) => key.seal(
  '$name',
  Uint8List.fromList(gzip.encode(utf8.encode([_version, ...lines].join('\n')))),
);

List<String> openLines(VaultKey key, LogName name, Uint8List sealed) {
  if (sealed.length > sealedBytesLimit) {
    throw const FormatException('It is larger than a device may send, so nothing opened it.');
  }
  final [version, ...lines] = utf8
      .decode(
        _unzip(
          key.open('$name', sealed),
          min(logBytesLimit, (name.last - name.first + 1) * partBytesLimit),
        ),
      )
      .split('\n');
  if (version != _version) {
    throw const FormatException('It is from a newer version of Pursefolk, so update the app.');
  }
  if (lines.length != name.last - name.first + 1) {
    throw const FormatException('Its name doesn’t fit what is in it.');
  }
  return lines;
}

/// Unzips at most [limit] bytes and throws rather than fill memory with what a small file claims to
/// hold. gzip packs a thousand times over, so a file small enough to send can open to more than any
/// device has room for, and the file stays in the store for every other device to choke on too.
Uint8List _unzip(Uint8List zipped, int limit) {
  final bounded = _Bounded(limit);
  gzip.decoder.startChunkedConversion(bounded)
    ..add(zipped)
    ..close();
  return bounded.bytes.takeBytes();
}

class _Bounded implements Sink<List<int>> {
  _Bounded(this._limit);
  final int _limit;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> more) {
    if (bytes.length + more.length > _limit) {
      throw const FormatException('It opens to more than a shared log file may hold.');
    }
    bytes.add(more);
  }

  @override
  void close() {}
}
