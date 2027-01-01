import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:views/views.dart';

/// What the app asks the system to keep, and under which names. A released app finds its ledgers' keys
/// by these names, so a test that fails here means that people lose theirs.
void main() {
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const service = 'com.example.app', other = '0123456789abcdef';

  /// By the name of the service, then by that of the secret. On Linux the plugin ignores the service
  /// and keeps one item for all of the app, and so does this.
  final kept = <String, Map<String, String>>{};
  const oneItem = 'all of the app';
  var isLocked = false, isThere = true;

  setUp(() {
    kept.clear();
    isLocked = false;
    isThere = true;
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (isLocked) throw PlatformException(code: 'KeyringLocked');
        if (!isThere) throw PlatformException(code: 'Libsecret error');
        final asked = call.arguments as Map<Object?, Object?>, key = asked['key'] as String?;
        final options = asked['options']! as Map<Object?, Object?>;
        final own = kept[options['accountName'] as String? ?? oneItem] ??= {};
        switch (call.method) {
          case 'read':
            return own[key];
          case 'write':
            own[key!] = asked['value']! as String;
          case 'readAll':
            return {...own};
          case 'delete':
            own.remove(key);
          case 'deleteAll':
            own.clear();
          default:
            throw MissingPluginException(call.method);
        }
        return null;
      },
    );
  });

  void testDesktop(String name, Future<void> Function() body) => testWidgets(
    name,
    (_) => body(),
    variant: const TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.linux}),
  );

  void testMac(String name, Future<void> Function() body) => testWidgets(
    name,
    (_) => body(),
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testMac('everything is where a released app looks for it', () async {
    final ledgers = Ledgers.inKeychain('/nowhere', service);
    await ledgers.list.write('names');
    await ledgers.keysOf!(NamedLedger.first).write('first key');
    await ledgers.keysOf!(other).write('other key');
    await ledgers.sourceKeys!.write('source', 'price key');
    await ledgers.secretsOf!(NamedLedger.first).write('shared-ledger', 'first shared');
    await ledgers.secretsOf!(other).write('shared-ledger', 'other shared');
    await ledgers.hostSecrets!.write('this-mac', 'host id');
    expect(kept, {
      service: {
        'ledgers': 'names',
        'ledger': 'first key',
        'ledger-$other': 'other key',
        'prices-source': 'price key',
      },
      '$service.sharing': {'shared-ledger': 'first shared'},
      '$service.$other.sharing': {'shared-ledger': 'other shared'},
      '$service.this-mac.sharing': {'this-mac': 'host id'},
    });
  });

  void testLinux(String name, Future<void> Function() body) => testWidgets(
    name,
    (_) => body(),
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testLinux('all is in one item, each under the name of its service', () async {
    final ledgers = Ledgers.inKeychain('/nowhere', service);
    await ledgers.keysOf!(NamedLedger.first).write('first key');
    await ledgers.keysOf!(other).write('other key');
    await ledgers.secretsOf!(NamedLedger.first).write('shared-ledger', 'first shared');
    await ledgers.secretsOf!(other).write('shared-ledger', 'other shared');
    expect(kept, {
      oneItem: {
        '$service/ledger': 'first key',
        '$service/ledger-$other': 'other key',
        '$service.sharing/shared-ledger': 'first shared',
        '$service.$other.sharing/shared-ledger': 'other shared',
      },
    });
  });

  testLinux('a keyring that is locked or missing isn’t taken for one without a key', () async {
    Matcher says(String message) =>
        throwsA(isA<LedgerTrouble>().having((trouble) => trouble.message, 'message', message));
    const key = Keychain(service);
    isLocked = true;
    await expectLater(
      key.read(),
      says('Your keyring didn’t give the app the key of your ledger. Unlock it and try again.'),
    );
    isLocked = isThere = false;
    await expectLater(
      key.read(),
      says(
        'Your keyring didn’t give the app the key of your ledger. Check that one is running, such as '
        'GNOME Keyring or KWallet, and try again.',
      ),
    );
  });

  testDesktop(
    'forgetting what one ledger shared leaves all keys and other ledgers alone',
    () async {
      final ledgers = Ledgers.inKeychain('/nowhere', service);
      for (final id in [NamedLedger.first, other]) {
        await ledgers.keysOf!(id).write('key of $id');
        await ledgers.secretsOf!(id).write('shared-ledger', id);
      }
      await ledgers.forgetSecrets!(NamedLedger.first);
      expect(await ledgers.secretsOf!(NamedLedger.first).read('shared-ledger'), isNull);
      expect(await ledgers.secretsOf!(other).read('shared-ledger'), other);
      for (final id in [NamedLedger.first, other]) {
        expect(await ledgers.keysOf!(id).read(), 'key of $id');
      }
    },
  );

  testMac('a locked Keychain isn’t taken for one without a key', () async {
    isLocked = true;
    Matcher says(String message) =>
        throwsA(isA<LedgerTrouble>().having((trouble) => trouble.message, 'message', message));
    const key = Keychain(service);
    await expectLater(
      key.read(),
      says('The Keychain didn’t give the app the key of your ledger. Unlock it and try again.'),
    );
    await expectLater(
      key.write('new'),
      says('The Keychain didn’t take the key of your ledger. Unlock it and try again.'),
    );
    await expectLater(
      KeychainSecrets(service).deleteAll(),
      says(
        'The Keychain didn’t give the app what it needs to reach your other devices. '
        'Unlock it and try again.',
      ),
    );
  });
}
