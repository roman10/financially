import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pursefolk/src/about/about_sheets.dart';
import 'package:pursefolk/src/about/contact.dart';
import 'package:pursefolk/src/about/licences.dart';
import 'package:pursefolk/src/about/privacy.dart';

import 'support.dart';

void main() {
  final policy = File('assets/privacy.md').readAsStringSync();

  test('all of the privacy policy is read, and nothing of its Markdown is left', () {
    final parts = partsOf(policy);
    final texts = [
      for (final part in parts)
        ...switch (part) {
          PolicyHeading(:final text) ||
          PolicyText(:final text) ||
          PolicyPoint(:final text) => [text],
          PolicyRow(:final cells) => [for (final (_, text) in cells) text],
        },
    ];
    for (final text in texts) {
      expect(text, isNot(matches(RegExp(r'^[#|-]|\n'))));
      expect('**'.allMatches(text).length.isEven, isTrue, reason: text);
    }
    String words(String text) => text.replaceAll(RegExp(r'[\s#|*-]+'), '');
    final asked = parts.whereType<PolicyRow>().toList();
    expect(asked, isNotEmpty);
    expect(asked.map((row) => row.cells.length).toSet(), {3});
    // Its title is that of the page, and a table has its own once.
    final titles = [for (final (title, _) in asked.first.cells) title].join();
    expect(
      words(texts.join()),
      words(policy.substring(policy.indexOf('\n'))).replaceFirst(words(titles), ''),
    );
  });

  test('what is only for us isn’t in it', () {
    expect(policy, isNot(contains('pproved')));
    expect(policy, contains(contactAddress));
  });

  testWidgets('the licences of the libraries that aren’t Dart are among them', (tester) async {
    // Flutter's own list is too long to be read within a test.
    LicenseRegistry.reset();
    addLicences();
    final names = (await tester.runAsync(readLicences))!;
    for (final name in [
      'Figtree',
      'Fraunces',
      'libsodium',
      'ONNX Runtime',
      'PDFium',
      'PP-OCRv6',
      'Pursefolk',
      'SQLite3 Multiple Ciphers',
    ]) {
      final text = names.firstWhere((licences) => licences.name == name).text;
      expect(text.map((it) => it.text).join(), contains(RegExp('[Cc]opyright')), reason: name);
    }
  });

  test('the licence in the app is the one of the repository', () {
    final shown = File('assets/licenses/Pursefolk.txt').readAsStringSync();
    // Without its Markdown, and with each point on one line, which is how the app can show it.
    final exception = File('../LICENSE-EXCEPTION.md')
        .readAsStringSync()
        .replaceAll(RegExp('^#+ ', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (link) => link[1]!)
        .replaceAll(RegExp('\n +'), ' ');
    expect(shown, '$exception\n${File('../LICENSE').readAsStringSync()}');
  });

  test('the Mac names the licence and the source in its About window', () {
    final config = File('macos/Runner/Configs/AppInfo.xcconfig').readAsStringSync();
    final shown = RegExp('PRODUCT_COPYRIGHT = (.*)').firstMatch(config)![1]!;
    expect(shown, contains('AGPL'));
    expect(shown, contains(sourceAddress.replaceFirst('https://', '')));
    expect(shown, isNot(contains('//')), reason: 'It would start a comment.');
  });

  testApp('the menus of a computer lead to all three', (tester) async {
    LicenseRegistry.reset();
    addLicences();
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger);
    final navigator = Navigator.of(tester.element(find.byWidget(app.child)));
    Future<void> shows(Future<void> Function(NavigatorState) show, Finder what) async {
      final open = show(navigator);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(what, findsWidgets);
      await tester.tap(find.text('Close').last);
      await tester.pumpAndSettle();
      await open;
    }

    await shows(showHelp, find.text(contactAddress));
    await shows(showPrivacy, find.textContaining('We have no server'));
    await shows(showLicences, find.text('Figtree'));
    await shows(showLicences, find.text(sourceAddress));
    await shows(showLicences, find.textContaining('GNU Affero General Public License'));
    expect(menus(tester).keys, containsAll(['Help', 'Privacy', 'Licences']));
  });

  test('the App Store hears what kind of app it is', () {
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    expect(
      plist,
      matches(
        RegExp(
          r'<key>LSApplicationCategoryType</key>\s*<string>public\.app-category\.finance</string>',
        ),
      ),
    );
  });
}
