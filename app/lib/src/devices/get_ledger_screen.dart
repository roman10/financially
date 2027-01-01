import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'devices_screen.dart';

/// The whole window while a new Mac waits for the ledger of a phone.
class GetLedgerScreen extends StatelessWidget {
  const GetLedgerScreen(this.sharing, {super.key});
  final Sharing sharing;

  @override
  Widget build(BuildContext context) {
    final phone = sharing.devices?.firstOrNull, trouble = sharing.trouble;
    void stop() => unawaited(sharing.stopAwaiting());
    if (trouble != null) {
      return EmptyState(
        title: 'Your ledger isn’t here yet',
        text: trouble,
        action: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Button('Try again', autofocus: true, onPressed: () => unawaited(sharing.getLedger())),
            Button('Cancel', isQuiet: true, onPressed: stop),
          ],
        ),
      );
    }
    if (phone == null) {
      return PairingCode(
        sharing,
        title: 'Scan this with the phone that has your ledger',
        text:
            'In Pursefolk on the phone, open Sync and choose “Scan a code on your computer”. Both '
            'need to be on the same Wi-Fi.',
        warning: 'A phone that scans this code is taken for yours, so nobody else should see it.',
        waiting: 'Getting a code ready…',
        ranOut:
            'It is only shown for a few minutes, so that nobody else can use it. This '
            '${ThisDevice.name} still waits for your ledger.',
        // This computer has nothing yet that a code could give away.
        onNewCode: () => unawaited(sharing.showNewCode()),
        onCancel: stop,
      );
    }
    return Semantics(
      liveRegion: true,
      child: EmptyState(
        title: 'Getting your ledger from ${phone.name}',
        text:
            'Say yes on the phone when it asks, and keep Pursefolk open there. With many years in '
            'it, this can take a few minutes.',
        action: Button('Cancel', isQuiet: true, autofocus: true, onPressed: stop),
      ),
    );
  }
}
