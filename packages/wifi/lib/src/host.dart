import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:paired_store/paired_store.dart';
import 'package:sync/sync.dart';

import 'areas.dart';
import 'names.dart';
import 'peer_rules.dart';

/// One of the ledgers that a [WifiHost] can share.
class HostedLedger {
  /// [owners] is a file outside of the folder of [store], see [PeerRules]. [welcome] is asked for
  /// each time, because it holds the time.
  HostedLedger({required this.store, required File owners, required this.welcome})
    : _rules = PeerRules(store.folder, owners);
  final FolderStore store;
  final Welcome Function() welcome;
  final PeerRules _rules;
  Future<void> _last = Future.value();

  /// Keeps what a paired device sent, if there is room for it. One after the other, so that two at
  /// once can't both be the last that fits.
  Future<void> add(Stored file, Uint8List bytes) {
    final done = _last.then(
      (_) => store.put(
        file.name,
        bytes,
        check: () async => _rules.checkRoom(file, await store.list()),
      ),
    );
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }
}

/// The Mac: it keeps the sealed files of each ledger in a folder, and lets a paired device reach
/// those of the ledgers that the person gave it. None of the ledgers has to be open for that.
///
/// It doesn't sync the Mac's own ledgers. For that, use a [FolderStore] on the same folder.
class WifiHost {
  WifiHost({
    required this.names,
    required SecretStore secrets,
    required this.hostId,
    this.name,
    this.onWrite,
    this.onPeersChanged,
  }) : _secrets = secrets,
       _stores = names.stores(secrets);

  final WifiNames names;
  final String hostId;

  /// What this computer is called on other devices.
  final Future<String?> Function()? name;

  /// Another device has sent something for the ledger with this vault.
  final void Function(String vault)? onWrite;

  /// One was paired or removed, or has finished syncing.
  final void Function()? onPeersChanged;
  final SecretStore _secrets;
  final LanStores _stores;

  /// The ledgers that there are, by vault, in the order in which devices are told of them.
  Map<String, HostedLedger> ledgers = const {};

  /// Where devices connect. Null until the first [invite].
  int? get port => _port;
  int? _port;

  /// By device, the vaults that it was given.
  Map<String, Set<String>>? _given;

  /// What the device gets that uses the code. It counts for one that has just paired, until
  /// [_settle] has written that down: then no other is without an entry in [_given].
  Set<String> _offered = const {};

  static const _givenName = 'given-ledgers';

  LanHost _host() => LanHost(
    store: Areas((vault) => ledgers[vault], _welcomesAt),
    secrets: _secrets,
    hostId: hostId,
    certificateName: 'Pursefolk',
    // An answer to a code has to be short, so the device asks for its ledgers right after it.
    secret: () async => jsonEncode({'v': 1}),
    allows: _allows,
    hostName: name,
    localAddress: _stores.localAddress,
    onRemoteWrite: (path) {
      if (parseArea(path) case (:final vault, id: _)) onWrite?.call(vault);
    },
    // Not from here, because the list of them is still locked.
    onPeersChanged: () => unawaited(peers().then((_) => onPeersChanged?.call(), onError: (_) {})),
  );

  bool _allows(String peerId, FileOperation operation, String path) {
    if (path == welcomesFor(peerId)) return operation == FileOperation.read;
    if (parseArea(path) case (:final vault, :final id) when _of(peerId).contains(vault)) {
      return ledgers[vault]?._rules.allows(peerId, operation, id) ?? false;
    }
    return false;
  }

  Set<String> _of(String peerId) => _given?[peerId] ?? _offered;

  Welcomes? _welcomesAt(String path) {
    final start = welcomesFor('');
    if (!path.startsWith(start)) return null;
    final given = _of(path.substring(start.length));
    return Welcomes([
      for (final MapEntry(key: vault, value: ledger) in ledgers.entries)
        if (given.contains(vault)) ledger.welcome(),
    ]);
  }

  Future<Map<String, Set<String>>> _load() async {
    if (_given case final given?) return given;
    final text = await _secrets.read(_givenName);
    if (text == null) return _given = {};
    Set<String> setOf(Object? vaults) => {...(vaults! as List).cast<String>()};
    final json = jsonDecode(text) as Map<String, Object?>;
    _offered = setOf(json['offered']);
    return _given = {
      for (final MapEntry(key: peer, value: vaults) in (json['given']! as Map).entries)
        peer as String: setOf(vaults),
    };
  }

  Future<void> _save(Map<String, Set<String>> given, {Set<String>? offered}) async {
    offered ??= _offered;
    await _secrets.write(
      _givenName,
      jsonEncode({
        'offered': [...offered],
        'given': {
          for (final MapEntry(:key, :value) in given.entries) key: [...value],
        },
      }),
    );
    _given = given;
    _offered = offered;
  }

  /// Notes what a device that is new was given, and forgets those that are gone.
  Future<void> _settle(List<LanPeer> peers) async {
    final given = await _load(), ids = {for (final peer in peers) peer.id};
    if (ids.length == given.length && ids.every(given.containsKey)) return;
    await _save({for (final id in ids) id: given[id] ?? _offered});
  }

  /// Lets paired devices connect from now on.
  Future<void> start() async {
    await _load();
    await _stores.serve(hostId, _host);
  }

  Future<void> stop() => _stores.stopHosting();

  /// The text of a QR code that lets one device in, and gives it the ledgers with these [vaults]. The
  /// code before it can't be used any more.
  Future<String> invite(Set<String> vaults) async {
    // One that has just used the code before gets what that one said.
    await peers();
    final (:host, :port) = await _stores.serve(hostId, _host);
    _port = port;
    final address = await _stores.localAddress();
    await host.dropUnusedInvitation();
    await peers();
    // Before anyone can use it, so that a restart right after that doesn't lose it.
    await _inTurn(() async => _save(await _load(), offered: vaults));
    final code = await host.invite(
      address == null ? null : Uri(scheme: 'https', host: address, port: port),
    );
    return code.encode(scheme: names.codeScheme);
  }

  /// Nobody can use the last code any more, unless somebody has.
  Future<void> dropCode() => _stores.withHost(hostId, _host, (host) => host.dropUnusedInvitation());

  /// Whether this computer has an address that a phone could reach.
  Future<bool> isOnNetwork() async => await _stores.localAddress() != null;

  Future<void> _last = Future.value();

  /// One after the other, so that nothing of [_given] is lost.
  Future<T> _inTurn<T>(Future<T> Function() body) {
    final done = _last.then((_) => body());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<List<LanPeer>> peers() => _inTurn(() async {
    final peers = await _stores.withHost(hostId, _host, (host) => host.peers());
    await _settle(peers);
    return peers;
  });

  /// The vaults of the ledgers that a device has. Ask for [peers] first.
  Set<String> givenTo(String peerId) => _given?[peerId] ?? const {};

  /// Changes which ledgers a device gets from now on. What it has already it keeps.
  Future<void> give(String peerId, Set<String> vaults) async {
    await peers();
    await _inTurn(() async {
      final given = await _load();
      if (given.containsKey(peerId)) await _save({...given, peerId: vaults});
    });
    onPeersChanged?.call();
  }

  /// Shuts a device out. It still has the keys, so replace those too, see `Sync.replaceKeys`.
  Future<void> remove(String peerId) =>
      _stores.withHost(hostId, _host, (host) => host.revoke(peerId));

  Future<void> close() => _stores.close();
}
