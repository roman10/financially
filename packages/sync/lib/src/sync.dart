import 'dart:typed_data';

import 'package:ledger/ledger.dart';

import 'device.dart';
import 'log_file.dart';
import 'file_store.dart';
import 'identity.dart';
import 'vault.dart';

/// The store has a newer key, or claims to. Sync waits until the recovery key settles it, see
/// [Sync.catchUp].
class NewerKeyException implements SyncException {
  @override
  String toString() => 'The key of this shared ledger may have been replaced on another device.';
}

/// The key wasn't replaced, because changes that others made aren't all here. See
/// [Sync.replaceKeys].
class NotAllReadException implements SyncException {
  const NotAllReadException();
  @override
  String toString() => 'Not everything from your other devices could be read yet.';
}

/// The store has parts that this device doesn't remember writing, so it was put back from a backup
/// in a way that [Device.open] couldn't see, or two computers are using one copy.
class CopiedDeviceException implements SyncException {
  @override
  String toString() =>
      'This ledger is a copy that is also used elsewhere, or an old backup, so nothing was sent.';
}

/// This device was never let into the shared ledger that the key opens. See [Device.join].
class NotJoinedException implements SyncException {
  @override
  String toString() => 'This device doesn’t belong to this shared ledger yet, so pair it first.';
}

class SyncReport {
  /// Batches that were new here, and batches that this device added to the store.
  int received = 0, added = 0;

  /// Downloads, uploads and deletions that didn't work. The next sync tries again.
  int failed = 0;

  /// Files that no device with the key has made, or that were cut short, with the reason.
  final damaged = <String, String>{};

  /// For each writer, what is wrong with its parts. It is normal for a moment, because listings can
  /// be old. If it stays, the store has lost or held back something.
  final missing = <String, String>{};

  /// Why the ledger refused the next part of a writer: a [NewerVersionException] or a
  /// [ClockException], for instance. Its later parts wait too.
  final refused = <String, FormatException>{};

  bool get isClean => failed == 0 && damaged.isEmpty && missing.isEmpty && refused.isEmpty;

  @override
  String toString() =>
      'received $received, added $added, failed $failed, damaged $damaged, missing $missing, '
      'refused $refused';
}

/// Brings one device and the store up to date with each other.
///
/// Every step can be cut off and done again: a batch received twice changes nothing, and what is to
/// be sent is saved before it is sent. Only one sync of a device may run at a time.
class Sync {
  Sync(
    this.device,
    this.store,
    this.key, {
    this.mergeAt = 32,
    this.mergeLimit = mergeBytesLimit,
    this.isKeyCurrent = false,
    this.onStep,
  });
  final Device device;
  final FileStore store;
  final VaultKey key;

  /// Whether the device that replaces keys has just said that [key] is the one that counts. Then files
  /// that look like newer keys stop nothing, whoever made them.
  final bool isKeyCurrent;

  /// Called between any two steps, so that a test can stop there.
  final void Function(String step)? onStep;

  /// This many files become one, and so on again, so there are never more than a few dozen.
  final int mergeAt;

  /// What a merged file may come to. A group that would be larger stays as it is, see
  /// [mergeBytesLimit].
  final int mergeLimit;

  Future<SyncReport> run() async {
    if (device.isSyncing) throw StateError('Only one sync of a device may run at a time.');
    device.isSyncing = true;
    try {
      return await _run();
    } finally {
      device.isSyncing = false;
    }
  }

  Future<SyncReport> _run() async {
    if (device.vault != key.vault) throw NotJoinedException();
    device.state.useKey(key.id);
    final report = SyncReport();
    final listed = await store.list();
    if (!isKeyCurrent && newerKeys(key, listed).difference(device.state.notOurs).isNotEmpty) {
      throw NewerKeyException();
    }
    final logs = [
      for (final file in listed)
        if (LogName.parse(file.name) case final name? when name.keyId == key.id) (file, name),
    ];
    await _read(logs, report);
    device.settle();
    onStep?.call('settled');
    final own = device.state.writer, last = device.state.headOf(own).$1;
    if (device.state.writers[own] case (_, final expected) when expected > last) {
      throw CopiedDeviceException();
    }
    if (logs.any((log) => log.$2.writer == own && log.$2.last > last)) {
      throw CopiedDeviceException();
    }
    _write(report);
    onStep?.call('new files saved, not sent');
    device.mark();
    onStep?.call('mark saved');
    await _send(logs, report);
    await _tidy(logs, report);
    return report;
  }

