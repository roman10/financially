import 'package:paired_store/paired_store.dart';

/// How devices find each other. Those with other names never meet, so a trial version of the app
/// needs names of its own.
///
/// Never change the names of a released version: devices that are paired already would be lost.
class WifiNames {
  const WifiNames({required this.codeScheme, required this.discovery, required this.port});

  /// What the text of a QR code starts with.
  final String codeScheme;
  final LanDiscovery discovery;

  /// The host takes another one if this is in use.
  final int port;

  LanStores stores(SecretStore secrets) =>
      LanStores(secrets: secrets, discovery: discovery, preferredPort: port);
}
