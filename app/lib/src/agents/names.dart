import 'package:flutter/foundation.dart';

import '../ledger/ledger_switcher.dart';
import '../ledger/ledgers.dart';

/// Where AI apps on this computer reach the app. It is in what each was given when it was connected, so
/// it can't be another one the next time.
const agentsPort = kReleaseMode ? releasePort : devPort;

/// Never change it: every AI app that is connected to a released version would be lost. No system gives
/// ports like these two to programs that ask for any, and IANA has given them to nobody.
const releasePort = 27483;

/// Other than a release has, so that both can be open.
const devPort = 27484;

/// What an AI app calls this build with the ledger that is open, in its own settings. Two builds or two
/// ledgers under one name there would replace each other. Some apps take only letters, digits and hyphens.
String serverName({LedgerSwitcher? switcher, String build = _build}) {
  final app = 'pursefolk$build';
  if (switcher == null || !switcher.isMany) return app;
  final current = switcher.current, name = _plain(current);
  final isShared = switcher.ledgers.any((other) => other.id != current.id && _plain(other) == name);
  // A name in other letters leaves nothing, and two can leave the same.
  return [app, if (name.isNotEmpty) name, if (name.isEmpty || isShared) _end(current.id)].join('-');
}

const _build = kReleaseMode
    ? ''
    : kProfileMode
    ? '-qa'
    : '-debug';

String _plain(NamedLedger ledger) {
  final plain = ledger.title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
  // With the name of a tool behind it, some apps take no more than 64 letters.
  final short = plain.length > 20 ? plain.substring(0, 20) : plain;
  return short.replaceAll(RegExp(r'^-+|-+$'), '');
}

String _end(String id) {
  final plain = id.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  return plain.length > 6 ? plain.substring(plain.length - 6) : plain;
}