  // ---- Reading

  Future<void> _read(List<(Stored, LogName)> logs, SyncReport report) async {
    final own = device.state.writer;
    final byWriter = <String, List<(Stored, LogName)>>{};
    for (final log in logs) {
      if (log.$2.writer != own) (byWriter[log.$2.writer] ??= []).add(log);
    }
    for (final MapEntry(key: writer, value: files) in byWriter.entries) {
      while (await _readNext(writer, files, report)) {}
    }
    // Also those of which nothing could be read, and nobody has said anything yet.
    final writers = {for (final writer in byWriter.keys) writer: (0, 0), ...device.state.writers};
    for (final MapEntry(key: writer, value: (last, expected)) in writers.entries) {
      if (writer == own) continue;
      final files = [...?byWriter[writer]]..sort((a, b) => a.$2.first.compareTo(b.$2.first));
      var shown = 0;
      for (final (_, name) in files) {
        if (name.first <= shown + 1 && name.last > shown) shown = name.last;
      }
      final goesTo = files.fold(expected, (most, f) => f.$2.last > most ? f.$2.last : most);
      if (last < goesTo) {
        report.missing[writer] = 'read up to $last of $goesTo';
      } else if (shown < last) {
        // This device has it all, but a new one wouldn't get it.
        report.missing[writer] = 'the store only has up to $shown of $last';
      }
    }
  }

  /// Reads one file that has the next part of [writer]. False if there is none that can be used.
  Future<bool> _readNext(String writer, List<(Stored, LogName)> files, SyncReport report) async {
    final (last, hash) = device.state.headOf(writer);
    final next = [
      for (final file in files)
        if (file.$2.first <= last + 1 && file.$2.last > last) file,
    ]..sort((a, b) => b.$2.last.compareTo(a.$2.last));
    for (final (file, name) in next) {
      final Uint8List bytes;
      try {
        bytes = await store.get(file.id);
      } on StoreException {
        report.failed++;
        continue;
      }
      final List<Part> parts;
      try {
        parts = _partsAfter(last, hash, name, openLines(key, name, bytes));
      } on FormatException catch (e) {
        report.damaged['${file.name} (${file.id})'] = e.message;
        continue;
      }
      final List<Batch> batches;
      try {
        batches = [for (final part in parts) ...part.batches];
      } on FormatException catch (e) {
        report.refused[writer] = e;
        return false;
      }
      final Map<String, String> proofs;
      try {
        proofs = {for (final part in parts) ...part.checkedProofs(key.sodium)};
      } on FormatException catch (e) {
        report.damaged['${file.name} (${file.id})'] = e.message;
        continue;
      }
      try {
        report.received += device.receive(batches, proofs);
      } on FormatException catch (e) {
        report.refused[writer] = e;
        return false;
      }
      onStep?.call('batches received, not noted');
      device.state.together(() {
        for (final part in parts) {
          device.state.add(writer, part);
        }
      });
      onStep?.call('file read');
      return true;
    }
    return false;
  }

  List<Part> _partsAfter(int last, String hash, LogName name, List<String> lines) {
    final parts = <Part>[];
    for (final line in lines.skip(last + 1 - name.first)) {
      final part = Part.read(key.sodium, name.writer, line);
      if (part.number != last + 1 || part.after != hash) {
        throw const FormatException('It doesn’t follow what this device wrote before.');
      }
      parts.add(part);
      last = part.number;
      hash = part.hash;
    }
    return parts;
  }

  // ---- Writing

  void _write(SyncReport report) {
    final state = device.state;
    final batches = state.missingFrom(device.ledger);
    device.identity.prove(device.ledger, batches);
    var length = 0;
    final parts = <List<Batch>>[];
    for (final batch in batches) {
      if (parts.isEmpty || length > partLength) {
        parts.add([]);
        length = 0;
      }
      parts.last.add(batch);
      length += batch.toJson().toString().length;
    }
    for (final batches in parts) {
      state.together(() {
        final (last, hash) = state.headOf(state.writer);
        final heads = {
          for (final MapEntry(key: writer, value: (last, _)) in state.writers.entries)
            if (writer != state.writer && last > 0) writer: last,
        };
        final part = Part.make(device.identity, state.writer, last + 1, hash, heads, batches, [
          for (final batch in batches) Identity.proofOf(device.ledger, batch),
        ]);
        state.add(state.writer, part);
        _keep([part.line], part.number, part.number);
        for (var size = mergeAt; part.number % size == 0; size *= mergeAt) {
          _merge(part.number - size + 1, part.number);
        }
      });
      report.added += batches.length;
    }
  }

