import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prices/sources.dart' show Web;
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/phone/page_button.dart';
import 'package:pursefolk/src/phone/phone_sheet.dart';
import 'package:pursefolk/src/phone/phone_start.dart';
import 'package:pursefolk/src/phone/scan_screen.dart';
import 'package:pursefolk/src/pursefolk.dart';

import 'phone_support.dart';
import 'several_mac.dart';
import '../sharing_support.dart';
import '../support.dart';

/// The whole phone app as a person uses it, with a real Mac on the other side of a real connection.
void main() {
  var asked = 0;
  final web = Web(
    MockClient((request) async {
      asked++;
      return http.Response(
        jsonEncode([
          for (final (quote, rate) in [('USD', 1.0), ('SGD', 1.4)])
            {'date': '2030-12-13', 'quote': quote, 'rate': rate},
        ]),
        200,
      );
    }),
  );
  final network = PretendedNetwork();
  late Directory root;
  late LedgerLink mac;
  late DesktopSharing sharing;
  late _Keys keys;
  var picked = const TakenFiles([]);
  late StreamController<TakenFiles> shared;
  setUpAll(() => HttpOverrides.global = null);
  setUp(() {
    network.start();
    keys = _Keys();
    root = Directory.systemTemp.createTempSync('phone_start_test');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> openMac() async {
    mac = await LedgerWorker.open('${root.path}/mac.fin');
    await mac.change(const Spend('From the Mac'));
    sharing = sharingOf(
      mac,
      folder: '${root.path}/sharing',
      secrets: TrialSecrets('${root.path}/mac-secrets.json'),
    );
    await sharing.start();
  }

  Future<PhoneSetup> setup() async => PhoneSetup(
    ledgers: PhoneSetup.ledgersIn(
      '${root.path}/phone',
      unsaved: '${root.path}/phone/unsaved',
      list: keys.of('list'),
      keysOf: keys.of,
      secretsOf: (id) => TrialSecrets('${root.path}/phone-secrets-$id.json'),
      hostSecrets: TrialSecrets('${root.path}/phone-secrets.json'),
      forgetSecrets: (id) async {
        final own = File('${root.path}/phone-secrets-$id.json');
        if (own.existsSync()) own.deleteSync();
      },
    ),
    folder: '${root.path}/phone',
    unsaved: '${root.path}/phone/unsaved',
    names: testNames,
    deviceName: () async => 'My phone',
    openSettings: () async {},
    pickFiles: () async => picked,
    shared: shared.stream,
    scanner: pretendedScanner,
    wait: const Duration(milliseconds: 20),
  );

  Future<void> waitFor(WidgetTester tester, bool Function() isDone) async {
    for (var i = 0; i < 400; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 100));
      if (isDone()) return;
    }
    fail(
      'It never happened. On screen: ${[for (final t in tester.widgetList<Text>(find.byType(Text))) t.data]}',
    );
  }

  /// Not `pumpAndSettle`, because the line at the top moves for as long as it syncs.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Only VoiceOver hears it while all is well.
  bool hasSynced() => find
      .byWidgetPredicate((it) => it is Pressable && (it.label?.contains('Synced ') ?? false))
      .hitTestable()
      .evaluate()
      .isNotEmpty;

  /// The button at the top of a main page while the phone shows that ledger, of several.
  Finder ledger(String name) => find
      .byWidgetPredicate((it) => it is Pressable && (it.label?.contains('Ledger: $name.') ?? false))
      .hitTestable();
  bool isIn(String name) => ledger(name).evaluate().isNotEmpty;

  bool shows(String text) => find.textContaining(text).hitTestable().evaluate().isNotEmpty;

  Future<void> openPhone(WidgetTester tester, {int day = 16}) {
    shared = StreamController();
    return tester.pumpWidget(
      Pursefolk(
        home: PhoneStart(setup, web: web, clock: () => Day(2030, 12, day)),
      ),
    );
  }

  /// A copy of [file], as a phone makes it for the app.
  File copyOf(DemoFile file) => File('${root.path}/copies/${file.name}')
    ..createSync(recursive: true)
    ..writeAsBytesSync(file.bytes);

  Future<void> closePhone(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Nobody waits for what the Mac is still being asked, but it has to end by itself.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> toCamera(WidgetTester tester) async {
    await waitFor(tester, () => shows('Get it from my computer'));
    await tester.tap(find.text('Get it from my computer'));
    await waitFor(tester, () => shows('Scan the code on your computer'));
  }

  Future<void> scan(WidgetTester tester) async {
    await tester.runAsync(sharing.showCode);
    tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen(sharing.code!);
  }

  testPhone('from the first start to an entry on the Mac, and a restart', (tester) async {
    await setUpView(tester, size: phoneSize);
    await tester.runAsync(openMac);
    await openPhone(tester);
    await toCamera(tester);

    await scan(tester);
    await waitFor(tester, () => shows('Net worth'));
    await tester.tap(find.text('Transactions'));
    await waitFor(tester, () => shows('From the Mac'));

    await tester.tap(find.bySemanticsLabel('Add an entry'));
    await waitFor(tester, () => find.byType(EditableText).hitTestable().evaluate().isNotEmpty);
    await tester.enterText(find.byType(EditableText).hitTestable(), '4.50 kopi cash');
    await waitFor(tester, () => shows('Kopi, S\$4.50.'));
    await tester.tap(find.text('Add'));
    await waitFor(tester, () => shows('From the Mac') && shows('Kopi'));
    var onMac = <String?>{};
    final asking = mac.changed.listen((_) async => onMac = await mac.ask(const Payees()));
    addTearDown(asking.cancel);
    await waitFor(tester, () => onMac.contains('Kopi'));

    await closePhone(tester);
    await openPhone(tester);
    await waitFor(tester, () => shows('Net worth'));
    expect(find.byType(ScanScreen), findsNothing);
    await waitFor(tester, () => hasSynced());

    // Its key is gone. It still knows the way to the Mac, so it gets everything by itself.
    await closePhone(tester);
    keys.kept.remove('first');
    await openPhone(tester);
    await waitFor(tester, () => shows('Net worth') && hasSynced());
    await tester.tap(find.text('Transactions'));
    await waitFor(tester, () => shows('From the Mac') && shows('Kopi'));

    // A backup was put on another phone, which has none of what stays on a device.
    await closePhone(tester);
    keys.kept.clear();
    File('${root.path}/phone-secrets.json').deleteSync();
    File('${root.path}/phone-secrets-first.json').deleteSync();
    Directory('${root.path}/phone/unsaved').deleteSync(recursive: true);
    await openPhone(tester);
    await waitFor(tester, () => shows('couldn’t open its ledger any more'));
    await scan(tester);
    await waitFor(tester, () => shows('Net worth'));
    await tester.tap(find.text('Transactions'));
    await waitFor(tester, () => shows('From the Mac') && shows('Kopi'));
    expect(
      Directory('${root.path}/phone').listSync().where((f) => f.path.contains('-until-')),
      hasLength(2),
      reason: 'What was there is kept.',
    );

    await closePhone(tester);
    await tester.runAsync(() => closeSharing(sharing));
    await tester.runAsync(mac.close);
  });

  testPhone('a ledger begins without a computer, with a file that waited, and stays', (
    tester,
  ) async {
    await setUpView(tester, size: phoneSize);
    await openPhone(tester);
    await waitFor(tester, () => shows('Where is your ledger?'));
    await tester.tap(find.text('Privacy'));
    await waitFor(tester, () => shows('Pursefolk keeps your finances on your own devices.'));
    await tester.tap(find.bySemanticsLabel('Back'));
    await settle(tester);
    // An Android phone's way back from the camera.
    await toCamera(tester);
    await tester.binding.handlePopRoute();
    await waitFor(tester, () => shows('Where is your ledger?'));

    final copy = copyOf(Demo(months: 1).files.first);
    shared.add(TakenFiles.copied([copy.path]));
    await waitFor(tester, () => shows(filesWaitForChoice));
    await tester.tap(find.text('Start a new one on this phone'));
    await waitFor(tester, () => shows('new rows in DBS') && shows('Take it back'));
    expect(copy.existsSync(), isFalse);
    expect(shows('computer'), isFalse, reason: 'It isn’t on its way to one.');
    await tester.tap(find.text('Done'));
    await waitFor(tester, () => shows('Net worth'));

    await closePhone(tester);
    await openPhone(tester);
    await waitFor(tester, () => shows('Net worth'));
    expect(shows('Not syncing'), isFalse);
    await closePhone(tester);

    // Its key is gone, and no Mac has it.
    keys.kept.remove('first');
    await openPhone(tester);
    await waitFor(tester, () => shows('it was only here') && shows('Start a new one'));
    await closePhone(tester);
  });

  testPhone('an empty ledger leads to the first entry, and every page opens', (tester) async {
    await setUpView(tester, size: phoneSize);
    await openPhone(tester);
    await waitFor(tester, () => shows('Start a new one on this phone'));
    await tester.tap(find.text('Start a new one on this phone'));
    await waitFor(tester, () => shows('Nothing is here yet'));
    for (final tab in ['Accounts', 'Transactions', 'Reports', 'Overview']) {
      await tester.tap(find.text(tab).hitTestable().last);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.text('Type what you paid'));
    await waitFor(tester, () => find.byType(EditableText).hitTestable().evaluate().isNotEmpty);
    await tester.enterText(find.byType(EditableText).hitTestable(), '4.50 kopi cash');
    await waitFor(tester, () => shows('Kopi') && shows('4.50'));
    await tester.tap(find.text('Add'));
    await waitFor(tester, () => shows('Net worth'));
    await closePhone(tester);
  });

  testPhone('rates that were turned off on the phone stay off', (tester) async {
    await setUpView(tester, size: phoneSize);
    await tester.runAsync(openMac);
    await tester.runAsync(() => mac.change(const _Dollars()));
    asked = 0;
    await openPhone(tester);
    await toCamera(tester);
    await scan(tester);
    await waitFor(tester, () => shows('Net worth') && hasSynced() && asked > 0);
    await tester.tap(find.byType(PageButton).hitTestable());
    await waitFor(tester, () => shows('Prices and exchange rates'));
    await settle(tester);
    await tester.tap(find.text('Prices and exchange rates'));
    await waitFor(tester, () => shows('Turn off') && shows('Fetch now'));
    await settle(tester);
    await tester.tap(find.text('Turn off'));
    await waitFor(tester, () => shows('Turn on'));
    await closePhone(tester);

    // The next day, when it would ask again.
    asked = 0;
    await openPhone(tester, day: 17);
    await waitFor(tester, () => shows('Net worth') && hasSynced());
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(asked, 0);
    await tester.tap(find.byType(PageButton).hitTestable());
    await waitFor(tester, () => shows('Prices and exchange rates'));
    await settle(tester);
    await tester.tap(find.text('Prices and exchange rates'));
    await waitFor(tester, () => shows('Turn on'));
    await settle(tester);
    await tester.tap(find.text('Turn on'));
    await waitFor(tester, () => asked > 0);

    await closePhone(tester);
    await tester.runAsync(() => closeSharing(sharing));
    await tester.runAsync(mac.close);
  });

  testPhone('a file added without the Mac survives a restart, and gets there once', (tester) async {
    await setUpView(tester, size: phoneSize);
    await tester.runAsync(openMac);
    await openPhone(tester);
    await toCamera(tester);
    await scan(tester);
    await waitFor(tester, () => shows('Net worth') && hasSynced());
    await tester.runAsync(() => closeSharing(sharing));

    final copy = copyOf(Demo(months: 1).files.first);
    picked = TakenFiles.copied([copy.path]);
    await tester.tap(find.bySemanticsLabel('Add an entry'));
    await waitFor(tester, () => shows('Or add a bank file'));
    await settle(tester);
    await tester.tap(find.textContaining('Or add a bank file'));
    await waitFor(tester, () => shows('new rows in DBS') && shows('Take it back'));
    expect(copy.existsSync(), isFalse);
    await waitFor(tester, () => shows('the next time Pursefolk is open there'));
    await closePhone(tester);
    expect(await tester.runAsync(() => mac.ask(const FilesQuery())), isEmpty);

    network.port = null;
    await tester.runAsync(() async {
      sharing = sharingOf(
        mac,
        folder: '${root.path}/sharing',
        secrets: TrialSecrets('${root.path}/mac-secrets.json'),
      );
      await sharing.start();
    });
    await openPhone(tester);
    var onMac = <FileInList>[];
    FileShown? shown;
    for (var i = 0; i < 400 && (shown?.source ?? const NoSource()) is NoSource; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        onMac = await mac.ask(const FilesQuery());
        if (onMac.isNotEmpty) shown = await mac.ask(FileQuery(onMac.first.id));
      });
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(shown?.source, isA<TableSource>());
    expect(onMac, hasLength(1));
    expect(shown!.rows, isNotEmpty);

    await closePhone(tester);
    await tester.runAsync(() => closeSharing(sharing));
    await tester.runAsync(mac.close);
  });

  testPhone('what another app shares waits for the ledger, and closes what is over it', (
    tester,
  ) async {
    await setUpView(tester, size: phoneSize);
    await tester.runAsync(openMac);
    await openPhone(tester);
    final files = Demo(months: 1).files, first = copyOf(files.first), last = copyOf(files.last);
    shared.add(TakenFiles.copied([first.path]));
    await waitFor(tester, () => shows(filesWaitForChoice));
    await toCamera(tester);
    await waitFor(
      tester,
      () => shows('Keep Pursefolk open. Your bank file is added as soon as your ledger is here.'),
    );
    expect(first.existsSync(), isTrue);
    await scan(tester);
    await waitFor(tester, () => shows('new rows in DBS'));
    expect(first.existsSync(), isFalse);
    await tester.tap(find.text('Done'));
    await settle(tester);
    unawaited(
      showPhoneSheet<void>(
        tester.element(find.textContaining('Net worth').first),
        (_) => const Text('In the way'),
      ),
    );
    await waitFor(tester, () => shows('In the way'));
    shared.add(TakenFiles.copied([last.path], failed: 1));
    await waitFor(tester, () => shows('Take it back'));
    expect(find.text('In the way'), findsNothing);
    expect(find.text('1 more file'), findsOne);
    await closePhone(tester);
    await tester.runAsync(() => closeSharing(sharing));
    await tester.runAsync(mac.close);
  });

  testPhone('two ledgers from one code, switching, and adding to the other', (tester) async {
    await setUpView(tester, size: phoneSize);
    final several = SeveralMac('${root.path}/several');
    await tester.runAsync(() async {
      await several.fill({'Family': 'Owl', 'Acme': 'Heron'});
      await several.start('Family');
    });
    await openPhone(tester);
    await toCamera(tester);
    final code = await tester.runAsync(() => several.code({'Family', 'Acme'}));
    tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen(code!);
    await waitFor(tester, () => shows('Net worth') && isIn('Family'));

    await tester.tap(find.text('Transactions'));
    await waitFor(tester, () => shows('Owl'));
    await tester.tap(ledger('Family'));
    await waitFor(tester, () => shows('Your ledgers') && shows('Acme'));
    await settle(tester);
    await tester.tap(find.text('Acme').hitTestable());
    await waitFor(tester, () => shows('Heron'));
    expect(shows('Owl'), isFalse, reason: 'The same tab, of the other ledger.');

    await tester.tap(find.bySemanticsLabel('Add an entry'));
    await waitFor(tester, () => shows('Add to Acme'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText).hitTestable(), '4.50 kopi cash');
    await settle(tester);
    await tester.tap(find.text('Acme').hitTestable());
    await waitFor(tester, () => shows('Add this to') && shows('Family'));
    await settle(tester);
    await tester.tap(find.text('Family').hitTestable());
    await waitFor(tester, () => shows('Add to Family') && shows('Kopi, S\$4.50.'));
    await tester.tap(find.text('Add to Family'));
    await waitFor(tester, () => shows('Family: Kopi') && shows('Heron'));
    var onMac = <String?>{};
    final asking = several.link.changed.listen((_) async => onMac = await several.payees);
    addTearDown(asking.cancel);
    await waitFor(tester, () => onMac.contains('Kopi'));

    await closePhone(tester);
    await openPhone(tester);
    await waitFor(tester, () => shows('Net assets') && isIn('Acme'));
    await closePhone(tester);
    await tester.runAsync(several.quit);
  });

  testPhone('it fetches rates itself, because the Mac doesn’t send them', (tester) async {
    await setUpView(tester, size: phoneSize);
    await tester.runAsync(openMac);
    await tester.runAsync(() => mac.change(const _Dollars()));
    asked = 0;
    await openPhone(tester);
    await toCamera(tester);
    expect(asked, 0, reason: 'There is nothing to know the price of yet.');
    await scan(tester);
    await waitFor(tester, () => shows('Net worth') && asked > 0);
    // 20 US dollars at 1.4, less the 12.50 that were spent.
    await waitFor(tester, () => shows('15.50'));

    // Keeping what was fetched counts as a change, which must not go round in circles.
    await waitFor(tester, () => hasSynced());
    final before = asked;
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(asked, before);

    await closePhone(tester);
    await tester.runAsync(() => closeSharing(sharing));
    await tester.runAsync(mac.close);
  });
}

class _Dollars extends LedgerChange<void> {
  const _Dollars();
  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.enter('Added dollars', dollars);
}

/// A Keychain.
class _Keys {
  final kept = <String, String>{};
  KeyStore of(String name) => KeptItem(kept, name);
}
