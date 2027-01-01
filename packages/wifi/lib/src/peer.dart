import 'dart:convert';

import 'package:paired_store/paired_store.dart' hide FileStore;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';

import 'areas.dart';
import 'names.dart';
import 'wifi_store.dart';

/// A phone that has scanned the Mac's code.
class WifiPeer {
  /// [pairing] is what [join] gave before. The stores hold what else is needed.
  const WifiPeer(this.stores, this.pairing);
  final LanStores stores;
  final LanPairing pairing;

  /// Pairs with the host that showed the code in [text], and gives [accept] the ledgers that this
  /// phone may have. It has to call `Device.join` and keep the keys. If that throws, the pairing is
  /// forgotten. Before that, [onHostName] hears what the host is called, if it says so, and [onUsed]
  /// that the code can't be used again, whatever comes after it.
  static Future<WifiPeer> join({
    required WifiNames names,
    required LanStores stores,
    required Sodium sodium,
    required String text,
    required String name,
    required Future<void> Function(Welcomes welcomes) accept,
    void Function(String name)? onHostName,
    void Function()? onUsed,
  }) async {
    final code = LanPairingCode.parse(text, scheme: names.codeScheme);
    // Android 17 shows its prompt only when asked to. Without this, pairing is refused.
    await stores.localNetworkAccess(request: true);
    final (endpoint, paired) = await stores.pair(code, name);
    onUsed?.call();
    final pairing = LanPairing(
      hostId: code.hostId,
      peerId: paired.peerId,
      fingerprint: code.fingerprint,
      endpoint: endpoint,
    );
    try {
      if (paired.hostName case final name?) onHostName?.call(name);
      await stores.rememberPeer(pairing, paired.credential);
      final peer = WifiPeer(stores, pairing);
      await accept(await peer._withRemote((remote) => peer._welcomes(remote, sodium)));
      return peer;
    } on Object {
      await stores.discardPeer(pairing, paired.credential);
      rethrow;
    }
  }

  /// Opens a connection for one sync, and says which ledgers this phone may have now. With
  /// [syncedAs], the name of this device, the host is told that it has finished, and shows when that
  /// was.
  Future<T> connected<T>(
    Sodium sodium,
    Future<T> Function(Welcomes welcomes, FileStore Function(String vault) storeOf) use, {
    String? syncedAs,
  }) => _withRemote((remote) async {
    final welcomes = await _welcomes(remote, sodium);
    final result = await use(welcomes, (vault) => WifiStore(remote, vault));
    if (syncedAs != null) await remote.reportCompletion(syncedAs);
    return result;
  });

  Future<T> _withRemote<T>(Future<T> Function(LanStore remote) use) async {
    final remote = LanStore(stores.connect(pairing));
    try {
      return await use(remote);
    } finally {
      remote.close();
    }
  }

  Future<Welcomes> _welcomes(LanStore remote, Sodium sodium) async {
    final bytes = await WifiStore.trying(() => remote.read(welcomesFor(pairing.peerId)));
    if (bytes == null) throw const StoreException('The other device doesn’t say what it shares.');
    return Welcomes.parse(sodium, utf8.decode(bytes));
  }
}
