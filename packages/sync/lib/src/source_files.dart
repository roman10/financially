import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:ledger/ledger.dart';

import 'file_store.dart';
import 'log_file.dart' show sealedBytesLimit;
import 'sync_state.dart';
import 'vault.dart';

/// How large a sealed bank file may be that is fetched although the ledger doesn't say its size.
///
/// It is what a device can send in one body, like [sealedBytesLimit]. The importer takes files of any
/// size, so a lower limit could keep a real one from ever arriving. The size in the ledger is what
/// usually decides, see [SourceFiles.fetch]. Without either, whoever has the key could make a phone
/// load as much as the network lets through.
const sealedFileLimit = sealedBytesLimit;

/// The bank files behind the ledger. The log only has their names and SHA-256, so without this,
/// [Ledger.fileBytes] gives nothing on a device that didn't import them itself.
///
/// Each is a sealed file of its own that never changes, so a phone can wait until somebody opens
/// it. Two devices that hold the same file make the same name.
class SourceFiles {
  SourceFiles(this.ledger, this.store, this.key);
  final Ledger ledger;
  final FileStore store;
  final VaultKey key;

  /// Not the SHA-256 itself, because anyone with the same file could then see that it is here.
  String _name(String fileId) => 'file.${key.id}.${key.nameFor(fileId)}';

  /// Sends the files that are here and not in the store, or [most] of them. One that fails doesn't
  /// hold up the others.
  ///
  /// Any device can add a file, also one with something else in it than its name says, and only the
  /// host may replace it. So the host gives its [state], and then this puts such files right. It
  /// reads each file that it didn't write itself once, about [readAtOnce] bytes of them at a time, so
  /// that nobody waits for it.
  Future<({int done, int failed})> send({
    int? most,
    SyncState? state,
    int readAtOnce = 32 * 1024 * 1024,
  }) async {
    final there = <String, List<Stored>>{};
    for (final file in await store.list()) {
      (there[file.name] ??= []).add(file);
    }
    final right = state?.rightFiles ?? const {};
    final failed = <String>{};
    var done = 0, read = 0;

    Future<bool> isRight(String fileId, Stored file) async {
      if (right.contains(file.name) || read >= readAtOnce) return true;
      read += file.size;
      final sealed = await store.get(file.id);
      try {
        if ('${sha256.convert(key.open(file.name, sealed))}' != fileId) return false;
      } on FormatException {
        return false;
      }
      state!.noteRight(file.name);
      return true;
    }

    for (final Item(id: fileId) in ledger.changes.all('file')) {
      if (done + failed.length == most) break;
      final name = _name(fileId);
      final found = there[name] ?? const [];
      if (found.isNotEmpty && state == null) continue;
      final length = ledger.fileSize(fileId);
      if (length == null) continue;
      final size = key.sealedSize(length);
      try {
        final whole = found.where((file) => file.size == size).firstOrNull;
        final isWrong = whole != null && !await isRight(fileId, whole);
        // First, because the right one gets the same id in a folder.
        if (isWrong) await store.delete(whole.id);
        if (whole == null || isWrong) {
          await store.put(name, key.seal(name, ledger.fileBytes(fileId)!));
          state?.noteRight(name);
          done++;
        }
        for (final file in found) {
          if (file.size != size) await store.delete(file.id);
        }
      } on StoreException {
        failed.add(name);
      }
    }
    if (failed.isNotEmpty && state == null) {
      // The host refuses what it has got from somewhere else meanwhile. That counts as done, or
      // whoever sends a few at a time would take it for the end.
      try {
        final now = {for (final file in await store.list()) file.name}.intersection(failed);
        failed.removeAll(now);
        done += now.length;
      } on StoreException {
        // Then they count as failed, and are tried again.
      }
    }
    return (done: done, failed: failed.length);
  }

  /// The bytes of a file, from here or from the store, and keeps them here. Null if neither has it
  /// whole.
  ///
  /// One in the store that hasn't the size that the ledger says isn't even loaded.
  Future<Uint8List?> fetch(String fileId) async =>
      ledger.fileBytes(fileId) ?? await _fetch(fileId, await store.list());

  /// Fetches every file that isn't here, or only those of [ids], so that there are two copies. Those
  /// that failed may not be in the store yet.
  Future<({int done, int failed})> fetchAll([List<String>? ids]) async {
    List<Stored>? listed;
    var done = 0, failed = 0;
    for (final fileId in ids ?? [for (final Item(:id) in ledger.changes.all('file')) id]) {
      if (ledger.hasFile(fileId)) continue;
      try {
        await _fetch(fileId, listed ??= await store.list()) == null ? failed++ : done++;
      } on StoreException {
        failed++;
      }
    }
    return (done: done, failed: failed);
  }

  Future<Uint8List?> _fetch(String fileId, List<Stored> listed) async {
    final name = _name(fileId), length = ledger.changes.get('file', fileId)?.fields['size'];
    // Every import has written it, but it came from another device, so it can be anything.
    final size = length is int && length >= 0 ? key.sealedSize(length) : null;
    for (final file in listed) {
      if (file.name != name || file.size > sealedFileLimit) continue;
      if (size != null && file.size != size) continue;
      try {
        final bytes = key.open(name, await store.get(file.id));
        if (ledger.keepFile(fileId, bytes)) return bytes;
      } on FormatException {
        // Another copy may be whole.
      }
    }
    return null;
  }
}
