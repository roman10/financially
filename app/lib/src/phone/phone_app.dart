import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prices/sources.dart' show Web;

import '../devices/names.dart';
import '../devices/secrets.dart';
import '../ledger/key_store.dart';
import '../ledger/ledgers.dart';
import '../safety/device_check.dart';
import '../safety/safety.dart';
import 'camera_scanner.dart';
import 'phone_device.dart';
import 'phone_start.dart';

/// The app on a phone, put together with what the system gives it.
(Widget, Safety) phoneApp(Web web) => (
  PhoneStart(_setup, web: web),
  Safety(check: SystemCheck(), store: KeychainSafetyStore(() async => _service)),
);

const _service = 'pursefolk';

Future<PhoneSetup> _setup() async {
  // The pages are made for a phone that is held upright.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final (:support, :unsaved) = await PhoneDevice.folders();
  return PhoneSetup(
    ledgers: PhoneSetup.ledgersIn(
      support,
      unsaved: unsaved,
      list: const Keychain.list(_service),
      keysOf: (id) => Ledgers.keychainOf(_service, id),
      sourceKeys: const Keychain(_service).sourceKeys,
      secretsOf: (id) => KeychainSecrets(Ledgers.keychainOf(_service, id).sharingService),
      forgetSecrets: (id) =>
          KeychainSecrets(Ledgers.keychainOf(_service, id).sharingService).deleteAll(),
      hostSecrets: KeychainSecrets('$_service.this-phone'),
    ),
    folder: support,
    unsaved: unsaved,
    names: wifiNames,
    deviceName: PhoneDevice.name,
    openSettings: PhoneDevice.openSettings,
    pickFiles: PhoneDevice.chooseFiles,
    shared: PhoneDevice.shared(),
    scanner: cameraScanner,
  );
}
