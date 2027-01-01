import 'dart:async';
import 'dart:io';

import '../app.dart';
import '../shell/window.dart';

/// Files and folders that a person gave the app, in any order.
class TakenFiles {
  const TakenFiles(this.paths, {this.copies = const []}) : areApart = false, failed = 0;

  /// What another app gave a phone: copies, each in a folder of its own.
  const TakenFiles.copied(this.paths, {this.failed = 0}) : copies = paths, areApart = true;
  final List<String> paths;

  /// How many more there were that the phone couldn't get.
  final int failed;

  /// Whether the folders that they are in say nothing about them.
  final bool areApart;

  /// Those of [paths] that another app made for this one, as Mail and browsers do. They mustn't stay on
  /// the disk, where nothing encrypts them. Those that are left if the app is killed go when it
  /// starts, see `MainFlutterWindow.swift`, `SharedFiles.swift` and `Copies.kt`.
  final List<String> copies;

  void deleteCopies() {
    for (final path in copies) {
      try {
        File(path).deleteSync(recursive: true);
      } on FileSystemException {
        // It is gone already.
      }
    }
  }
}

/// Every way into the app for files leads here: dropped anywhere in the window, chosen from the
/// menu, or with a button.
Future<void> takeFiles(App app, TakenFiles files) => app.imports.take(files);

Future<void> chooseFiles(App app) async =>
    takeFiles(app, TakenFiles(await DesktopWindow.chooseFiles()));

/// Where the system can't ask for files and folders at once, see [DesktopWindow.choosesBoth].
Future<void> chooseFolders(App app) async =>
    takeFiles(app, TakenFiles(await DesktopWindow.chooseFolders()));
