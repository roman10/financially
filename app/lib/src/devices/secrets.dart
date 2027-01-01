import 'dart:convert';
import 'dart:io';

import 'package:paired_store/paired_store.dart';

import '../ledger/device_secrets.dart';

/// The secrets of sharing, beside the ledger's own key.
class KeychainSecrets implements SecretStore {
  KeychainSecrets(String service) : _secrets = DeviceSecrets('$service.sharing');
  final DeviceSecrets _secrets;

  static const _orElse = 'didn’t give the app what it needs to reach your other devices.';

  @override
  Future<String?> read(String name) => _secrets.read(name, orElse: _orElse);
  @override
  Future<void> write(String name, String value) => _secrets.write(name, value, orElse: _orElse);
  @override
  Future<void> delete(String name) => _secrets.write(name, null, orElse: _orElse);

  Future<void> deleteAll() => _secrets.deleteAll(orElse: _orElse);
}

/// In a file that anyone can read, only for a ledger to try things with.
class TrialSecrets implements SecretStore {
  TrialSecrets(String path) : _file = File(path);
  final File _file;

  Map<String, Object?> get _all {
    final text = _file.existsSync() ? _file.readAsStringSync() : '';
    return text.isEmpty ? {} : jsonDecode(text) as Map<String, Object?>;
  }

  @override
  Future<String?> read(String name) async => _all[name] as String?;
  @override
  Future<void> write(String name, String value) async => _file
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({..._all, name: value}));
  @override
  Future<void> delete(String name) async {
    if (_file.existsSync()) _file.writeAsStringSync(jsonEncode(_all..remove(name)));
  }
}
