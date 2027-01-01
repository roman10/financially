import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../ledger/ledger_switcher.dart';
import '../parts/buttons.dart';
import '../parts/sheet.dart';
import '../parts/this_device.dart';
import '../phone/phone_scale.dart';
import '../shell/toasts.dart';
import 'device_check.dart';
import 'safety.dart';

/// Whether the person may do something that gives a whole ledger away. The device asks who it is, each
/// time, because whoever sits at an open computer could do it otherwise.
///
/// [reason] goes on after “to”. If the device can't tell, the person hears that and what the [risk] is,
/// and decides with a button that says [action]. Nobody is kept from their own ledger.
Future<bool> mayGiveAway(
  BuildContext context, {
  required String reason,
  required String risk,
  required String action,
  LedgerSwitcher? switcher,
}) async {
  final navigator = Navigator.of(context);
  final checked = await Safety.of(context).ask(reason);
  if (checked != Checked.cantTell) return checked == Checked.yes;
  if (!navigator.mounted) return false;
  final asking = showSheet<bool>(
    navigator,
    (context) => Sheet(
      title: 'This ${ThisDevice.name} can’t check that it’s you',
      text: '$risk Go on only if nobody else can see this.',
      actions: [
        const CancelButton(autofocus: true),
        Button(action, onPressed: () => Navigator.of(context).pop(true)),
      ],
    ),
  );
  final isSure = await (switcher?.whileSheet(asking) ?? asking);
  return isSure ?? false;
}

/// Turns the lock on or off, and says what came of it.
Future<void> changeLock(Safety safety, Toasts toasts, {required bool isOn}) async {
  try {
    switch (await safety.setLocks(isOn)) {
      case Checked.yes when isOn:
        toasts.show('Pursefolk locks when you’re away');
      case Checked.yes:
        toasts.show('Pursefolk doesn’t lock any more');
      // They know it, because they cancelled.
      case Checked.no:
      case Checked.cantTell:
        toasts.show('Set up a way to unlock this ${ThisDevice.name} first, such as a passcode');
    }
  } on LedgerTrouble catch (trouble) {
    toasts.trouble(trouble);
  }
}

/// Asks once whether the person wants the lock, as soon as there is something to keep to themselves.
class OffersLock extends StatefulWidget {
  const OffersLock({required this.toasts, required this.child, super.key});
  final Toasts toasts;
  final Widget child;

  @override
  State<OffersLock> createState() => _OffersLockState();
}

class _OffersLockState extends State<OffersLock> {
  late final Safety _safety = Safety.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_offer()));
  }

  Future<void> _offer() async {
    // The ledger can be there before it.
    if (!_safety.isKnown) await _safety.load();
    if (!mounted || !_safety.mayOffer) return;
    _safety.onOffered();
    final wants = await showSheet<bool>(
      Navigator.of(context, rootNavigator: true),
      (context) => PhoneScale(
        child: Sheet(
          title: 'Lock Pursefolk when you’re away?',
          text:
              'After a minute in the background it then opens only with $whatItAsksFor. You can '
              'change this later on the Sync page.',
          actions: [
            const CancelButton(label: 'Not now'),
            Button('Lock it', onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ),
    );
    if (wants ?? false) await changeLock(_safety, widget.toasts, isOn: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
