import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:paired_store/paired_store.dart' show SecretStore;
import 'package:path/path.dart' as p;
import 'package:prices/sources.dart' show Web;
import 'package:wifi/wifi.dart';

import '../files/take_files.dart';
import '../ledger/key_store.dart';
import '../ledger/ledgers.dart';
import '../safety/allow.dart';
import '../screen.dart';
import 'begin_screen.dart';
import 'ledger_choice.dart';
import 'phone_frame.dart';
import 'phone_imports.dart';
import 'phone_ledgers.dart';
import 'phone_page.dart';
import 'phone_scale.dart';
import 'phone_sync.dart';
import 'phone_tab.dart';
import 'scan_screen.dart';
import 'sync_page.dart';

/// What the app gets from the phone it runs on. Tests pretend all of it.
class PhoneSetup {
  const PhoneSetup({
    required this.ledgers,
    required this.folder,
    required this.unsaved,
    required this.names,
    required this.deviceName,
    required this.openSettings,
    required this.pickFiles,
    this.shared = const Stream.empty(),
    required this.scanner,
    this.wait = const Duration(seconds: 1),
  });

  /// Those in [folder]. See [ledgersIn].
  final Ledgers ledgers;
  final String folder;

  /// Must not be in a backup.
  final String unsaved;

  final WifiNames names;
  final Future<String?> Function() deviceName;
  final Duration wait;

  /// Those of this app, in the settings of the phone.
  final Future<void> Function() openSettings;

  /// Lets the person choose bank files.
  final Future<TakenFiles> Function() pickFiles;

  /// Those that other apps share with this one, also before it was open.
  final Stream<TakenFiles> shared;
  final Scanner scanner;

  /// Where a phone has its ledgers, so that everything of each is in one folder, and what must not
  /// be in a backup in one below [unsaved].
  static Ledgers ledgersIn(
    String folder, {
    required String unsaved,
    required KeyStore list,
    required KeyStore Function(String id) keysOf,
    required SecretStore Function(String id) secretsOf,
    required SecretStore hostSecrets,
    SourceKeys? sourceKeys,
    Future<void> Function(String id)? forgetSecrets,
  }) => Ledgers(
    firstPath: p.join(folder, 'ledger', 'ledger.fin'),
    othersFolder: p.join(folder, 'ledgers'),
    list: list,
    keysOf: keysOf,
    sourceKeys: sourceKeys,
    secretsOf: secretsOf,
    forgetSecrets: forgetSecrets,
    hostSecrets: hostSecrets,
    alsoOf: (id) => id == NamedLedger.first
        ? [p.join(folder, 'ledger'), p.join(unsaved, 'mark.json')]
        : [p.join(unsaved, id)],
  );
}

/// Over the camera, if another app shared something before there is a ledger.
const filesWait = 'Keep Pursefolk open. Your bank file is added as soon as your ledger is here.';

/// The same before the person said where that is.
const filesWaitForChoice = 'Your bank file is added as soon as you choose.';

/// Opens the ledger that was on screen last. If there is none yet, it asks whether one begins here or
/// comes from a Mac, whose code it scans then.
class PhoneStart extends StatefulWidget {
  const PhoneStart(this.setup, {this.web, this.clock = _today, super.key});
  final Future<PhoneSetup> Function() setup;

  /// For fetching prices, which each device does itself. Null in tests.
  final Web? web;
  final Day Function() clock;

  @override
  State<PhoneStart> createState() => _PhoneStartState();
}

/// What belongs to the ledger on screen, and is made again for another one.
class _Shown {
  _Shown(
    this.open,
    this.places,
    Toasts toasts, {
    required PhoneLedgers phones,
    required PhoneSetup setup,
    required PhoneStart of,
  }) : imports = PhoneImports(
         open.model,
         places,
         toasts,
         sync: open.sync,
         phones: phones,
         pickFiles: setup.pickFiles,
       ),
       prices = PriceUpdates(
         open.model,
         toasts,
         today: of.clock,
         keys: setup.ledgers.sourceKeys ?? PassingSourceKeys(),
         web: of.web,
       ) {
    unawaited(prices.start());
  }
  final OpenLedger open;
  final Places places;
  final PhoneImports imports;
  final PriceUpdates prices;

