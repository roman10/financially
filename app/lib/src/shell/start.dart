import 'dart:async';
import 'dart:ui';

import 'package:agents/agents.dart' show AgentHost;
import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart' show Web;
import 'package:views/views.dart';

import '../agents/desktop_agents.dart';
import '../app.dart';
import '../devices/desktop_host.dart';
import '../devices/desktop_sharing.dart';
import '../files/imports.dart';
import '../files/reading_again.dart';
import '../ledger/key_store.dart';
import '../ledger/ledger_model.dart';
import '../ledger/ledger_opener.dart';
import '../ledger/ledger_switcher.dart';
import '../ledger/ledgers.dart';
import '../parts/buttons.dart';
import '../parts/empty_state.dart';
import '../prices/price_updates.dart';
import '../review/answers.dart';
import '../safety/allow.dart';
import '../safety/safety.dart';
import 'commands.dart';
import 'places.dart';
import 'recovery.dart';
import 'save_key.dart';
import 'sidebar.dart';
import 'toasts.dart';
import 'window.dart';
import 'window_frame.dart';
import 'window_layout.dart';
import 'with_sidebar.dart';

/// Opens the ledger, and shows the app around it, or why it can't be opened. With several ledgers it
/// closes one before it opens another.
class Start extends StatefulWidget {
  /// For one ledger alone.
  const Start(
    Future<LedgerOpener> Function() this.opener, {
    this.share,
    this.web,
    this.layout,
    this.startAgents = AgentHost.start,
    super.key,
  }) : ledgers = null,
       host = null;
  const Start.several(
    Future<Ledgers> Function() this.ledgers, {
    this.host,
    this.web,
    this.layout,
    this.startAgents = AgentHost.start,
    super.key,
  }) : opener = null,
       share = null;
  final Future<LedgerOpener> Function()? opener;
  final Future<Ledgers> Function()? ledgers;

  /// What shares the ledgers with phones. Null if nothing does.
  final DesktopSharing Function(LedgerLink, LedgerOpener)? share;
  final DesktopHost? Function(Ledgers)? host;

  /// For fetching prices. Null in tests, which are never online.
  final Web? web;

  /// Null if nothing is kept of it, as in tests.
  final WindowLayout? layout;

  /// What AI apps reach this app through, once one is connected.
  final StartHost startAgents;

  @override
  State<Start> createState() => _StartState();
}

/// What a ledger has while it is open.
class _Opened {
  _Opened(
    LedgerLink link,
    this.sharing,
    this.toasts,
    Places places,
    SourceKeys keys,
    Web? web,
    LedgerSwitcher? switcher, {
    required Safety safety,
    required StartHost startAgents,
    required MayExport mayExport,
  }) : ledger = LedgerModel(link, toasts) {
    imports = Imports(ledger, places, toasts, switcher: switcher);
    prices = PriceUpdates(ledger, toasts, today: _today, keys: keys, web: web);
    unawaited(prices.start());
    readingAgain.start();
    agents = DesktopAgents(
      ledger,
      toasts,
      places,
      safety: safety,
      today: _today,
      start: startAgents,
      mayExport: mayExport,
    );
    unawaited(agents.start());
  }
  final LedgerModel ledger;
  final DesktopSharing? sharing;
  final Toasts toasts;
  late final Imports imports;
  late final PriceUpdates prices;
  late final DesktopAgents agents;
  late final readingAgain = ReadingAgain(ledger);

  /// What the person just did may still be on its way to the file.
  Future<void> finish() async {
    // It mustn't begin with anything new.
    stopBackground();
    await agents.close();
    await imports.finish();
    await Answers.of(ledger).sent;
    await close();
  }

  void stopBackground() {
    readingAgain.stop();
    if (!_hasStopped) prices.dispose();
    _hasStopped = true;
  }

  bool _hasStopped = false;

  Future<void> close() async {
    await agents.close();
    await sharing?.close();
    await ledger.close();
  }
}

class _StartState extends State<Start> {
  final _search = FocusNode(debugLabel: 'Search');
  late final _layout = widget.layout ?? WindowLayout();

  /// Where the person was in each ledger, and how far down its lists, until the app is closed.
  final _places = <String, Places>{}, _scrolled = <String, PageStorageBucket>{};
  var _toasts = Toasts();
  Ledgers? _ledgers;
  LedgerSwitcher? _switcher;

