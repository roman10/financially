import 'dart:io';

import 'package:pursefolk/src/devices/desktop_host.dart';
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';

import '../sharing_support.dart';
import '../support.dart';

/// A Mac with several ledgers.
class SeveralMac {
  SeveralMac(this.folder);
  final String folder;
  late final _kept = <String, String>{};
  late final ledgers = Ledgers(
    firstPath: '$folder/ledger.fin',
    othersFolder: '$folder/ledgers',
    list: KeptItem(_kept, 'list'),
    keysOf: (id) => KeptItem(_kept, id),
    formats: '$folder/formats',
    secretsOf: (id) => TrialSecrets('$folder/secrets-$id.json'),
    hostSecrets: TrialSecrets('$folder/this-mac.json'),
  );
  late LedgerSwitcher switcher;
  late LedgerLink link;
  late DesktopSharing sharing;
  bool _isOpen = false;

  Future<Set<String?>> get payees => link.ask(const Payees());
  String idOf(String name) => switcher.ledgers.firstWhere((ledger) => ledger.name == name).id;

  /// Makes a ledger for each name, with someone who was paid.
  Future<void> fill(Map<String, String> payees) async {
    Directory(folder).createSync();
    final [first, ...others] = payees.keys.toList();
    await ledgers.edit({NamedLedger.first: (first, LedgerKind.household)});
    for (final name in others) {
      await ledgers.add(name, LedgerKind.company);
    }
    for (final ledger in (await ledgers.read()).ledgers) {
      final link = (await (await ledgers.openerOf(ledger.id)).open())!;
      await link.change(Spend(payees[ledger.name]!));
      await link.close();
    }
  }

  Future<void> start(String name) async {
    Directory(folder).createSync();
    switcher = LedgerSwitcher(
      ledgers,
      await ledgers.read(),
      today: () => Day(2030, 12, 5),
      host: DesktopHost(
        names: testNames,
        secrets: ledgers.hostSecrets!,
        help: DesktopHelp(
          leaveOutOfBackups: (_) async {},
          stayResponsive: ({required isOn}) async {},
          computerName: () async => 'Mac',
        ),
      ),
    );
    await _open(idOf(name));
  }

  Future<void> _open(String id) async {
    link = (await (await ledgers.openerOf(id)).open())!;
    sharing = DesktopSharing(
      link,
      host: switcher.host!,
      place: (await ledgers.placeOf(id))!,
      shareOther: switcher.share,
      syncOther: switcher.sync,
      wait: const Duration(milliseconds: 20),
    );
    await sharing.start();
    _isOpen = true;
  }

  Future<void> show(String name) async {
    await sharing.close();
    await link.close();
    await _open(idOf(name));
  }

  Future<String> code(Set<String> names) async {
    await sharing.showCode({for (final name in names) idOf(name)});
    expect(sharing.trouble, isNull);
    return sharing.code!;
  }

  Future<void> quit() async {
    if (!_isOpen) return;
    _isOpen = false;
    await sharing.close();
    await link.close();
    await switcher.allSettled;
    await switcher.host!.close();
    switcher.dispose();
  }
}

/// Something in a Keychain.
class KeptItem implements KeyStore {
  const KeptItem(this._kept, this._name);
  final Map<String, String> _kept;
  final String _name;

  @override
  Future<String?> read() async => _kept[_name];
  @override
  Future<void> write(String key) async => _kept[_name] = key;
  @override
  Future<void> delete() async => _kept.remove(_name);
}