  void dispose() {
    imports.dispose();
    prices.dispose();
    places.dispose();
  }
}

class _PhoneStartState extends State<PhoneStart> {
  final _toasts = Toasts(), _search = FocusNode();
  PhoneSetup? _setup;
  PhoneLedgers? _phones;
  _Shown? _shown;
  LedgerTrouble? _trouble;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<TakenFiles>? _sharing;

  /// What was shared and waits for a ledger to go into.
  final _shared = <TakenFiles>[];

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _phones?.pause(),
      onResume: () {
        _phones?.resume();
        unawaited(_shown?.prices.update());
      },
    );
    unawaited(_open());
  }

  void _onShared(TakenFiles files) {
    setState(() => _shared.add(files));
    _takeShared();
  }

  /// Begins as soon as there is a ledger. Whatever the person was asked meanwhile is closed, because the
  /// import would be below it.
  void _takeShared() {
    final shown = _shown;
    if (!mounted || shown == null || !shown.open.sync.hasLedger || _shared.isEmpty) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    final files = [..._shared];
    setState(_shared.clear);
    for (final each in files) {
      unawaited(shown.imports.take(each));
    }
  }

  Future<void> _open([String? other]) async {
    setState(() => _trouble = null);
    try {
      final setup = _setup ??= await widget.setup();
      _sharing ??= setup.shared.listen(_onShared);
      final phones = _phones ??=
          PhoneLedgers(
              setup.ledgers,
              folder: setup.folder,
              unsaved: setup.unsaved,
              names: setup.names,
              deviceName: setup.deviceName,
              toasts: _toasts,
              today: widget.clock,
              wait: setup.wait,
            )
            ..onLeaving = _leave
            ..onSwitched = _switch;
      other == null ? await phones.start() : await phones.switchTo(other);
      if (!mounted) return await phones.close();
      if (_shown == null) setState(_show);
      _takeShared();
    } catch (e, stack) {
      final trouble = LedgerTrouble.from(e, stack);
      logDetails(trouble);
      if (mounted) setState(() => _trouble = trouble);
    }
  }

  void _show() {
    final last = _shown?.places, places = Places();
    // The same page, with nothing of the other ledger chosen.
    if (last != null) places.reset(PhoneTab.of(last.trail.first).startIn(places));
    _shown?.open.sync.removeListener(_takeShared);
    _shown = _Shown(_phones!.open!, places, _toasts, phones: _phones!, setup: _setup!, of: widget);
    _shown!.open.sync.addListener(_takeShared);
  }

  /// Files that are being added get into the ledger that they were given to, and their copies are gone
  /// after that.
  Future<void> _leave() async {
    final imports = _shown?.imports;
    if (imports?.progress == null) return;
    _toasts.show('The other ledger opens as soon as your files are added');
    await imports!.finish();
  }

  /// The one that was on screen is closed after this, so nothing may show it any more.
  Future<void> _switch() async {
    final old = _shown;
    if (!mounted) return;
    setState(_show);
    await WidgetsBinding.instance.endOfFrame;
    old?.dispose();
    // One from a backup is there at once, and says nothing more.
    _takeShared();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_sharing?.cancel());
    for (final files in _shared) {
      files.deleteCopies();
    }
    unawaited(_phones?.close());
    _shown?.open.sync.removeListener(_takeShared);
    _shown?.dispose();
    _toasts.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    // The clock and the battery, on the app's own paper.
    value: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    child: PhoneScale(child: _content()),
  );

  Widget _content() {
    if (_trouble case final trouble?) {
      final others = [
        for (final ledger in _phones?.ledgers ?? const <NamedLedger>[])
          if (ledger.id != _phones!.current?.id) ledger,
      ];
      return SafeArea(
        child: EmptyState(
          title: 'Your ledger can’t be opened',
          text: trouble.message,
          action: Column(
            spacing: 14,
            children: [
              Button('Try again', onPressed: () => unawaited(_open())),
              for (final ledger in others)
                TextLink(
                  'Open ${ledger.title}',
                  sign: Glyph.forward,
                  onPressed: () => unawaited(_open(ledger.id)),
                ),
            ],
          ),
        ),
      );
    }
    final setup = _setup, phones = _phones, shown = _shown;
    if (setup == null || phones == null || shown == null) return const SizedBox.expand();
    final _Shown(:open, :places, :imports, :prices) = shown;
    final OpenLedger(:id, :model, :sync, :isAnew, :wasOwn) = open;
    return App(
      key: ValueKey(id),
      ledger: model,
      places: places,
      imports: imports,
      prices: prices,
      toasts: _toasts,
      search: _search,
      clock: widget.clock,
      sync: sync,
      phones: phones,
      child: ListenableBuilder(
        listenable: sync,
        // It keeps the pages as they are while something else about syncing changes.
        child: OffersLock(
          toasts: _toasts,
          child: PhoneFrame(openSettings: setup.openSettings, scanner: setup.scanner),
        ),
        builder: (context, frame) {
          if (sync.hasLedger) return frame!;
          if (sync.isPaired && !sync.isRemoved) return _WithSwitch(_Getting(sync));
          final hasFiles = _shared.any((files) => files.paths.isNotEmpty);
          final scanNote = hasFiles
              ? filesWait
              : isAnew && !wasOwn
              ? 'This phone couldn’t open its ledger any more, so it gets it from your '
                    'computer again. Open Devices in Pursefolk there and choose “Pair a '
                    'phone”. Only what was never synced is lost.'
              : null;
          if (sync.canBegin && !phones.isMany && !(isAnew && !wasOwn)) {
            return BeginScreen(
              sync: sync,
              openSettings: setup.openSettings,
              scanner: setup.scanner,
              note: isAnew
                  ? 'This phone couldn’t open its ledger any more, and it was only here. So you '
                        'have to begin again, unless it is on another device or in a backup that '
                        'you saved.'
                  : hasFiles
                  ? filesWaitForChoice
                  : null,
              scanNote: scanNote,
            );
          }
          return _WithSwitch(
            ScanScreen(
              sync: sync,
              openSettings: setup.openSettings,
              scanner: setup.scanner,
              ledger: nameIfMany(phones),
              note: scanNote,
            ),
          );
        },
      ),
    );
  }
}

