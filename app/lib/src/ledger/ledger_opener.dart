import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:views/views.dart';

import '../parts/this_device.dart';
import 'key_store.dart';

/// Opens the person's ledger with the key in [keys], and makes both the first time. Without [keys]
/// it isn't encrypted.
class LedgerOpener {
  const LedgerOpener({
    required this.path,
    this.keys,
    this.sourceKeys,
    this.formats,
    this.isCompany,
  });

  /// A ledger to try things with, which isn't encrypted, so that `fin` can open it too.
  const LedgerOpener.trial(this.path)
    : keys = null,
      sourceKeys = null,
      formats = null,
      isCompany = null;

  final String path;
  final KeyStore? keys;

  /// For prices. Null if they are only for this time.
  final SourceKeys? sourceKeys;

  /// Where the formats are kept if the ledger shares them with others.
  final String? formats;

  /// Tells whether it is the ledger of a business. Null if nobody knows.
  final Future<bool?> Function()? isCompany;

  /// Where the formats a person made by labelling columns are kept: beside the ledger, as the
  /// files for sharing are, unless it says so in [formats]. A trial ledger has its own, so that trying something out leaves the
  /// person's formats alone.
  String get formatsFolder =>
      formats ?? (keys == null ? '$path-formats' : p.join(p.dirname(path), 'formats'));

  /// Null if there is a ledger and no key for it, which only the person can give. A new one must
  /// never take its place.
  Future<LedgerLink?> open() async {
    final keys = this.keys;
    if (keys == null) return _openWith(null);
    var key = await keys.read();
    if (key == null) {
      if (File(path).existsSync()) return null;
      key = LedgerKey.random();
      // Kept before anything is encrypted with it.
      await keepKey(key);
    }
    try {
      return await _openWith(key);
    } on LedgerTrouble catch (trouble) {
      if (trouble.isWrongKey) return null;
      rethrow;
    }
  }

  /// Throws a [LedgerTrouble] unless [key] is really kept.
  Future<void> keepKey(String key) async {
    await keys!.write(key);
    if (await keys!.read() == key) return;
    throw LedgerTrouble(
      '${ThisDevice.theSecrets} didn’t keep the key of your ledger. '
      '${ThisDevice.howToOpenSecrets}',
    );
  }

  Future<LedgerLink> _openWith(String? key) async => LedgerWorker.open(
    path,
    key: key,
    formatsFolder: formatsFolder,
    isCompany: await isCompany?.call(),
  );

  /// Opens it with a recovery key, given in [text] with anything around it, and keeps the key.
  Future<LedgerLink> recover(String text) async {
    final key = LedgerKey.find(text);
    if (key == null) {
      throw const LedgerTrouble(
        'This isn’t a whole recovery key. It has 7 groups of 4 letters and digits.',
      );
    }
    final LedgerLink link;
    try {
      link = await _openWith(key);
    } on LedgerTrouble catch (trouble) {
      if (!trouble.isWrongKey || await keys!.read() != key) rethrow;
      throw LedgerTrouble(
        'This is the key that ${ThisDevice.secrets} has too, so the ledger’s file must be damaged. '
        'Put back ledger.fin from a backup, and open the app again.',
      );
    }
    try {
      await keys!.write(key);
    } on LedgerTrouble {
      await link.close();
      rethrow;
    }
    return link;
  }

  /// The text of the file that “Save Recovery Key…” makes. Null if there is no key. [name] tells it
  /// apart from those of other ledgers.
  Future<String?> recoveryText({String name = ''}) async {
    final key = await keys?.read();
    return key == null
        ? null
        : '''
Pursefolk recovery key${name.isEmpty ? '' : ' for $name'}

$key

It opens your ledger when ${ThisDevice.secrets} has lost the key, or on another
computer. It also opens what this ${ThisDevice.name} shares with your phones, and whoever has it can shut
them out.
Keep it where only you can find it, such as a password manager or on paper, and away from
copies of the ledger: whoever has both can read everything in it.
''';
  }
}
