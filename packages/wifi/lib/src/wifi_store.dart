import 'dart:async';
import 'dart:typed_data';

import 'package:paired_store/paired_store.dart' as lan;
import 'package:sync/sync.dart';

import 'areas.dart';

/// The sealed files of one ledger on the host, as a paired device sees them.
class WifiStore implements FileStore {
  WifiStore(this.files, String vault) : _area = areaOf(vault);
  final lan.FileStore files;
  final String _area;

  @override
  Future<List<Stored>> list() =>
      trying(() async => [for (final id in await files.list(_area)) ?FolderStore.parse(id)]);

  @override
  Future<Uint8List> get(String id) => trying(
    () async =>
        await files.read('$_area/$id') ?? (throw const StoreException('There is no such file.')),
  );

  @override
  Future<void> put(String name, Uint8List bytes) =>
      trying(() => files.write('$_area/${FolderStore.idOf(name, bytes.length)}', bytes));

  @override
  Future<void> delete(String id) => trying(() => files.delete('$_area/$id'));

  /// One file that fails is tried again by the next sync. If the host is gone or has shut this
  /// device out ([lan.FileStoreGone]), the whole sync ends, instead of waiting for every file.
  static Future<T> trying<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on lan.LanTransferStalled {
      throw const StoreException('The transfer stopped halfway.');
    } on lan.LanBodyTooLarge {
      throw const StoreException('The file is too large.');
    } on lan.LanProtocolError catch (e) {
      throw StoreException('The other device answered ${e.statusCode}.');
    } on TimeoutException {
      throw const StoreException('No answer came.');
    }
  }
}
