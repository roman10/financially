import 'dart:io';

import 'package:importer/importer.dart';
import 'package:path/path.dart' as p;

import '../ledger/link.dart';

/// Where the formats a person made by labelling the columns of a file are kept, in a folder next to
/// the ledgers of a Mac, for all of them. Each is a small file that says how one bank lays out one kind
/// of file, in the same language as the formats that come with the app, so that a person can read and
/// change it. See the README of `packages/importer/formats`.
///
/// A ledger gets a copy of each that one of its files was read with, so that the other devices it is
/// shared with have it too, see `Ledger.formats`.
class FormatsFolder {
  const FormatsFolder(this.path);

  /// It is made when the first format is kept.
  final String path;

  /// A file that can't be read as a format is left out, and [trouble] says why.
  List<Format> formats() => formatsIn(path, onTrouble: (_) {});

  /// One plain sentence for each file in the folder that can't be read as a format, which can only
  /// happen if somebody has changed one by hand.
  List<String> get trouble {
    final said = <String>[];
    formatsIn(path, onTrouble: said.add);
    return said;
  }

  /// The names of the files here, also of those that can't be read as a format. A new one needs another.
  Set<String> get taken => {for (final file in _files) p.basenameWithoutExtension(file)};

  /// Keeps [toml] as the format [id], and gives back the path it was written to.
  ///
  /// Throws a [LedgerTrouble] if it isn't a format, or if it would take the place of one that
  /// comes with the app, which would quietly change how files of that bank are read.
  String keep(String id, String toml) {
    final Format format;
    try {
      format = Format.parse(toml, source: 'This format');
    } on FormatException {
      throw const LedgerTrouble(
        'Nothing could be made of these columns. Say what each of them holds and try again.',
      );
    }
    if (format.id != id) {
      throw LedgerTrouble('This format is called ${format.id} and not $id.');
    }
    if (builtInFormats().any((other) => other.id == id)) {
      throw LedgerTrouble(
        'The app has a format called $id already, so this one needs another name.',
      );
    }
    final file = p.join(path, '$id.toml');
    Directory(path).createSync(recursive: true);
    File(file).writeAsStringSync(toml);
    return file;
  }

  /// Deletes the format [id], if it is here.
  void forget(String id) {
    final file = File(p.join(path, '$id.toml'));
    if (file.existsSync()) file.deleteSync();
  }

  List<String> get _files {
    final directory = Directory(path);
    if (!directory.existsSync()) return [];
    return [
      for (final file in directory.listSync().whereType<File>())
        if (p.extension(file.path).toLowerCase() == '.toml') file.path,
    ];
  }
}
