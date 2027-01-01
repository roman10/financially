import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:paired_store/paired_store.dart' show SecretStore, cleanDeviceName;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:views/views.dart';
import 'package:wifi/wifi.dart';

import '../shell/toasts.dart' show logDetails;
import 'names.dart';
import 'sharing.dart';

/// What the app asks of the Mac itself for sharing. Tests have none of it.
class DesktopHelp {
  const DesktopHelp({
    required this.leaveOutOfBackups,
    required this.stayResponsive,
    required this.computerName,
  });
  final Future<void> Function(String path) leaveOutOfBackups;
  final Future<void> Function({required bool isOn}) stayResponsive;
  final Future<String?> Function() computerName;
}

/// Where one ledger keeps what belongs to sharing.
class SharedPlace {
  const SharedPlace({
    required this.id,
    required this.files,
    required this.secrets,
    required this.ledgerKey,
  });

  /// Of the ledger, as the app knows it.
  final String id;
  final SharingFiles files;
  final SecretStore secrets;

  /// The one that the ledger itself is encrypted with. Null for a ledger to try things with.
  final Future<String?> Function() ledgerKey;

  static const _name = 'shared-ledger', _oldKeyName = 'old-key';

  /// Null if the ledger isn't shared.
  Future<SharedLedger?> read() async {
    final saved = await secrets.read(_name);
    if (saved == null) return null;
    return switch (jsonDecode(saved)) {
      {'key': final String key, 'ledger': final String? ledgerId} => SharedLedger(
        key: key,
        ledgerId: ledgerId,
      ),
      _ => null,
    };
  }

  Future<void> write(SharedLedger shared) =>
      secrets.write(_name, jsonEncode({'key': shared.key, 'ledger': shared.ledgerId}));
  Future<void> delete() async {
    await secrets.delete(_name);
    await secrets.delete(_oldKeyName);
  }

  /// Whether a phone that may not have the ledger any more still has the key of what is shared.
  Future<bool> hasOldKey() async => await _oldKey() != null;

  /// Another one each time, so that a phone that goes while the key is replaced isn't overlooked.
  Future<String?> _oldKey() => secrets.read(_oldKeyName);
  Future<void> _noteOldKey() =>
      secrets.write(_oldKeyName, '${DateTime.now().microsecondsSinceEpoch}');
  Future<void> _forgetOldKey(String? noted) async {
    if (await _oldKey() == noted) await secrets.delete(_oldKeyName);
  }
}

/// A ledger of this Mac, and what phones call it.
typedef Shareable = ({SharedPlace place, String name, String kind});

/// What this Mac keeps of a phone beside the pairing: the name that the person gave it, and when it
/// was paired.
typedef _Noted = ({String? name, DateTime? pairedAt});

class _Hosted {
  _Hosted(this.place, this.key, this.shared, HostedLedger Function(_Hosted) make) {
    ledger = make(this);
  }
  final SharedPlace place;
  VaultKey key;
  SharedLedger shared;
  late final HostedLedger ledger;
}

/// Lets phones reach the sealed files of every ledger on this Mac that is shared, for as long as the
/// app runs. Each phone gets only those that the person gave it.
///
/// Which ledger is open makes no difference: what a phone sends for another one waits in the sealed
/// files until that one is opened. Until something is shared, nothing listens.
class DesktopHost {
  DesktopHost({required this.names, required this.secrets, required this.help});
  final WifiNames names;

  /// Of this Mac, and of no ledger.
  final SecretStore secrets;
  final DesktopHelp help;

  /// For the ledger that is open: a phone was paired or removed or has finished, or has sent
  /// something for the ledger with this id.
  void Function()? onPeers;
  void Function(String id)? onWrite;

