import 'dart:io';

import 'package:path/path.dart' as p;

/// How the names of files end that a folder is searched for.
const _bankFileEndings = {'.csv', '.xls', '.xlsx', '.pdf'};

/// Whether something called [name] can be a bank's file.
bool isBankFile(String name) => _bankFileEndings.contains(p.extension(name).toLowerCase());

/// A larger ZIP file in a folder is of something else, and isn't opened to see what is in it.
const _largestZip = 32 << 20;

/// The files in what a person asked to import: files and folders, in any order.
class Found {
  Found._(this._top, this._check);

  /// If they [areApart], the folders that they are in say nothing, as with copies from another app.
  ///
  /// It waits at each file and folder, so that whatever else runs can go on meanwhile. [check] is called
  /// after that, and can throw to stop the search.
  static Future<Found> search(
    List<String> paths, {
    bool areApart = false,
    void Function()? check,
  }) async {
    final found = Found._(areApart ? null : _folderOf(paths), check ?? () {});
    for (final path in paths) {
      await found._add(path);
    }
    return found;
  }

  Future<void> _add(String path) async {
    final type = await FileSystemEntity.type(path);
    _check();
    if (type == FileSystemEntityType.notFound) {
      missing.add(path);
    } else if (type == FileSystemEntityType.directory) {
      await _addFolder(Directory(path));
    } else if (await _isNew(path)) {
      await _isBeancount(path) ? beancount.add(path) : bankFiles[path] = _placeOf(path);
    }
  }

  /// What was asked for and isn't there.
  final missing = <String>[];

  final beancount = <String>[];

  /// By path, with what to call them: their place in the folder that everything named is in.
  final bankFiles = <String, String>{};

  /// How many files in folders are of a kind that isn't read, by the ending of their names.
  final otherKinds = <String, int>{};

  /// Files and folders that couldn't be read, with the reason.
  final unreadable = <(String name, String reason)>[];

  /// Null if a file is only called what its own name is.
  final String? _top;
  final void Function() _check;
  final _seen = <String>{};

  /// The one folder in [paths], or else the innermost folder that all of them are in.
  static String _folderOf(List<String> paths) {
    if (paths case [final path] when FileSystemEntity.isDirectorySync(path)) return path;
    var folder = p.dirname(p.absolute(paths.first));
    while (folder != p.dirname(folder) &&
        !paths.every((path) => p.isWithin(folder, p.absolute(path)))) {
      folder = p.dirname(folder);
    }
    return folder;
  }

  /// A file that a person names can be called anything, so what is in it decides.
  static Future<bool> _isBeancount(String path) async {
    final ending = _ending(path);
    if (ending == '.beancount' || ending == '.bean') return true;
    if (ending == '.zip' || isBankFile(path)) return false;
    try {
      return _beancountLine.hasMatch(await File(path).readAsString());
    } on FileSystemException {
      return false;
    }
  }

  static final _beancountLine = RegExp(
    r'^(\d{4}[-/]\d{1,2}[-/]\d{1,2}[ \t]+([a-z]+|[*!&#?%])[ \t]|(option|include|plugin)[ \t]+")',
    multiLine: true,
  );

  static Future<bool> _isSmallZip(String path) async =>
      _ending(path) == '.zip' && await File(path).length() <= _largestZip;

  String _placeOf(String path) => switch (_top) {
    null => p.basename(path),
    final top => p.relative(path, from: top),
  };

  static String _ending(String path) => p.extension(path).toLowerCase();

  /// Whether the file or folder at [path] hasn't been found by another way already.
  Future<bool> _isNew(String path) async {
    final isNew = _seen.add(await File(path).resolveSymbolicLinks());
    _check();
    return isNew;
  }

  Future<void> _addFolder(Directory folder) async {
    try {
      if (!await _isNew(folder.path)) return;
      final inside = await folder.list().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      _check();
      for (final entity in inside) {
        final path = entity.path;
        if (p.basename(path).startsWith('.')) continue;
        if (entity is Directory) {
          await _addFolder(entity);
        } else if (entity is Link) {
          unreadable.add((_placeOf(path), 'this link leads nowhere.'));
        } else if (isBankFile(path) || await _isSmallZip(path)) {
          if (await _isNew(path)) bankFiles[path] = _placeOf(path);
        } else {
          otherKinds[_ending(path)] = (otherKinds[_ending(path)] ?? 0) + 1;
        }
      }
    } on FileSystemException catch (e) {
      unreadable.add((folder.path, whyUnreadable(e)));
    }
  }
}

String whyUnreadable(FileSystemException e) => '${e.osError?.message ?? e.message}.';
