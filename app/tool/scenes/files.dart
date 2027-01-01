import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../../packages/importer/test/pdf_test.dart' show cards, savings;
import '../../../packages/pdf_text/test/pdf_writer.dart' show pdf, typed;
import '../../../packages/views/test/unknown_banks.dart';
import '../../test/files_support.dart';
import 'scene.dart';

/// Chooses a row of a file of the account [title], [skip] files back.
Future<void> Function(WidgetTester, App) _row(String title, {int skip = 0, int row = 2}) =>
    (tester, app) async {
      final files = await app.ledger.ask(const FilesQuery());
      final file = files.where((file) => file.title.startsWith(title)).elementAt(skip);
      final FileShown(:rows) = (await app.ledger.ask(FileQuery(file.id)))!;
      app.places.replace(FilesPlace(fileId: file.id, line: rows.elementAt(row).line));
      await pumpPages(tester);
    };

/// Imports the first [count] files of the demo, and [more].
Future<void> Function(WidgetTester, App) _import({
  int count = 1000,
  int? until,
  Iterable<DemoFile> more = const [],
}) => (tester, app) async {
  final folder = writeFiles([...Demo().files.take(count), ...more]);
  await runImport(tester, app, [folder.path], until: until);
};

/// Files of banks that the app doesn't know, and two that it can do nothing with.
final _unknown = <DemoFile>[
  for (final MapEntry(key: name, value: text) in harbourTrust(months: 12).entries)
    (name: name, bytes: utf8.encode(text)),
  (
    name: 'lantern-card-nov.pdf',
    bytes: pdf([
      typed(
        'Lantern Card statement of November 2030\n\nDate        Details            Amount\n'
        '04 Nov 2030 KITE CAFE            12.40\n09 Nov 2030 OWL BOOKS            31.00\n'
        '15 Nov 2030 NOVA STORES          39.72\n',
      ),
    ]),
  ),
  (
    name: 'tenancy-agreement.pdf',
    bytes: pdf([
      typed(
        'Tenancy agreement\n\nThis agreement is made between the owner of 14 Kite Street and\n'
        'the person who rents it from the first day of next month on.\n',
      ),
    ]),
  ),
];

/// What Wise calls its transaction history, which has no balances.
final _payments = (
  name: 'wise-transactions-2030.pdf',
  bytes: pdf([
    typed(
      [
        'Wise Example Ltd\nTransaction history\n1 January 2029 - 15 November 2030\n',
        for (var i = 1; i < 9; i++)
          'Spent by you | Kite Cafe         $i EUR\n'
              '$i March 2030 | Transaction: CARD-$i     0.10 SGD    $i.50 ${i.isEven ? 'SGD' : 'USD'}\n',
      ].join('\n'),
    ),
  ]),
);

/// Answers what the app asks about their layout.
Future<void> _said(WidgetTester tester, App app) async {
  await _import(count: 6, more: _unknown)(tester, app);
  await tester.tap(find.text('Yes, add all 12'));
  for (var i = 0; i < 100; i++) {
    await pumpPages(tester);
    if (app.imports.progress == null) break;
  }
}

const _long =
    'Joint savings for the house in Punggol, the renovation, and everything the bank adds to it';

/// Names that are longer than there is room for, everywhere on the screen.
Future<void> _longNames(WidgetTester tester, App app) async {
  final [dbs, ...] = Demo().files;
  final bank = writeFiles([
    (name: '$_long, downloaded again.csv', bytes: dbs.bytes),
    (name: '$_long.csv', bytes: utf8.encode('Item,Count\nSocks,4\n')),
  ]);
  final own = writeFiles([
    (
      name: '$_long.beancount',
      bytes: utf8.encode(
        '2029-10-01 open Assets:Tin\n2029-10-02 * "$_long" "$_long"\n'
        '  Expenses:Household:Everything-For-The-House-And-The-Garden  1234567890.12 SGD\n'
        '  Assets:Tin\n',
      ),
    ),
  ]);
  await runImport(tester, app, [bank.path, '${own.path}/$_long.beancount']);
  await tester.runAsync(() => app.ledger.change(const RenameAccount('Assets:DBS:2225', _long)));
  app.toasts.dismiss();
  await tester.pumpAndSettle();
}

final _unreadBill = withoutDays(
  Demo().files.where((file) => file.name.startsWith('uob-visa')).elementAt(5),
);

/// A card whose bank has given one column another name, and added one.
final _changedCard = TableFile.of(
  'CC_TXN_History.csv',
  utf8.encode('''
Account Number:,11112222,SGD,,
Account Type:,EXAMPLE CARD,,,
Statement Date:,12 Mar 2030,,,
Statement Balance:,55.25,SGD,,
Posting Date,Bought On,Description,Transaction Amount(Local),Status
12 MAR 2030,11 MAR 2030,CASHBACK,-4.75,Posted
12 MAR 2030,09 MAR 2030,INVENTED BOOKS LONDON,40.00,Posted
15 FEB 2030,13 FEB 2030,EXAMPLE CAFE SINGAPORE,20.00,Posted
Total of page 1,,,55.25,
'''),
)!;

