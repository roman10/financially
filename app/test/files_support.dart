import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pursefolk/src/files/import_flow.dart';
import 'package:pursefolk/src/files/take_files.dart';

import '../../packages/pdf_text/test/pdf_writer.dart' show pdf, typed;

import 'support.dart';

export 'package:pursefolk/src/files/take_files.dart' show TakenFiles;

export 'support.dart';

/// A bill that opens only with [password]. Its pages say [pages].
DemoFile locked(String name, List<String> pages, String password) =>
    (name: name, bytes: pdf([for (final page in pages) typed(page)], password: password));

/// Lets what takes real time come to an end: pictures of pages, and what follows an import.
Future<void> pumpPages(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  await tester.pumpAndSettle();
}

/// A new folder with [files] in it, until the test is over.
Directory writeFiles(Iterable<DemoFile> files) {
  final folder = Directory.systemTemp.createTempSync('pursefolk-files');
  for (final (:name, :bytes) in files) {
    File('${folder.path}/$name').writeAsBytesSync(bytes);
  }
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder;
}

/// Imports [paths], which reads real files, and lets the screen show what came of it. Stops when
/// [until] files have been read, if that is given. [copies] are as in [TakenFiles]. The rest comes with [finishImport].
Future<void> runImport(
  WidgetTester tester,
  App app,
  List<String> paths, {
  List<String> copies = const [],
  int? until,
}) async {
  final ImportFlow(:take) = app.imports;
  final files = TakenFiles(paths, copies: copies);
  await tester.runAsync(() async {
    final done = take(files);
    if (until == null) return done;
    // The rest is read when the test lets real time pass again.
    addTearDown(() => done);
    await _once(app.imports, () => app.imports.progress?.done == until);
  });
  await tester.pumpAndSettle();
}

/// Reads the files that [runImport] left.
Future<void> finishImport(WidgetTester tester, App app) async {
  await tester.runAsync(() => _once(app.imports, () => app.imports.progress == null));
  await tester.pumpAndSettle();
}

Future<void> _once(Listenable changes, bool Function() isSo) {
  final done = Completer<void>();
  void onChange() {
    if (isSo() && !done.isCompleted) done.complete();
  }

  changes.addListener(onChange);
  return done.future.whenComplete(() => changes.removeListener(onChange));
}
