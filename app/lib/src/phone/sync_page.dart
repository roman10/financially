import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../devices/devices_screen.dart' show lastSyncInWords;
import '../parts/sheet.dart';
import '../reports/company_settings.dart';
import '../safety/allow.dart';
import '../screen.dart';
import 'about_page.dart';
import 'phone_backup.dart';
import 'phone_ledgers.dart';
import 'phone_page.dart';
import 'phone_scale.dart';
import 'scan_screen.dart';
import 'sync_line.dart';
import 'trouble.dart';

/// When the phone last synced, how that works, and what helps if it doesn't.
class SyncPage extends StatelessWidget {
  const SyncPage({required this.openSettings, required this.scanner, super.key});
  final Future<void> Function() openSettings;
  final Scanner scanner;

  void _scan(BuildContext context) {
    // Another ledger can be on screen by the time that it is over.
    final App(:sync, :phones) = App.of(context);
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          // It is above the frame, so it needs the size of the phone's text itself.
          builder: (route) => PhoneScale(
            child: ScanScreen(
              sync: sync!,
              ledger: nameIfMany(phones),
              openSettings: openSettings,
              scanner: scanner,
              note: sync.isOwn
                  ? 'Open Pursefolk on your computer and choose “Get your ledger from your phone”. '
                        'If it has another ledger already, open Devices there and choose “Pair a '
                        'phone”. You have both on this phone then.'
                  : 'In Pursefolk on your computer, open Devices and choose “Pair a phone”. On a new '
                        'computer, choose “Get your ledger from your phone”.',
              onPaired: () => Navigator.of(route).pop(),
              onCancel: () => Navigator.of(route).pop(),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context) async {
    final App(:phones, :toasts, :sync) = App.of(context);
    final ledger = phones!.current!;
    final isSure = await showSheet<bool>(
      Navigator.of(context, rootNavigator: true),
      (context) => PhoneScale(
        child: Sheet(
          title: 'Remove ${ledger.title} from this phone?',
          text: sync!.isOwn
              ? 'It is only on this phone, so all of it is lost, with its bank files. Only a backup '
                    'that you saved can bring it back, on a phone that has no ledger yet.'
              : 'What was synced is still on your computer. Anything that was added here since then '
                    'is lost.',
          actions: [
            const CancelButton(),
            Button('Remove', onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ),
    );
    if (isSure != true) return;
    try {
      await phones.remove(ledger.id);
      toasts.show('${ledger.title} removed from this phone');
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    }
  }

  @override
  Widget build(BuildContext context) {
    final App(:sync, :phones, :places, :today) = App.of(context);
    final quiet = TextStyle(color: context.tones.ink2);
    if (sync == null) return const PhonePage(title: 'Sync', child: SizedBox.shrink());
    return PhonePage(
      title: switch (nameIfMany(phones)) {
        final name? => 'Sync $name',
        null => 'Sync',
      },
      child: PullToSync(
        child: ListenableBuilder(
          listenable: Listenable.merge([sync, phones]),
          builder: (context, _) {
            final trouble = sync.trouble, isOwn = sync.isOwn;
            final isMany = phones?.isMany ?? false;
            return ListView(
              physics: pullable,
              padding: EdgeInsets.fromLTRB(phoneEdge, 10, phoneEdge, pageEnd(context)),
              children: [
                Text(
                  sync.isSyncing
                      ? 'Syncing…'
                      : isOwn
                      ? onlyHere
                      : lastSyncInWords(sync.lastSync, today),
                  style: Type.title,
                ),
                const SizedBox(height: 10),
                if (trouble != null) ...[
                  Text(trouble.text, style: TextStyle(color: context.tones.gap)),
                  if (fixFor(
                        trouble.fix,
                        onScan: () => _scan(context),
                        onAllow: () => unawaited(sync.allowNetwork()),
                        onSettings: () => unawaited(openSettings()),
                      )
                      case (final label, final act)?)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Button(label, onPressed: act),
                      ),
                    ),
                  if (isMany && const {notGivenTrouble, removedTrouble}.contains(trouble))
                    _removes(context, phones!),
                ] else if (isOwn) ...[
                  Text(
                    'Your ledger isn’t on any other device. If this phone is lost or breaks, or you '
                    'delete Pursefolk from it, the ledger is gone, also if the phone is backed up. '
                    'Only a backup that you save here can bring it back.',
                    style: quiet,
                  ),
                  if (phones != null) ...[
                    const SizedBox(height: 10),
                    Text(_lastBackupInWords(sync.lastBackup, today)),
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Button(
                          'Save a backup',
                          isQuiet: true,
                          onPressed: () => unawaited(saveBackup(context)),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  Text(
                    'To have it twice, put it on your computer too. The two then stay the same by '
                    'themselves, over your own Wi-Fi.',
                    style: quiet,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Button('Put it on my computer', onPressed: () => _scan(context)),
                    ),
                  ),
                ] else ...[
                  if (sync.isAway && !sync.isSyncing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Your computer can’t be reached now. What you add is safe on this phone '
                        'until then.',
                        style: quiet,
                      ),
                    ),
                  Text(
                    'This phone syncs by itself when Pursefolk is open on your computer and both '
                    'are on the same Wi-Fi.',
                    style: quiet,
                  ),
                ],
                // Otherwise nothing is synced before a code is scanned.
                if (sync.isPaired && !sync.isRemoved)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Button(
                        'Sync now',
                        // What helps against the trouble comes first.
                        isQuiet: trouble?.fix != null,
                        onPressed: sync.isSyncing
                            ? null
                            : () => unawaited(syncNow(App.of(context))),
                      ),
                    ),
                  ),
                if (sync.sendsFiles && !sync.isAway)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'Your bank files are going to your computer. Keep Pursefolk open here and '
                      'there.',
                      style: quiet,
                    ),
                  ),
                if (sync.bankFiles case final files? when files.all > 0 && !isOwn)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _filesInWords(files, comeByThemselves: sync.awaitsFiles),
                      style: quiet,
                    ),
                  ),
                if (sync.isAway && Theme.of(context).platform == TargetPlatform.iOS)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: TextLink(
                      'Check that Pursefolk may use the local network',
                      sign: Glyph.forward,
                      onPressed: () => unawaited(openSettings()),
                    ),
                  ),
                if (trouble == null && sync.isAway && !sync.isSyncing)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      'Have a new computer? Open Pursefolk there, choose “Get your ledger from '
                      'your phone”, and scan its code.',
                      style: quiet,
                    ),
                  ),
                // While the Mac doesn't share this ledger, Devices there is what helps.
                if (trouble?.fix != Fix.scan && trouble != notGivenTrouble && !isOwn)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextLink(
                        'Scan a code on your computer',
                        sign: Glyph.forward,
                        onPressed: () => _scan(context),
                      ),
                    ),
                  ),
                // What this phone gets from elsewhere than the Mac.
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextLink(
                      'Prices and exchange rates',
                      sign: Glyph.forward,
                      onPressed: () => places.open(const PricesPlace()),
                    ),
                  ),
                ),
                const _CompanySettings(),
                const _Lock(),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextLink(
                      'Help, privacy and licences',
                      sign: Glyph.forward,
                      onPressed: () => openAbout(context),
                    ),
                  ),
                ),
                if (isOwn && isMany) _removes(context, phones!),
                // With several, the sheet that switches between them says it.
                if (trouble == null && !isMany && !isOwn)
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(
                      'Want another ledger here? Make it on your computer, then choose it for this '
                      'phone in Devices.',
                      style: quiet,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _removes(BuildContext context, PhoneLedgers phones) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextLink(
        'Remove ${phones.current!.title} from this phone',
        onPressed: () => unawaited(_remove(context)),
      ),
    ),
  );
}

