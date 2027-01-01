import 'package:pursefolk/src/shell/window_frame.dart';

import '../../test/files_support.dart';
import '../../test/sharing_support.dart';
import 'scene.dart';

Future<void> _hideSidebar(WidgetTester tester, App app) async => app.layout!.isSidebarHidden = true;

Future<void> _lock(WidgetTester tester, App app) async {
  final safety = Safety.of(tester.element(find.byType(WindowFrame)));
  await safety.setLocks(true);
  safety.lock();
}

final shell = [
  const Scene('locked', OverviewPlace(), act: _lock),
  Scene(
    'get-ledger-offline',
    const OverviewPlace(),
    ledger: 'empty',
    sharing: PretendedSharing()
      ..isAwaiting = true
      ..isOnNetwork = false,
  ),
  Scene('empty', const OverviewPlace(), ledger: 'empty', sharing: PretendedSharing()),
  Scene(
    'get-ledger-code',
    const OverviewPlace(),
    ledger: 'empty',
    sharing: PretendedSharing()
      ..isAwaiting = true
      ..code = 'pursefolk-test:${'x' * 200}',
  ),
  Scene(
    'get-ledger-code-ran-out',
    const OverviewPlace(),
    ledger: 'empty',
    sharing: PretendedSharing()
      ..isAwaiting = true
      ..hasCodeRunOut = true,
  ),
  Scene(
    'get-ledger-comes',
    const OverviewPlace(),
    ledger: 'empty',
    sharing: PretendedSharing()
      ..isAwaiting = true
      ..devices = [
        (id: 'a', name: 'Mei’s phone', lastSync: null, pairedAt: null, ledgers: {'first'}),
      ],
  ),
  Scene(
    'get-ledger-trouble',
    const OverviewPlace(),
    ledger: 'empty',
    sharing: PretendedSharing()
      ..isAwaiting = true
      ..trouble =
          'Phones can’t connect to this ${ThisDevice.name} now. Check that it is on your '
          'network, and that ${ThisDevice.letsPhonesIn}.',
  ),
  Scene(
    'devices',
    const DevicesPlace(),
    sharing: PretendedSharing()
      ..devices = [
        (
          id: 'a',
          name: 'Mei’s phone',
          lastSync: DateTime(2030, 12, 16, 9, 5),
          pairedAt: DateTime(2030, 3, 3),
          ledgers: {'first'},
        ),
      ]
      ..filesToCome = 12,
  ),
  Scene(
    'devices-remove',
    const DevicesPlace(),
    sharing: PretendedSharing()
      ..devices = [
        (
          id: 'a',
          name: 'Mei’s phone',
          lastSync: DateTime(2030, 12, 16, 9, 5),
          pairedAt: DateTime(2030, 3, 3),
          ledgers: {'first'},
        ),
      ],
    act: (tester, app) async {
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
    },
  ),
  Scene(
    'devices-not-paired',
    const DevicesPlace(),
    sharing: PretendedSharing()
      ..notJoined = 'iPhone'
      ..devices = [
        (
          id: 'a',
          name: 'Mei’s phone',
          lastSync: DateTime(2030, 12, 16, 9, 5),
          pairedAt: DateTime(2030, 3, 3),
          ledgers: {'first'},
        ),
      ],
  ),
  Scene(
    'devices-rename',
    const DevicesPlace(),
    sharing: PretendedSharing()
      ..devices = [
        (
          id: 'a',
          name: 'Mei’s phone',
          lastSync: DateTime(2030, 12, 16, 9, 5),
          pairedAt: DateTime(2030, 3, 3),
          ledgers: {'first'},
        ),
      ]
      ..keepsOldKey = true,
    act: (tester, app) async {
      await tester.tap(find.text('Rename…'));
      await tester.pumpAndSettle();
    },
  ),
  Scene(
    'devices-old-key',
    const DevicesPlace(),
    sharing: PretendedSharing()
      ..devices = [
        (
          id: 'a',
          name: 'Mei’s phone',
          lastSync: DateTime(2030, 12, 16, 9, 5),
          pairedAt: DateTime(2030, 3, 3),
          ledgers: {'first'},
        ),
      ]
      ..keepsOldKey = true,
  ),
  Scene(
    'wide-sidebar',
    const TransactionsPlace(),
    act: (tester, app) async => app.layout!.sidebarWidth = Sizes.mostSidebar,
  ),
  Scene('no-sidebar', const TransactionsPlace(), act: _hideSidebar),
  Scene('no-sidebar-reports', const ReportsPlace(), act: _hideSidebar),
  Scene('no-sidebar-empty', const OverviewPlace(), ledger: 'empty', act: _hideSidebar),
  Scene(
    'message',
    const ReviewPlace(),
    act: (tester, app) async => app.toasts.show('Lunch, S\$12.50 added', [('Undo', () {})]),
  ),
  Scene(
    'trouble',
    const FilesPlace(),
    act: (tester, app) async {
      await pumpPages(tester);
      app.toasts.trouble(const LedgerTrouble('This file is empty, so choose another.'));
    },
  ),
];
