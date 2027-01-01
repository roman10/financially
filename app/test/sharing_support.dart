import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:paired_store/paired_store.dart';
import 'package:pursefolk/src/devices/desktop_host.dart';
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:wifi/wifi.dart';

import 'support.dart';

const testNames = WifiNames(
  codeScheme: 'pursefolk-test',
  discovery: LanDiscovery(serviceType: '_pursefolk-test._tcp', namePrefix: 'PursefolkTest-'),
  port: 0,
);

/// A Mac with one ledger. It has to be closed with [closeSharing].
DesktopSharing sharingOf(
  LedgerLink link, {
  required String folder,
  required SecretStore secrets,
  Duration wait = const Duration(milliseconds: 20),
  Duration showsCodes = const Duration(minutes: 5),
  Duration looksForNetwork = const Duration(seconds: 2),
  WifiNames names = testNames,
  String? computerName = 'Mac',
  void Function(String asked)? onAsked,
}) => DesktopSharing(
  link,
  host: DesktopHost(
    names: names,
    secrets: secrets,
    help: DesktopHelp(
      leaveOutOfBackups: (path) async => onAsked?.call('no backup of ${path.split('/').last}'),
      stayResponsive: ({required isOn}) async => onAsked?.call(isOn ? 'stay awake' : 'rest'),
      computerName: () async => computerName,
    ),
  ),
  place: SharedPlace(
    id: 'first',
    files: SharingFiles(folder),
    secrets: secrets,
    ledgerKey: () async => null,
  ),
  wait: wait,
  showsCodes: showsCodes,
  looksForNetwork: looksForNetwork,
);

/// As when the app is closed.
Future<void> closeSharing(DesktopSharing sharing) async {
  await sharing.close();
  await sharing.host.close();
}

/// What the system tells the app about the network. The connections themselves are real.
class PretendedNetwork {
  /// Where the Mac listens, as Bonjour announces it. Null if it doesn't.
  int? port;

  /// Whether the app may use the local network, and what it is when it asks.
  String access = 'granted', accessWhenAsked = 'granted';
  bool hasWifi = true;

  /// Call it in `setUp`.
  void start() {
    port = null;
    access = accessWhenAsked = 'granted';
    hasWifi = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('paired_store'),
      (call) async {
        switch (call.method) {
          case 'advertise':
            port = (call.arguments as Map)['port'] as int;
          case 'stop':
            port = null;
          case 'requestLocalNetwork':
            return access = accessWhenAsked;
          case 'localNetworkAccess':
            return access;
          case 'localAddress':
            return hasWifi ? '127.0.0.1' : null;
          case 'resolve':
            return port == null ? null : {'host': '127.0.0.1', 'port': port};
          default:
            throw MissingPluginException();
        }
        return null;
      },
    );
  }
}

Future<void> until(bool Function() isDone) => untilAsync(() async => isDone());
Future<void> untilAsync(Future<bool> Function() isDone) async {
  for (var i = 0; i < 400; i++) {
    if (await isDone()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('It never happened.');
}

Set<String?> payeesIn(Ledger ledger) => {
  for (final t in ledger.entries.whereType<Transaction>()) t.payee,
};

Transaction spending(String payee) =>
    Transaction(lunch.head, flag: '*', payee: payee, postings: lunch.postings);

class Spend extends LedgerChange<void> {
  const Spend(this.payee);
  final String payee;
  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.enter('Added $payee', spending(payee));
}

class Payees extends LedgerQuery<Set<String?>> {
  const Payees();
  @override
  Set<String?> answer(LedgerNow now) => payeesIn(now.ledger);
}

/// What a Mac shares, as a test says.
class PretendedSharing extends ChangeNotifier implements Sharing {
  @override
  List<PairedDevice>? devices = [];
  @override
  String? code, trouble;
  @override
  int? port;
  @override
  PairedDevice? joined;
  @override
  String? notJoined;
  @override
  bool isOnNetwork = true, isPairing = false, isAwaiting = false, hasCodeRunOut = false;
  @override
  int filesToCome = 0;
  @override
  bool keepsOldKey = false;
  @override
  Future<void> replaceKey() async => set(() => keepsOldKey = false);
  final removed = <String>[];
  Set<String> promised = {};
  @override
  Set<String> promisedTo(String id) => promised;

  /// What each code, or each change, said that a phone gets.
  final given = <Set<String>?>[];

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  @override
  Future<void> showCode([Set<String>? ledgers]) async => set(() {
    given.add(ledgers);
    isPairing = true;
  });
  @override
  Future<void> give(String id, Set<String> ledgers) async => set(() {
    given.add(ledgers);
    devices = [
      for (final device in devices!) device.id == id ? _changed(device, ledgers: ledgers) : device,
    ];
  });
  @override
  void hideCode() => set(() => isPairing = hasCodeRunOut = false);
  int newCodes = 0;
  @override
  Future<void> showNewCode() async => set(() {
    newCodes++;
    hasCodeRunOut = false;
  });
  @override
  Future<void> getLedger() async => set(() {
    isAwaiting = true;
    trouble = null;
  });
  @override
  Future<void> stopAwaiting() async => set(() => isAwaiting = false);
  @override
  Future<void> rename(String id, String name) async => set(() {
    devices = [
      for (final device in devices!) device.id == id ? _changed(device, name: name) : device,
    ];
  });
  @override
  Future<void> remove(String id) async {
    removed.add(id);
    set(() => devices = [...devices!.where((device) => device.id != id)]);
  }
}

PairedDevice _changed(PairedDevice device, {String? name, Set<String>? ledgers}) => (
  id: device.id,
  name: name ?? device.name,
  lastSync: device.lastSync,
  pairedAt: device.pairedAt,
  ledgers: ledgers ?? device.ledgers,
);

/// A Mac with two phones.
class PretendedMac implements DesktopHost {
  List<PairedDevice> phones = [
    (id: 'a', name: 'Mei’s phone', lastSync: null, pairedAt: null, ledgers: const {}),
    (id: 'b', name: 'Old phone', lastSync: null, pairedAt: null, ledgers: const {}),
  ];
  bool isBroken = false, promises = true;
  final asked = <String, Set<String>>{};

  @override
  Future<List<PairedDevice>> devices() async => isBroken ? throw StateError('broken') : phones;
  @override
  Future<void> promise(String id, Set<String> phones) async {
    if (!promises) throw StateError('broken');
    asked[id] = phones;
  }

  @override
  Future<void> know(List<Shareable> ledgers) async {}
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