  final _hosted = <String, _Hosted>{};
  var _shareable = <String, ({String name, String kind})>{};
  String? _first;
  WifiHost? _host;
  bool _isWanted = false, _isClosed = false, _isResponsive = false;
  Future<void> _last = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() body) {
    final done = _last.then((_) => body());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Says which ledgers there are now, in the order of the menu. One that was removed isn't shared
  /// any more, until it is put back.
  Future<void> know(List<Shareable> ledgers) => _inTurn(() async {
    _shareable = {for (final (:place, :name, :kind) in ledgers) place.id: (name: name, kind: kind)};
    _hosted.removeWhere((id, _) => !_shareable.containsKey(id));
    for (final (:place, name: _, kind: _) in ledgers) {
      if (_hosted.containsKey(place.id)) continue;
      try {
        if (await place.read() case final shared?) await _put(place, shared);
      } catch (e, stack) {
        // The others are shared all the same. This one says it when it is opened.
        logDetails(LedgerTrouble.from(e, stack));
      }
    }
    await _apply();
    // It may be the first that there is to share since [serve].
    if (_isWanted && _host == null) await _serve();
    onPeers?.call();
  });

  /// What the ledger with this [id] is shared as. Null if it isn't.
  Future<SharedLedger?> sharedOf(String id) => _inTurn(() async => _hosted[id]?.shared);

  /// Shares a ledger from now on. With [isOpen], phones are told of it first.
  Future<void> put(SharedPlace place, SharedLedger shared, {bool isOpen = false}) =>
      _inTurn(() async {
        if (isOpen) _first = place.id;
        await _put(place, shared);
        await _apply();
      });

  /// The same for one that is shared already. The person may have removed it meanwhile.
  Future<void> _update(SharedPlace place, SharedLedger shared) => _inTurn(() async {
    if (!_hosted.containsKey(place.id)) return;
    await _put(place, shared);
    await _apply();
  });

  Future<void> _put(SharedPlace place, SharedLedger shared) async {
    final id = place.id;
    final key = VaultKey.parse(await SodiumInit.init(), shared.key);
    if (_hosted[id] case final known? when known.key.vault == key.vault) {
      // Whoever asks may not have heard yet that it was replaced.
      if (key.epoch >= known.key.epoch) {
        known
          ..key = key
          ..shared = shared;
      }
      return;
    }
    _hosted[id] = _Hosted(
      place,
      key,
      shared,
      (hosted) => HostedLedger(
        store: FolderStore(place.files.sealed),
        owners: File(place.files.owners),
        welcome: () => Welcome(
          hosted.key,
          ledgerId: hosted.shared.ledgerId,
          now: DateTime.now(),
          name: _shareable[id]?.name ?? '',
          kind: _shareable[id]?.kind ?? '',
        ),
      ),
    );
  }

  Future<void> _apply() async {
    final order = [
      ...{?_first, ..._shareable.keys, ..._hosted.keys},
    ];
    _host?.ledgers = {
      for (final id in order)
        if (_hosted[id] case final hosted?) hosted.key.vault: hosted.ledger,
    };
    if (_hosted.isEmpty) await _stop();
  }

  /// Begins to share the ledger of [link], or finds that it is shared already. Phones can have it
  /// from then on, once they are given it.
  Future<SharedLedger> begin(
    LedgerLink link,
    SharedPlace place, {
    bool awaitsLedger = false,
    bool isOpen = false,
  }) async {
    await help.leaveOutOfBackups(place.files.unsaved);
    final before = await place.read();
    var shared = await link.change(
      StartSharing(place.files, ledgerKey: await place.ledgerKey(), awaitsLedger: awaitsLedger),
    );
    if (before != null && before.key != shared.key) {
      final sodium = await SodiumInit.init();
      final kept = VaultKey.parse(sodium, before.key), found = VaultKey.parse(sodium, shared.key);
      if (kept.vault == found.vault && kept.epoch > found.epoch) {
        // The file of the newest key is gone, and a phone that was removed can have the one before.
        shared = SharedLedger(key: before.key, ledgerId: shared.ledgerId);
        await place._noteOldKey();
      }
    }
    if (shared.key != (await sharedOf(place.id))?.key) await place.write(shared);
    await put(place, shared, isOpen: isOpen);
    return shared;
  }

  /// Keeps the mark of what is shared out of backups, wherever its folder came from. It is missing
  /// after a Mac was put back from one, and whoever makes it anew has to say this again. Call it
  /// before the ledger syncs.
  Future<void> prepare(SharedPlace place) async {
    try {
      await help.leaveOutOfBackups(place.files.unsaved);
    } catch (e, stack) {
      // It is tried again the next time, and nothing is wrong until a backup is put back.
      logDetails(LedgerTrouble.bug(e, stack));
    }
  }

  /// Brings the ledger of [link] and its sealed files up to date with each other, and replaces their
  /// key if a phone that was shut out still has it. Gives what the ledger is shared as from then on.
  ///
  /// The key stays if changes from another device are missing, see [hasOldKey]. With [evenIfMissing]
  /// it is replaced all the same.
  Future<(SharedLedger, SyncNews)> sync(
    LedgerLink link,
    SharedPlace place,
    SharedLedger shared, {
    bool evenIfMissing = false,
  }) async {
    Future<SyncNews> go() => link.change(SyncShared(place.files, shared));
    Future<SyncNews> goOnWith({required bool replaces}) async {
      final noted = await place._oldKey();
      shared = await link.change(
        SettleKey(
          place.files,
          shared,
          ledgerKey: await place.ledgerKey(),
          replaces: replaces,
          evenIfMissing: evenIfMissing,
        ),
      );
      await place.write(shared);
      if (replaces) await place._forgetOldKey(noted);
      // Phones go on with it from here, because nobody reads what they still send with the old one.
      await _update(place, shared);
      return go();
    }

    try {
      var news = await go();
      if (news.isKeyInDoubt) news = await goOnWith(replaces: false);
      if (!news.isWhole && !evenIfMissing || !await place.hasOldKey()) return (shared, news);
    } on LedgerTrouble {
      // The phone that was shut out can be to blame for it.
      if (!evenIfMissing || !await place.hasOldKey()) rethrow;
    }
    final news = await goOnWith(replaces: true);
    return (shared, news);
  }

  /// Notes that a phone that loses these ledgers still has their keys. They are replaced with the
  /// next [sync] of each. Call it before that, in case the app stops, and again after it, because a
  /// sync that runs meanwhile may have given the phone the new key too.
  Future<void> _noteOldKeys(Set<String> ids) async {
    for (final id in ids) {
      await _hosted[id]?.place._noteOldKey();
    }
  }

  Set<String> _idsOf(Set<String> vaults) => {
    for (final MapEntry(key: id, value: hosted) in _hosted.entries)
      if (vaults.contains(hosted.key.vault)) id,
  };

  /// Doesn't share a ledger any more that never arrived. Phones that were only here to bring it are
  /// forgotten.
  Future<void> forget(String id) => _inTurn(() async {
    final host = _host, vault = _hosted[id]?.key.vault;
    if (host != null && vault != null) {
      for (final peer in await host.peers()) {
        if (host.givenTo(peer.id).difference({vault}).isEmpty) await host.remove(peer.id);
      }
    }
    _hosted.remove(id);
    await _apply();
  });

  /// Lets phones connect if there is anything for them, also if this Mac has moved to another
  /// network. False if there isn't.
  Future<bool> serve() => _inTurn(() {
    _isWanted = true;
    return _serve();
  });

  Future<bool> _serve() async {
    if (_hosted.isEmpty || _isClosed) return false;
    final host = _host ??= WifiHost(
      names: names,
      secrets: secrets,
      hostId: await _hostId(),
      name: help.computerName,
      onWrite: (vault) {
        for (final MapEntry(key: id, value: hosted) in _hosted.entries) {
          if (hosted.key.vault == vault) onWrite?.call(id);
        }
      },
      onPeersChanged: () => onPeers?.call(),
    );
    await _apply();
    await host.start();
    // Not with the first try, because that can fail.
    if (!_isResponsive) await help.stayResponsive(isOn: true);
    _isResponsive = true;
    return true;
  }

  /// By chance, so that it says nothing about the ledgers to others on the network.
  Future<String> _hostId() async {
    const name = 'this-mac';
    if (await secrets.read(name) case final known?) return known;
    final random = Random.secure();
    final id = [for (var i = 0; i < 8; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')]
        .join();
    await secrets.write(name, id);
    return id;
  }

  Future<List<PairedDevice>> devices() => _inTurn(() async {
    final host = _host;
    if (host == null) return const [];
    final peers = await host.peers(), noted = await _note({for (final peer in peers) peer.id});
    return [
      for (final peer in peers)
        (
          id: peer.id,
          // It named itself, so it doesn't get to write a line of the screen. See S12.
          name: noted[peer.id]?.name ?? plainDeviceName(peer.name) ?? 'Phone',
          lastSync: peer.lastCompletedAt?.toLocal(),
          pairedAt: noted[peer.id]?.pairedAt?.toLocal(),
          ledgers: _idsOf(host.givenTo(peer.id)),
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  });

  static const _notedName = 'known-phones';

  /// Null if nothing was noted yet, or if it can't be read. It is then written afresh, because only
  /// names and days are lost.
  Future<Map<String, _Noted>?> _readNoted() async {
    final saved = await secrets.read(_notedName);
    if (saved == null) return null;
    final Object? json;
    try {
      json = jsonDecode(saved);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (value case {'name': final String? name, 'pairedAt': final int? at})
          key: (name: name, pairedAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at)),
    };
  }

  Future<void> _writeNoted(Map<String, _Noted> noted) => secrets.write(
    _notedName,
    jsonEncode({
      for (final MapEntry(:key, value: (:name, :pairedAt)) in noted.entries)
        key: {'name': name, 'pairedAt': pairedAt?.millisecondsSinceEpoch},
    }),
  );

  /// Notes the phones with these [ids] that are new, and forgets those that are gone. When one was
  /// paired isn't known if it was there before anything was noted. With [evenIfNone] that begins now,
  /// also without a phone.
  Future<Map<String, _Noted>> _note(Set<String> ids, {bool evenIfNone = false}) async {
    try {
      final before = await _readNoted();
      if (before == null && ids.isEmpty && !evenIfNone) return const {};
      final now = {
        for (final id in ids)
          id: before?[id] ?? (name: null, pairedAt: before == null ? null : DateTime.now()),
      };
      if (before == null || before.length != now.length || !now.keys.every(before.containsKey)) {
        await _writeNoted(now);
      }
      return now;
    } catch (e, stack) {
      // The phones are there all the same.
      logDetails(LedgerTrouble.from(e, stack));
      return const {};
    }
  }

  /// Calls a phone [name] on this Mac from now on, or what it calls itself if that is empty.
  Future<void> rename(String deviceId, String name) => _inTurn(() async {
    final noted = {...?await _readNoted()}, known = noted[deviceId];
    if (known == null) return;
    final plain = plainDeviceName(name);
    noted[deviceId] = (
      name: plain == null ? null : cleanDeviceName(plain),
      pairedAt: known.pairedAt,
    );
    await _writeNoted(noted);
  });

  Set<String> _vaults(Set<String> ids) => {for (final id in ids) ?_hosted[id]?.key.vault};

  /// What a code says that lets one phone in, and gives it these ledgers. Null if nothing is shared.
  /// Without a network no phone could use a code, so there is none.
  Future<({String? code, int? port, bool isOnNetwork})?> invite(Set<String> ids) async {
    final host = _host;
    if (host == null) return null;
    if (!await host.isOnNetwork()) return (code: null, port: null, isOnNetwork: false);
    // Whoever isn't noted by now is new.
    await _inTurn(() async {
      await _note({for (final peer in await host.peers()) peer.id}, evenIfNone: true);
    });
    final code = await host.invite(_vaults(ids));
    return (code: code, port: host.port, isOnNetwork: true);
  }

  Future<void> dropCode() async => _host?.dropCode();

  /// Changes which ledgers a phone gets. One that it can't have now, because it was removed, it has
  /// again when that is put back. Gives those that it loses, which need a [sync].
  Future<Set<String>> give(String deviceId, Set<String> ids) async {
    final host = _host;
    if (host == null) return const {};
    final here = _vaults({..._hosted.keys});
    await host.peers();
    final given = host.givenTo(deviceId), lost = _idsOf(given).difference(ids);
    await _noteOldKeys(lost);
    await host.give(deviceId, {...given.difference(here), ..._vaults(ids)});
    await _noteOldKeys(lost);
    return lost;
  }

  static const _promisedName = 'promised-ledgers';

  /// The phones that get a ledger as soon as there is something in it, by the id of the ledger. An
  /// empty one can't be shared, because nothing tells it from others yet.
  Future<Map<String, Set<String>>> promised() => _inTurn(_readPromised);

  Future<Map<String, Set<String>>> _readPromised() async {
    final saved = await secrets.read(_promisedName);
    if (saved == null) return {};
    return {
      for (final MapEntry(:key, :value) in (jsonDecode(saved) as Map<String, Object?>).entries)
        key: {...(value! as List).cast<String>()},
    };
  }

  Future<void> _writePromised(Map<String, Set<String>> promised) async {
    promised.removeWhere((_, phones) => phones.isEmpty);
    if (promised.isEmpty) return secrets.delete(_promisedName);
    await secrets.write(
      _promisedName,
      jsonEncode({
        for (final MapEntry(:key, :value) in promised.entries) key: [...value],
      }),
    );
  }

  /// Notes that these phones get the ledger with this [id], which was made just now.
  Future<void> promise(String id, Set<String> phones) => _inTurn(() async {
    await _writePromised({...await _readPromised(), id: phones});
  });

  /// Gives the ledger with this [id] to the phones that it was promised to, beside what they have.
  /// It has to be shared by now.
  Future<void> keepPromise(String id) => _inTurn(() async {
    final host = _host, hosted = _hosted[id];
    if (host == null || hosted == null) return;
    final promised = await _readPromised(), phones = promised[id];
    if (phones == null) return;
    for (final peer in await host.peers()) {
      if (!phones.contains(peer.id)) continue;
      await host.give(peer.id, {...host.givenTo(peer.id), hosted.key.vault});
    }
    await _writePromised(promised..remove(id));
  });

  /// Takes back what a phone was promised, except the ledgers with the ids in [but]. Those that were
  /// removed count again when they are put back.
  Future<void> dropPromises(String deviceId, {Set<String> but = const {}}) => _inTurn(() async {
    final promised = await _readPromised();
    var isChanged = false;
    for (final MapEntry(key: id, value: phones) in promised.entries) {
      if (_shareable.containsKey(id) && !but.contains(id)) {
        isChanged = phones.remove(deviceId) || isChanged;
      }
    }
    if (isChanged) await _writePromised(promised);
  });

  /// Shuts a phone out. Gives the ledgers that it loses, which need a [sync].
  Future<Set<String>> remove(String deviceId) async {
    final host = _host;
    if (host == null) return const {};
    await host.peers();
    final lost = _idsOf(host.givenTo(deviceId));
    await _noteOldKeys(lost);
    await host.remove(deviceId);
    await _noteOldKeys(lost);
    return lost;
  }

  Future<void> _stop() async {
    final host = _host;
    if (host == null) return;
    _host = null;
    await host.close();
    if (_isResponsive) await help.stayResponsive(isOn: false);
    _isResponsive = false;
  }

  Future<void> close() {
    _isClosed = true;
    return _inTurn(_stop);
  }
}
