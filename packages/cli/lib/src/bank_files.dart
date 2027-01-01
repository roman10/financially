import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;

import 'command.dart';

/// For commands that read bank files with the built-in formats and a person's own.
mixin UsesFormats on FinCommand {
  /// `FIN_FORMATS`, used if there is no option.
  String? get formatsFolder;

  void addFormatsOption() => argParser.addOption(
    'formats',
    help: 'A folder with formats of your own. FIN_FORMATS sets it for good.',
    valueHelp: 'FOLDER',
  );

  List<Format> ownFormats() {
    final folder = argResults!.option('formats') ?? formatsFolder;
    if (folder == null || folder.isEmpty) return const [];
    if (!Directory(folder).existsSync()) throw Stop('There is no folder at $folder with formats.');
    return formatsIn(folder);
  }
}

/// Reads the file at [path], or throws [NotRecognised] or a [FileSystemException].
StatementFile readBankFile(String path, List<Format> formats, {String? name}) =>
    readStatement(name ?? p.basename(path), File(path).readAsBytesSync(), formats);
