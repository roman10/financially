import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../devices/devices_screen.dart' show lastSyncInWords;
import '../screen.dart';
import 'phone_page.dart' show phoneEdge;
import 'phone_sync.dart';

/// When the phone last synced, that it does now, or that it can't. A ledger that began here has nothing to
/// sync with.
String syncInWords(PhoneSync sync, Day today) => sync.trouble != null
    ? 'Not syncing'
    : sync.isOwn
    ? onlyHere
    : sync.isSyncing
    ? 'Syncing…'
    : lastSyncInWords(sync.lastSync, today);

/// What is said of a ledger that isn't on any other device.
const onlyHere = 'Only on this phone';

/// What syncing needs from the person, below the top of a main page. Nothing is there while all is
/// well, and it leads to more about it.
///
/// That the Mac can't be reached isn't said here, because it is normal.
class SyncTrouble extends StatelessWidget {
  const SyncTrouble({super.key});

  @override
  Widget build(BuildContext context) {
    final App(:sync, :places) = App.of(context);
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => sync.trouble == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: phoneEdge),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextLink.fact(
                  'Not syncing. See why',
                  style: TextStyle(color: context.tones.gap),
                  onPressed: () => places.open(const DevicesPlace()),
                  isAlone: true,
                ),
              ),
            ),
    );
  }
}

/// A thin line while the phone syncs, over the edge between the top of a page and what is below, so
/// that nothing moves for it. The button in the top says it to VoiceOver.
class SyncProgress extends StatelessWidget {
  const SyncProgress({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = App.of(context).sync, tones = context.tones;
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => !sync.isSyncing
          ? const SizedBox.shrink()
          : ExcludeSemantics(
              child: LinearProgressIndicator(
                // It stands still for whoever wants less motion.
                value: MediaQuery.disableAnimationsOf(context) ? 1 : null,
                minHeight: 2,
                color: tones.lead,
                backgroundColor: tones.line,
              ),
            ),
    );
  }
}

/// Syncs because the person asked for it, so they get an answer.
Future<void> syncNow(App app) async {
  final sync = app.sync;
  if (sync == null) return;
  await sync.sync();
  if (sync.trouble case final trouble?) {
    app.toasts.show(trouble.text);
  } else if (sync.isAway) {
    app.toasts.show('Your computer can’t be reached now. This phone syncs by itself when it can.');
  }
}

/// Pull down to sync now, unless there is nothing to sync with. [child] has to scroll.
class PullToSync extends StatelessWidget {
  const PullToSync({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: context.tones.lead,
    backgroundColor: context.tones.paper,
    notificationPredicate: (notification) =>
        !(App.of(context).sync?.isOwn ?? false) && defaultScrollNotificationPredicate(notification),
    onRefresh: () => syncNow(App.of(context)),
    child: child,
  );
}
