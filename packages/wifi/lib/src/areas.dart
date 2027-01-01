import 'dart:convert';
import 'dart:typed_data';

import 'package:paired_store/paired_store.dart' as lan;
import 'package:sync/sync.dart';

import 'host.dart';

/// Where the host keeps the sealed files of the ledger with this [vault], as paired devices see it.
String areaOf(String vault) => 'vault/$vault';

/// Where a paired device reads which ledgers it may have. No other device can.
String welcomesFor(String peerId) => 'ledgers/of-$peerId';

final _area = RegExp(r'^vault/([0-9a-f]{16})(?:/([^/]+))?$');

/// The ledger and the file that [path] is about. Null if it is something else.
({String vault, String? id})? parseArea(String path) => switch (_area.firstMatch(path)) {
  null => null,
  final match => (vault: match[1]!, id: match[2]),
};

/// The host's side: the sealed files of each ledger that it shares, and nothing else on this
/// computer. `WifiHost` decides who may ask for what.
class Areas implements lan.FileStore {
  const Areas(this.ledgerOf, this.welcomesAt);
  final HostedLedger? Function(String vault) ledgerOf;

  /// The [Welcomes] that a device reads at a path of [welcomesFor]. Null if that isn't one.
  final Welcomes? Function(String path) welcomesAt;

  @override
  Future<List<String>> list(String folder) async => switch (parseArea(folder)) {
    (:final vault, id: null) => [
      for (final file in await ledgerOf(vault)?.store.list() ?? const <Stored>[]) file.id,
    ],
    _ => const [],
  };

  @override
  Future<Uint8List?> read(String path) async {
    if (welcomesAt(path) case final welcomes?) return utf8.encode(welcomes.text);
    final (ledger, id) = _find(path);
    return ledger.store.read(id);
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    final (ledger, id) = _find(path);
    final file = FolderStore.parse(id);
    if (file == null || file.size != bytes.length) {
      throw const StoreException('The name doesn’t fit what was sent.');
    }
    await ledger.add(file, bytes);
  }

  @override
  Future<void> delete(String path) async {
    final (ledger, id) = _find(path);
    await ledger.store.delete(id);
  }

  (HostedLedger, String) _find(String path) {
    if (parseArea(path) case (:final vault, :final id?)) {
      if (ledgerOf(vault) case final ledger?) return (ledger, id);
    }
    throw const StoreException('There is no such folder.');
  }
}
