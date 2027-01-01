import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:views/views.dart';

import '../ledger/ledger_opener.dart';
import 'toasts.dart';

/// Asks where to save the recovery key of the ledger that [opener] opens. [name] is the one of the
/// ledger, if there are several.
Future<void> saveRecoveryKey(LedgerOpener opener, Toasts toasts, {String name = ''}) async {
  try {
    final text = await opener.recoveryText(name: name);
    if (text == null) return;
    final isSaved = await saveText(
      text,
      name: 'Pursefolk Recovery Key${name.isEmpty ? '' : ' ${inFileName(name)}'}.txt',
      what: 'The recovery key',
    );
    if (!isSaved) return;
    toasts.show(
      'Recovery key${name.isEmpty ? '' : ' for $name'} saved. Keep it where only you can find it',
    );
  } on LedgerTrouble catch (trouble) {
    toasts.trouble(trouble);
  }
}

/// A ledger's name without what a Mac doesn't take in the name of a file.
String inFileName(String name) => name.replaceAll(RegExp(r'[/:\\]'), '-');

/// Asks where to save [text], and says whether the person did. Throws a [LedgerTrouble] with [what]
/// it is if that didn't work.
Future<bool> saveText(String text, {required String name, required String what}) =>
    saveBytes(utf8.encode(text), name: name, what: what, kind: 'Text');

/// The same with a file that isn't a text. [kind] is what the system calls such files.
Future<bool> saveBytes(
  Uint8List bytes, {
  required String name,
  required String what,
  required String kind,
}) async {
  try {
    final to = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [
        XTypeGroup(label: kind, extensions: [name.split('.').last]),
      ],
    );
    if (to == null) return false;
    await XFile.fromData(bytes).saveTo(to.path);
    return true;
  } on Exception catch (e) {
    throw LedgerTrouble('$what wasn’t saved. Choose another place.', details: '$e');
  }
}