/// The way to the other ledgers, over a page of a ledger that isn't here yet.
class _WithSwitch extends StatelessWidget {
  const _WithSwitch(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phones = App.of(context).phones!;
    return ListenableBuilder(
      listenable: phones,
      child: child,
      builder: (context, child) => !phones.isMany
          ? child!
          : ColoredBox(
              color: context.tones.paper,
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: phoneEdge),
                      child: Align(alignment: Alignment.centerLeft, child: LedgerSwitch()),
                    ),
                    Expanded(child: child!),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Between the first code and the first sync.
class _Getting extends StatelessWidget {
  const _Getting(this.sync);
  final PhoneSync sync;

  @override
  Widget build(BuildContext context) {
    final trouble = sync.trouble;
    return SafeArea(
      child: sync.isSyncing || trouble == null && !sync.isAway
          ? EmptyState(
              title: 'Getting your ledger…',
              text: 'Leave Pursefolk open here and on your computer.',
              picture: CircularProgressIndicator(color: context.tones.lead),
            )
          : EmptyState(
              title: 'Your ledger isn’t here yet',
              text:
                  trouble?.text ??
                  'Your computer can’t be reached now. Check that Pursefolk is open on it, and '
                      'that both are on the same Wi-Fi.',
              action: Button('Try again', onPressed: () => unawaited(sync.sync())),
            ),
    );
  }
}

Day _today() {
  final now = DateTime.now();
  return Day(now.year, now.month, now.day);
}
