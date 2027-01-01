import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'browser.dart';
import 'files_support.dart';

const _csv = '''
Savings account of Jane Example 111-222222-3
Date,Narrative,Paid Out,Paid In,Balance
15/11/2030,SALARY,,"4,120.00","8,306.50"
16/11/2030,HILLSIDE RENT,"2,400.00",,"5,906.50"
17/11/2030,BRIGHT POWER,181.00,,"5,725.50"
''';

void main() {
  late Ledger own;
  late Directory folder;
  setUp(() {
    own = Ledger.inMemory();
    folder = Directory.systemTemp.createTempSync('pursefolk-share');
  });
  tearDown(() {
    own.close();
    folder.deleteSync(recursive: true);
  });

  /// The file is imported with a format that a person made, and is on screen.
  Future<App> pumpFile(WidgetTester tester) async {
    final now = LedgerNow(own, folder: FormatsFolder(p.join(folder.path, 'formats')));
    final file = TableFile.of('bank.csv', utf8.encode(_csv))!;
    final labels = FileToLabelQuery(file)
        .answer(now)
        .guess
        .labels(bank: 'My Bank', isOwed: false, currency: 'SGD');
    await tester.runAsync(
      () async =>
          SaveFiles(await ReadFiles.keeping(KeepFormat(file, labels)).make(now, (_) {}))
              .make(now, (_) {}),
    );
    final app = await pumpApp(
      tester,
      own,
      place: const FilesPlace(),
      link: LedgerDesk(own, folder: now.folder),
    );
    await pumpPages(tester);
    return app;
  }

  testApp('shows both files, leaves out a name, and saves what is on screen', (tester) async {
    final app = await pumpFile(tester);
    await tester.tap(find.text('Share this format'));
    await pumpPages(tester);
    expect(find.textContaining('The format reads 3 rows'), findsOne);
    expect(find.text('What you send becomes public'), findsOne);
    expect(find.textContaining('SALARY'), findsNothing);
    expect(find.textContaining('222222'), findsNothing);

    for (final word in ['Jane', 'Example']) {
      await tester.tap(find.text('Leave out “$word”'));
      await pumpPages(tester);
      expect(find.text('Put back “$word”'), findsOne);
    }
    expect(find.textContaining('account of Jane'), findsNothing);
    final shown = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '')
        .where((text) => text.contains('/20'))
        .toList();
    expect(shown, isNotEmpty);

    // A file that is there already isn't written over.
    File(p.join(folder.path, 'my-bank.csv')).writeAsStringSync('mine');
    FileSelectorPlatform.instance = _Folder(folder.path);
    await tester.tap(find.text('Save both files…'));
    await pumpPages(tester);
    expect(File(p.join(folder.path, 'my-bank.csv')).readAsStringSync(), 'mine');
    final sample = File(p.join(folder.path, 'my-bank-2.csv')).readAsStringSync();
    final format = File(p.join(folder.path, 'my-bank-2.toml')).readAsStringSync();
    for (final line in shown) {
      expect(sample, contains(line));
    }
    expect('$sample$format', isNot(contains('Jane')));
    expect(find.text('Both files are in ${folder.path}.'), findsOne);

    await tester.tap(find.text('Done'));
    await pumpPages(tester);
    expect((app.places.current as FilesPlace).isToShare, isFalse);
  });

  testApp('opens the form with nothing filled in', (tester) async {
    final browser = UrlLauncherPlatform.instance = Browser();
    await pumpFile(tester);
    await tester.tap(find.text('Share this format'));
    await pumpPages(tester);
    await tester.ensureVisible(find.text('Open the form'));
    await tester.tap(find.text('Open the form'));
    await pumpPages(tester);
    expect(browser.opened, [
      'https://github.com/roman10/financially/issues/new?template=bank-format.yml',
    ]);
  });

  testApp('fits a small window', (tester) async {
    tester.view.physicalSize = const Size(900, 620) * tester.view.devicePixelRatio;
    await pumpFile(tester);
    await tester.tap(find.text('Share this format'));
    await pumpPages(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Save both files…'), findsOne);
  });

  testApp('isn’t there for a format that comes with the app', (tester) async {
    final demo = Demo(months: 2);
    final files = writeFiles([demo.files.first]);
    final app = await pumpApp(tester, own);
    await runImport(tester, app, [files.path]);
    app.places.open(FilesPlace(fileId: const FilesQuery().answer(LedgerNow(own)).first.id));
    await pumpPages(tester);
    expect(find.text('Enlarge'), findsOne);
    expect(find.text('Share this format'), findsNothing);
  });
}

/// Chooses [path] for every folder that is asked for.
class _Folder extends FileSelectorPlatform {
  _Folder(this.path);
  final String path;

  @override
  Future<String?> getDirectoryPath({String? initialDirectory, String? confirmButtonText}) async =>
      path;
  @override
  Future<String?> getDirectoryPathWithOptions(FileDialogOptions options) async => path;
}