/// Opens the screen for a file whose columns the bank has changed.
Future<void> _changed(WidgetTester tester, App app) async {
  app.places.replace(FilesPlace(toLabel: _changedCard));
  await pumpPages(tester);
}

/// Imports a file with the format that its labels make, and opens the screen that shares that.
Future<void> _share(WidgetTester tester, App app) async {
  await _label(isRead: true)(tester, app);
  await tester.tap(find.text('Import these rows'));
  for (var i = 0; i < 200 && app.imports.progress != null; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
  final files = await app.ledger.ask(const FilesQuery());
  final file = files.firstWhere((file) => file.title.startsWith('Harbour'));
  app.places.replace(FilesPlace(fileId: file.id, isToShare: true));
  app.toasts.dismiss();
  await pumpPages(tester);
}

/// Opens the screen that labels the columns of a file no format fits. With [isRead], the name of
/// the bank and the way its dates read are given, so that the rows are there.
Future<void> Function(WidgetTester, App) _label({bool isRead = false}) => (tester, app) async {
  final (:name, :bytes) = Demo().toLabel;
  app.places.replace(FilesPlace(toLabel: TableFile.of(name, bytes)));
  await pumpPages(tester);
  if (!isRead) return;
  await tester.enterText(find.byType(EditableText).first, 'Harbour Trust');
  await tester.pumpAndSettle();
  await tester.tap(
    find
        .byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').startsWith('How the dates are written: '),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('02/11/2030 is 2 Nov 2030').last);
  await pumpPages(tester);
};

final files = [
  const Scene('files', FilesPlace(), act: _drawn),
  Scene('files-pdf', const FilesPlace(), act: _row('UOB card', skip: 1)),
  Scene('files-csv', const FilesPlace(), act: _row('DBS', skip: 2)),
  Scene('files-table', const FilesPlace(), act: _row('UOB One')),
  Scene('files-no-balance', const FilesPlace(), act: _row('Citi')),
  Scene('files-trades', const FilesPlace(), act: _row('OCBC sec')),
  Scene(
    'files-enlarged',
    const FilesPlace(),
    act: (tester, app) async {
      await _row('UOB card', skip: 1)(tester, app);
      await tester.tap(find.text('Enlarge'));
      await pumpPages(tester);
    },
  ),
  Scene(
    'files-unread',
    const FilesPlace(),
    ledger: 'empty',
    act: (tester, app) async {
      await _import(count: 0, more: [_unreadBill])(tester, app);
      await tester.tap(find.text('See the files'));
      await pumpPages(tester);
    },
  ),
  Scene(
    'files-instead',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(count: 4, more: [_payments]),
  ),
  Scene('files-reading', const FilesPlace(), ledger: 'empty', act: _import(until: 64)),
  Scene(
    'files-first',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(more: Demo().others),
  ),
  Scene(
    'files-nothing',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(count: 0, more: Demo().others.skip(2)),
  ),
  Scene(
    'files-account',
    const FilesPlace(),
    ledger: 'empty',
    act: (tester, app) async {
      await _import(count: 20, more: Demo().others.take(2))(tester, app);
      await tester.enterText(find.byType(EditableText), 'Mei');
      await tester.pumpAndSettle();
    },
  ),
  Scene(
    'files-password',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(
      count: 2,
      more: [
        locked('cards.pdf', cards, 'kite'),
        locked('savings.pdf', savings, 'owl'),
        ...Demo().others.take(2),
      ],
    ),
  ),
  Scene(
    'files-layout',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(count: 6, more: _unknown),
  ),
  const Scene('files-layout-said', FilesPlace(), ledger: 'empty', act: _said),
  Scene(
    'files-layout-card',
    const FilesPlace(),
    ledger: 'empty',
    act: _import(count: 0, more: [(name: 'export.csv', bytes: utf8.encode(lanternCard))]),
  ),
  Scene('files-label', const FilesPlace(), act: _label()),
  Scene('files-label-read', const FilesPlace(), act: _label(isRead: true)),
  const Scene('files-label-changed', FilesPlace(), act: _changed),
  const Scene('files-share', FilesPlace(), ledger: 'empty', act: _share),
  const Scene('files-long-report', FilesPlace(), ledger: 'empty', act: _longNames),
  for (final kind in ['CSV', 'Beancount'])
    Scene(
      'files-long-$kind',
      const FilesPlace(),
      ledger: 'empty',
      act: (tester, app) async {
        await _longNames(tester, app);
        (app.imports as Imports).closeReport();
        final files = await app.ledger.ask(const FilesQuery());
        final file = files.firstWhere((file) => file.kind == kind);
        final FileShown(:rows) = (await app.ledger.ask(FileQuery(file.id)))!;
        app.places.replace(FilesPlace(fileId: file.id, line: rows.first.line));
      },
    ),
];

Future<void> _drawn(WidgetTester tester, App app) => pumpPages(tester);
