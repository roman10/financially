/// Where the tests that ask Beancount find what they need.
///
/// The script that asks it is private, because Beancount is GPL, so its path isn't written down
/// here: set `LEDGER_ORACLE` to it. Without that, a test that needs it says so and is skipped, here
/// and in the public copy of the app, which doesn't have the script at all.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// This package, whether the tests run from it or from the root of the workspace.
final package = Directory('test').existsSync() ? '.' : 'packages/ledger';

/// `oracle.py`, which uses Beancount as a black box. Empty when nobody said where it is.
final oracle = Platform.environment['LEDGER_ORACLE'] ?? '';

/// The Python that has Beancount, and the programs that come with it. `BEANCOUNT_PYTHON` names it,
/// as it does for the tools, and pipx's own place is where it is looked for otherwise.
final python =
    Platform.environment['BEANCOUNT_PYTHON'] ??
    p.join(Platform.environment['HOME'] ?? '', '.local/pipx/venvs/beancount/bin/python');
final example = p.join(p.dirname(python), 'bean-example');

/// Why a test that needs the oracle and `programs` can't run, or null if it can.
String? without(List<String> programs) {
  if (oracle.isEmpty) {
    return 'Needs LEDGER_ORACLE, which says where the private oracle.py is';
  }
  final missing = [oracle, ...programs].where((path) => !File(path).existsSync());
  return missing.isEmpty ? null : 'Needs ${missing.join(' and ')}';
}
