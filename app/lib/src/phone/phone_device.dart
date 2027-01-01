import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:views/views.dart' show LedgerTrouble;

import '../files/take_files.dart';

/// What `PhoneChannel.kt` and `AppDelegate.swift` do for the app.
abstract final class PhoneDevice {
  static const _channel = MethodChannel('pursefolk/phone');

  /// The app's own folder, and one that is never in a backup. Both exist.
  static Future<({String support, String unsaved})> folders() async {
    final found = (await _channel.invokeMapMethod<String, String>('folders'))!;
    return (support: found['support']!, unsaved: found['unsaved']!);
  }

  /// What the person called this phone, or its model if the app may not know.
  static Future<String?> name() => _channel.invokeMethod('deviceName');

  /// The bank files that the person chooses, or none. The phone makes copies of them for the app.
  static Future<TakenFiles> chooseFiles() async => defaultTargetPlatform == TargetPlatform.iOS
      ? TakenFiles.copied([
          for (final file in await openFiles(acceptedTypeGroups: const [_onIPhone])) file.path,
        ])
      : _copied(await _channel.invokeMapMethod('chooseFiles', _onAndroid));

  /// The backup that the person chooses, or none. No phone knows this kind of file, so any can be chosen.
  static Future<TakenFiles> chooseBackup() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return _copied(await _channel.invokeMapMethod('chooseBackup'));
    }
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(uniformTypeIdentifiers: ['public.data']),
      ],
    );
    return TakenFiles.copied([?file?.path]);
  }

  /// Lets the person choose where a copy of the file at [path] goes. True once it is there, and false if
  /// they cancelled.
  static Future<bool> saveFile(String path) async {
    try {
      return (await _channel.invokeMethod<bool>('saveFile', path))!;
    } on PlatformException {
      throw const LedgerTrouble(
        'The file couldn’t be saved there, so there is no new backup. Try another place.',
      );
    }
  }

  static const _onIPhone = XTypeGroup(
    uniformTypeIdentifiers: [
      'com.adobe.pdf',
      'public.comma-separated-values-text',
      'public.tab-separated-values-text',
      'public.plain-text',
      'com.microsoft.excel.xls',
      'org.openxmlformats.spreadsheetml.sheet',
      'public.zip-archive',
    ],
  );

  /// Android goes by what the app that has the file says about it. Many call a CSV file a plain text, an
  /// Excel file, or nothing in particular.
  static const _onAndroid = [
    'application/pdf',
    'text/csv',
    'text/comma-separated-values',
    'text/tab-separated-values',
    'text/plain',
    'application/csv',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/zip',
    'application/x-zip-compressed',
    'application/octet-stream',
  ];

  /// What other apps share with this one, also what opened it. Listen to it once.
  static Stream<TakenFiles> shared() {
    late final StreamController<TakenFiles> files;
    Future<void> take() async {
      final taken = _copied(await _channel.invokeMapMethod('takeShared'));
      if (taken.paths.isNotEmpty || taken.failed > 0) files.add(taken);
    }

    files = StreamController(
      onListen: () {
        _channel.setMethodCallHandler((call) async {
          if (call.method == 'shared') await take();
        });
        unawaited(take());
      },
      onCancel: () => _channel.setMethodCallHandler(null),
    );
    return files.stream;
  }

  static TakenFiles _copied(Map<String, Object?>? made) => TakenFiles.copied([
    ...?(made?['paths'] as List?)?.cast<String>(),
  ], failed: made?['failed'] as int? ?? 0);

  /// The settings of this app, where the person allows the camera and the local network.
  static Future<void> openSettings() => _channel.invokeMethod('openSettings');
}
