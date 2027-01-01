import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phones can be paired with other computers than a Mac, and can't tell which it is.
void main() {
  /// The lines with words in [folder], without its comments.
  List<String> linesOf(String folder) => [
    for (final file in Directory(folder).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart') && !file.path.endsWith('this_device.dart'))
        for (final line in file.readAsLinesSync())
          if (!line.trimLeft().startsWith('//') && line.contains("'")) '${file.path}: $line',
  ];

  test('nothing that a phone says takes the computer for a Mac', () {
    final lines = [...linesOf('lib/src/phone'), ...linesOf('../packages/views/lib')];
    expect(lines, contains(contains('your computer')));
    expect(lines.where(RegExp(r"'.*\bMac\b").hasMatch), isEmpty);
    expect(File('ios/Runner/Info.plist').readAsStringSync(), isNot(contains('your Mac')));
  });

  test('a desktop asks what it is called and where its secrets are', () {
    final lines = linesOf('lib/src');
    expect(lines, contains(contains(r'this ${ThisDevice.name}')));
    expect(
      lines.where(RegExp(r"'.*\b([Tt]his Mac|[Tt]he Keychain|System Settings)\b").hasMatch),
      isEmpty,
    );
  });
}