/// Leads to what can be set for a business. It isn't there for another ledger, or an empty one.
class _CompanySettings extends StatelessWidget {
  const _CompanySettings();

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const CompanySettingsQuery(),
    builder: (context, settings) => settings == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                'Reporting currency and financial year',
                sign: Glyph.forward,
                onPressed: () => unawaited(showCompanySettings(context, App.of(context))),
              ),
            ),
          ),
  );
}

/// Turns the lock of the app on and off. It isn't there if the phone has no passcode to open it with.
class _Lock extends StatelessWidget {
  const _Lock();

  @override
  Widget build(BuildContext context) {
    final safety = Safety.watch(context), locks = safety.locks;
    if (!locks && !safety.canLock) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextLink(
          locks ? 'Stop locking Pursefolk' : 'Lock Pursefolk when you’re away',
          onPressed: () => unawaited(changeLock(safety, App.of(context).toasts, isOn: !locks)),
        ),
      ),
    );
  }
}

/// What to call the ledger on screen. Null if it is the only one.
String? nameIfMany(PhoneLedgers? phones) =>
    phones != null && phones.isMany ? phones.current?.title : null;

String _lastBackupInWords(DateTime? at, Day today) {
  if (at == null) return 'No backup was saved from this phone yet.';
  final day = Day(at.year, at.month, at.day);
  return 'Last backup saved ${day == today ? 'today' : day.near(today)}. What you add after it isn’t '
      'in it.';
}

/// How many bank files would be left if the Mac were lost.
String _filesInWords(FilesHere files, {required bool comeByThemselves}) {
  final (:here, :all, missing: _) = files;
  if (here == all) {
    return all == 1
        ? 'Your bank file is on this phone too.'
        : 'All $all bank files are on this phone too.';
  }
  final some = '$here of $all bank files ${here == 1 ? 'is' : 'are'} on this phone.';
  return comeByThemselves
      ? '$some The others come by themselves while Pursefolk is open here and on your computer.'
      : '$some Your computer didn’t send the others. Check that they open there.';
}