  /// Of the ledger that is open, or that can't be opened.
  String? _id;
  LedgerOpener? _opener;

  /// Whether the open ledger was told that it is that of a business.
  bool _isCompany = false;
  _Opened? _opened;
  LedgerTrouble? _trouble;
  bool _isOpening = true;

  /// Closing one ledger and opening the next. Null if neither goes on.
  Future<void>? _moving;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExit, onResume: _onBack);
    _move();
  }

  /// The person can choose another ledger while one is still being opened, so this goes on until the
  /// one that is wanted is there.
  void _move() => _moving ??= _moveOn().whenComplete(() => _moving = null);

  Future<void> _moveOn() async {
    while (mounted && (_id == null || _id != (_switcher?.current.id ?? _id))) {
      await _leave();
      if (mounted) await _open();
    }
  }

  void _onSwitch() {
    final current = _switcher!.current;
    if (_id != current.id) return _move();
    final isCompany = current.kind == LedgerKind.company, opened = _opened;
    if (opened == null || isCompany == _isCompany) return;
    _isCompany = isCompany;
    unawaited(opened.ledger.change(KeepKind(isCompany: isCompany)));
  }

  Future<void> _leave() async {
    final before = _opened;
    if (before == null) return;
    // What can be undone there can't be undone from here.
    final said = _toasts..dismiss();
    setState(() {
      _opened = null;
      _isOpening = true;
      _toasts = Toasts();
      _switcher
        ?..imports = null
        ..toasts = _toasts;
    });
    try {
      await before.finish();
    } catch (e, stack) {
      logDetails(LedgerTrouble.from(e, stack));
    }
    before.imports.dispose();
    // An answer that couldn't be saved.
    if (said.shown case final toast? when toast.stays) _toasts.show(toast.text);
    said.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _isOpening = true;
      _trouble = null;
    });
    LedgerTrouble? trouble;
    try {
      if (widget.ledgers case final find? when _switcher == null) {
        final ledgers = _ledgers = await find(), list = await ledgers.read();
        if (!mounted) return;
        _switcher = LedgerSwitcher(ledgers, list, today: _today, host: widget.host?.call(ledgers))
          ..toasts = _toasts
          ..addListener(_onSwitch);
      }
      final id = _id = _switcher?.current.id ?? '';
      // It can still be open for files that were dropped on another one.
      await _switcher?.settled(id);
      _isCompany = _switcher?.current.kind == LedgerKind.company;
      _opener = await (_ledgers?.openerOf(id) ?? widget.opener!());
      if (await _opener!.open() case final link?) return await _onOpen(link);
    } catch (e, stack) {
      // Whatever it is, an empty window would say nothing.
      logDetails(trouble = LedgerTrouble.from(e, stack));
    }
    // Without the list it isn't known which one it is, but trying again is up to the person.
    _id ??= '';
    if (!mounted) return;
    setState(() {
      _isOpening = false;
      _trouble = trouble;
    });
  }

  void _again() {
    _id = null;
    _move();
  }

  Future<void> _onOpen(LedgerLink link) async {
    final sharing = await _shareOpen(link);
    // Before anything else can change the ledger.
    await sharing?.start();
    if (!mounted) {
      await sharing?.close();
      return link.close();
    }
    setState(() {
      final opened = _opened = _Opened(
        link,
        sharing,
        _toasts,
        _places[_id!] ??= Places(),
        _opener?.sourceKeys ?? PassingSourceKeys(),
        widget.web,
        _switcher,
        safety: Safety.of(context),
        startAgents: widget.startAgents,
        mayExport: _mayExport,
      );
      _switcher?.imports = opened.imports;
      if (_switcher?.takeReport(_id!) case final report?) opened.imports.showReport(report);
      unawaited(_switcher?.deleteOld());
    });
  }

  Future<DesktopSharing?> _shareOpen(LedgerLink link) async {
    final host = _switcher?.host;
    if (host == null) return widget.share?.call(link, _opener!);
    final place = await _ledgers!.placeOf(_id!);
    if (place == null) return null;
    return DesktopSharing(
      link,
      host: host,
      place: place,
      shareOther: _switcher!.share,
      syncOther: _switcher!.sync,
    );
  }

  /// Asks the person whether the agent called [name] gets the whole ledger, unless they are busy with
  /// something else: what suddenly lies over that could be agreed to by mistake.
  Future<bool> _mayExport(String name) async {
    if (!mounted || Navigator.of(context).canPop() || (_switcher?.isSheetOpen ?? false)) {
      return false;
    }
    return mayGiveAway(
      context,
      reason: 'give $name your whole ledger for ${AnswerAgent.agreedFor.inMinutes} minutes',
      risk:
          '$name asks for all of your entries as text, and can get them for '
          '${AnswerAgent.agreedFor.inMinutes} minutes. The company behind it usually sees them too.',
      action: 'Give it all entries',
      switcher: _switcher,
    );
  }

  /// The link of a ledger that was opened with its recovery key, if that one is still wanted.
  void _onRecovered(String? id, LedgerLink link) {
    if (!mounted || _moving != null || _id != id || _opened != null) {
      unawaited(link.close());
    } else {
      _moving = _onOpen(link).whenComplete(() {
        _moving = null;
        if (_switcher != null) _onSwitch();
      });
    }
  }

  Future<AppExitResponse> _onExit() async {
    await _finish().timeout(const Duration(seconds: 10), onTimeout: () {});
    return AppExitResponse.exit;
  }

  Future<void> _finish() async {
    await _moving;
    await _opened?.finish();
    await _switcher?.allSettled;
    await _switcher?.host?.close();
  }

  /// `fin` can have changed the ledger meanwhile, which every question notices. Then all that is on
  /// screen is asked again. It can also be another day, and on another network.
  void _onBack() {
    _opened?.ledger.ask(const ShellQuery()).ignore();
    unawaited(_opened?.prices.update());
    unawaited(_opened?.sharing?.refresh());
    unawaited(_opened?.agents.tryAgain());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final opened = _opened, host = _switcher?.host;
    _switcher
      ?..removeListener(_onSwitch)
      ..dispose();
    unawaited((opened?.close() ?? Future.value()).whenComplete(() => host?.close()));
    opened?.imports.dispose();
    opened?.stopBackground();
    for (final places in _places.values) {
      places.dispose();
    }
    _toasts.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final switcher = _switcher;
    // Nobody has to know the name of the only one.
    String name() => switcher != null && switcher.isMany ? switcher.current.name : '';
    if (_opened case final opened?) {
      final opener = _opener;
      return PageStorage(
        // Nothing on screen goes on from one ledger to another.
        key: ObjectKey(opened),
        bucket: _scrolled[_id!] ??= PageStorageBucket(),
        child: App(
          ledger: opened.ledger,
          places: _places[_id!]!,
          imports: opened.imports,
          prices: opened.prices,
          toasts: opened.toasts,
          search: _search,
          clock: _today,
          layout: _layout,
          sharing: opened.sharing,
          agents: opened.agents,
          switcher: switcher,
          saveKey: opener?.keys == null
              ? null
              : () async {
                  final may = await mayGiveAway(
                    context,
                    reason: 'save your recovery key',
                    risk: 'Whoever has the key and a copy of your ledger can read all of it.',
                    action: 'Save the key',
                    switcher: switcher,
                  );
                  if (may) await saveRecoveryKey(opener!, opened.toasts, name: name());
                },
          child: const WindowFrame(),
        ),
      );
    }
    return Menus(
      switcher: switcher,
      layout: _layout,
      safety: Safety.of(context),
      child: WithSidebar(
        layout: _layout,
        sidebar: Sidebar(
          null,
          switcher: switcher,
          coming: _isOpening ? (_places[switcher?.current.id]?.section ?? Section.overview) : null,
        ),
        child: BelowWindowButtons(
          child: switch (_trouble) {
            _ when _isOpening => const SizedBox.shrink(),
            null => Recovery(
              _opener!,
              key: ValueKey(_id),
              name: name(),
              onOpen: (link) => _onRecovered(_id, link),
            ),
            final trouble => EmptyState(
              title: '${name().isEmpty ? 'Your ledger' : name()} can’t be opened',
              text: trouble.message,
              action: Button('Try again', autofocus: true, onPressed: _again),
            ),
          },
        ),
      ),
    );
  }
}

Day _today() {
  final now = DateTime.now();
  return Day(now.year, now.month, now.day);
}