  void _keep(List<String> lines, int first, int last) => device.state.keep(
    first,
    last,
    sealLines(key, LogName(key.id, device.state.writer, first, last), lines),
  );

  /// Makes the files from [first] to [last] one, unless that would come to more than [mergeLimit].
  ///
  /// A group that is left alone is tried again at no later size, because the one above it holds this
  /// one and would be larger still. That costs a few files in the store and nothing else; a file too
  /// large to open would cost this device every sync it has left.
  void _merge(int first, int last) {
    final lines = [
      for (final (from, to, _) in device.state.files)
        if (from >= first && to <= last)
          ...openLines(
            key,
            LogName(key.id, device.state.writer, from, to),
            device.state.bytesOf(from),
          ),
    ];
    // A newline for each, which is how they are sealed.
    if (lines.fold(lines.length, (all, line) => all + line.length) > mergeLimit) return;
    _keep(lines, first, last);
  }

  /// Sends what the store doesn't list. If the listing was old, the same file is there twice, which
  /// does no harm. With an id made beforehand Google Drive refuses the second.
  Future<void> _send(List<(Stored, LogName)> logs, SyncReport report) async {
    final there = {for (final (file, _) in logs) (file.name, file.size)};
    for (final (first, last, size) in device.state.files) {
      final name = '${LogName(key.id, device.state.writer, first, last)}';
      if (there.contains((name, size))) continue;
      try {
        await store.put(name, device.state.bytesOf(first));
      } on StoreException {
        report.failed++;
      }
      onStep?.call('file sent');
    }
  }

  /// Deletes own files that a merged one replaced, extra copies, and those cut short. A file that
  /// is right must be seen in the store first, by reading it back.
  Future<void> _tidy(List<(Stored, LogName)> logs, SyncReport report) async {
    final own = [
      for (final log in logs)
        if (log.$2.writer == device.state.writer) log,
    ];
    for (final (first, last, size) in device.state.files) {
      final within = [
        for (final (file, name) in own)
          if (name.first >= first && name.last <= last) (file, name),
      ];
      final whole = within
          .where((log) => log.$2.first == first && log.$2.last == last && log.$1.size == size)
          .firstOrNull;
      if (whole == null || within.length == 1) continue;
      try {
        final bytes = await store.get(whole.$1.id), kept = device.state.bytesOf(first);
        final isRight = bytes.length == size && !bytes.indexed.any((b) => kept[b.$1] != b.$2);
        for (final (file, _) in isRight ? within : [whole]) {
          if (isRight == (file.id == whole.$1.id)) continue;
          await store.delete(file.id);
          onStep?.call('old file deleted');
        }
      } on StoreException {
        report.failed++;
      }
    }
  }

  // ---- Removing a device

  /// Shuts out every device that isn't given the new key, and returns that key. The next sync with
  /// it writes everything again. Files of the old key stay in
  /// the store, but nobody reads them.
  ///
  /// The lost device keeps what it has. First take away its access to the store.
  ///
  /// Throws a [NotAllReadException] if something of the old key can't be read. With [evenIfMissing]
  /// it goes on, because the lost device could have seen to that, and would then keep a key that
  /// works. What is left behind is only lost if none of the other devices has it: each sends
  /// everything it has again.
  Future<VaultKey> replaceKeys(RecoveryKey recovery, {bool evenIfMissing = false}) async {
    try {
      final report = await run();
      if (report.failed > 0 || !report.isClean && !evenIfMissing) throw const NotAllReadException();
    } on CopiedDeviceException {
      // Any device can claim that this one wrote more than it did. It has read what there is, and
      // goes on as a new writer.
      if (!evenIfMissing) rethrow;
    }
    return replaceKey(store, recovery, key);
  }

  /// The key to go on with after a [NewerKeyException]. It is the same as before if none of the
  /// newer ones is real, and then sync no longer waits. It never goes back to an older one.
  Future<VaultKey> catchUp(RecoveryKey recovery) async {
    final listed = await store.list();
    final found = await findKey(key.sodium, store, recovery);
    if (found == null || found.vault != key.vault) {
      throw const FormatException('This recovery key belongs to another ledger.');
    }
    device.state.refuse(newerKeys(found, listed));
    return found.id == key.id || found.epoch < key.epoch ? key : found;
  }
}
