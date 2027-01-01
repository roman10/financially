import 'dart:convert';
import 'dart:io';

import 'package:paired_store/paired_store.dart';
import 'package:path/path.dart' as p;
import 'package:sync/sync.dart';

/// What paired devices may do with the files of one ledger that the host shares with them.
///
/// The files with the ledger's key can only be read, because whoever deletes them takes away the use
/// of the recovery key. A bank file can be added, but not replaced or deleted. A log belongs to the
/// device that first used its writer's name, and no other device can change it, not even after that
/// device is removed. So a device that pairs again has to start a new one, see `Device.join`.
class PeerRules {
  /// Remembers whose log is whose in [_saved], which has to be outside of [folder], so that no other
  /// device can see or change it.
  PeerRules(this.folder, this._saved) {
    if (_saved.existsSync()) {
      _owners.addAll((jsonDecode(_saved.readAsStringSync()) as Map).cast<String, String>());
    }
  }

  /// No device comes near these by itself, but one that means harm could otherwise fill the disk, or
  /// make the list of files too long to send. They hold for the logs of one device, and for all bank
  /// files with one key.
  static const mostFiles = 10000, mostBytes = 4 * 1024 * 1024 * 1024;

  /// How many logs a device may begin. It needs a new one whenever a key is replaced, or when it was
  /// put back from a backup, so one isn't enough. One that pairs again starts to count anew.
  static const mostLogs = 100;

  final String folder;
  final File _saved;
  final _owners = <String, String>{};

  /// Whether the device may do this with the file [id], or see which files there are if that is null.
  bool allows(String peerId, FileOperation operation, String? id) {
    if (operation == FileOperation.list || id == null) {
      return operation == FileOperation.list && id == null;
    }
    final name = FolderStore.parse(id)?.name;
    if (name == null) return false;
    if (operation == FileOperation.read) return true;
    if (LogName.parse(name) case final log?) return _owns(peerId, log.writer);
    return operation == FileOperation.write &&
        _bankFile.hasMatch(name) &&
        !File(p.join(folder, id)).existsSync();
  }

  static final _bankFile = RegExp(r'^file\.([0-9a-f]{16})\.[0-9a-f]{32}$');

  /// Throws a [StoreException] unless the new file [added] may stand beside [listed]. [allows] can't
  /// tell, because it is asked before the file is sent, and while it comes others can be written.
  void checkRoom(Stored added, List<Stored> listed) {
    final bool Function(String name) isAlike;
    if (LogName.parse(added.name) case final log?) {
      final owner = _owners[log.writer];
      isAlike = (name) => switch (LogName.parse(name)) {
        final other? => _owners[other.writer] == owner,
        _ => false,
      };
    } else {
      if (listed.any((file) => file.name == added.name)) {
        throw const StoreException('This bank file is there already.');
      }
      final keyId = _bankFile.firstMatch(added.name)![1]!;
      // Nobody but the host adds keys, so nobody gets more room by making one up.
      if (!listed.any((file) => file.name.startsWith('key.') && file.name.endsWith('.$keyId'))) {
        throw const StoreException('There is no such key.');
      }
      isAlike = (name) => name.startsWith('file.$keyId.');
    }
    var files = 1, bytes = added.size;
    for (final file in listed) {
      if (file.id == added.id || !isAlike(file.name)) continue;
      files++;
      bytes += file.size;
    }
    if (files > mostFiles || bytes > mostBytes) {
      throw const StoreException('There is no room for more from this device.');
    }
  }

  bool _owns(String peerId, String writer) {
    if (_owners[writer] case final owner?) return owner == peerId;
    // Logs without a known owner are those of the host itself.
    final directory = Directory(folder);
    if (directory.existsSync() &&
        directory.listSync().any((file) => p.basename(file.path).contains('.$writer.'))) {
      return false;
    }
    if (_owners.values.where((owner) => owner == peerId).length >= mostLogs) return false;
    _owners[writer] = peerId;
    File('${_saved.path}.new')
      ..writeAsStringSync(jsonEncode(_owners), flush: true)
      ..renameSync(_saved.path);
    return true;
  }
}
