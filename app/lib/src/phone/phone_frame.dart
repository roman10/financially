import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../parts/toast_view.dart';
import '../screen.dart';
import 'account_page.dart';
import 'accounts_page.dart';
import 'add_page.dart';
import 'above_bar.dart';
import 'file_page.dart';
import 'files_page.dart';
import 'import_page.dart';
import 'overview_page.dart';
import 'owners_page.dart';
import 'phone_dock.dart';
import 'phone_page.dart';
import 'prices_page.dart';
import 'phone_tab.dart';
import 'recent_list.dart';
import 'report_line_page.dart';
import 'reports_page.dart';
import 'reveal_page.dart';
import 'review_page.dart';
import 'scan_screen.dart';
import 'sync_page.dart';
import 'transaction_page.dart';
import 'transactions_page.dart';

/// Everything on the phone once it has a ledger. It needs an [App] above it.
///
/// Its pages are the trail of [Places], so that the same places work as on the Mac. Each tab keeps the
/// trail that the person left there, with its pages as they were.
class PhoneFrame extends StatefulWidget {
  const PhoneFrame({required this.openSettings, required this.scanner, super.key});
  final Future<void> Function() openSettings;
  final Scanner scanner;

  @override
  State<PhoneFrame> createState() => _PhoneFrameState();
}

class _PhoneFrameState extends State<PhoneFrame> with TickerProviderStateMixin {
  late final Places _places;
  final _trails = <PhoneTab, List<Place>>{};

  /// The tab on screen, and the one before it.
  late PhoneTab _tab, _last;

  /// From the last tab to this one.
  late final _turn = AnimationController(vsync: this, value: 1);
  late final _fold = AnimationController(vsync: this);
  late final _dock = AnimationController(vsync: this, value: _hasDock ? 1 : 0);
  late final _folded = CurvedAnimation(
    parent: _fold,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// It comes back once a new entry has nearly gone into it, and goes at once.
  late final _shown = CurvedAnimation(
    parent: _dock,
    curve: const Interval(0.65, 1, curve: Curves.easeOutCubic),
    reverseCurve: Curves.easeOut,
  );

  /// What was scrolled last on each page, by its tab and where it is in the trail.
  final _scrolled = <(PhoneTab, int), ScrollableState>{};

  /// How far a finger went one way, below zero for up the page.
  double _way = 0;
  bool _isFolded = false;

  /// Whether the recent entries are on screen, or will be soon.
  bool _isAsking = false;

  @override
  void initState() {
    super.initState();
    _places = App.of(context).places..addListener(_follow);
    _tab = _last = PhoneTab.of(_places.trail.first);
    _trails[_tab] = _places.trail;
  }

  @override
  void dispose() {
    _places.removeListener(_follow);
    _folded.dispose();
    _shown.dispose();
    for (final each in [_turn, _fold, _dock]) {
      each.dispose();
    }
    super.dispose();
  }

  /// A new entry and a bank file need the whole phone, and what asks something has its answers there.
  static bool _leavesDock(Place place) => switch (place) {
    TransactionsPlace(:final isAdding) => !isAdding,
    FilesPlace(:final fileId, :final isImport) => fileId == null && !isImport,
    ReviewPlace() => false,
    _ => true,
  };

  /// Whether it has messages above its own buttons, see [AboveBar].
  static bool _showsToasts(Place place) => switch (place) {
    ReviewPlace() || FilesPlace(isImport: true) => true,
    _ => false,
  };

  bool get _hasDock => _leavesDock(_places.current);

  void _follow() {
    final trail = _places.trail, tab = PhoneTab.of(trail.first);
    setState(() {
      _trails[tab] = trail;
      if (tab == _tab) return;
      _last = _tab;
      _tab = tab;
      _turn
        ..duration = motion(context, 260)
        ..forward(from: 0);
    });
    _setFolded(false);
    _dock.duration = motion(context, _hasDock ? 420 : 100);
    _hasDock ? _dock.forward() : _dock.reverse();
  }

  void _setFolded(bool isFolded) {
    _way = 0;
    if (_isFolded == isFolded) return;
    _isFolded = isFolded;
    _fold.duration = motion(context, 300);
    isFolded ? _fold.forward() : _fold.reverse();
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (Scrollable.maybeOf(notification.context!) case final scrolled?) {
      _scrolled[(_tab, _places.trail.length)] = scrolled;
    }
    // At its ends a page can spring back, which nobody meant.
    if (notification is! ScrollUpdateNotification || metrics.outOfRange) return false;
    final by = notification.scrollDelta ?? 0;
    _way = by.sign == _way.sign ? _way + by : by;
    if (_way < -12 || metrics.extentBefore < 8) {
      _setFolded(false);
    } else if (_way > 24 && !MediaQuery.accessibleNavigationOf(context)) {
      _setFolded(true);
    }
    return false;
  }

  /// Another tab is as the person left it. The same one goes back to its first page, then to the top
  /// of that, and then has nothing chosen any more.
  void _open(PhoneTab tab) {
    unawaited(HapticFeedback.selectionClick());
    if (tab != _tab) return _places.resume(tab.resumeIn(_places, _trails[tab]));
    if (_places.canGoBack) return _places.reset(_places.trail.first);
    final scrolled = _scrolled[(tab, 1)];
    if (scrolled == null || !scrolled.mounted || scrolled.position.extentBefore <= 0) {
      return _places.reset(tab.startIn(_places));
    }
    final top = scrolled.position.minScrollExtent, time = motion(context, 420);
    time == Duration.zero
        ? scrolled.position.jumpTo(top)
        : unawaited(scrolled.position.animateTo(top, duration: time, curve: Curves.easeOutCubic));
  }

  void _add() {
    unawaited(HapticFeedback.lightImpact());
    _places.open(const TransactionsPlace(isAdding: true));
  }

  /// Offers what was typed lately. What is chosen is only filled in, so that a wrong tap adds nothing.
  Future<void> _addAgain() async {
    if (_isAsking) return;
    _isAsking = true;
    unawaited(HapticFeedback.mediumImpact());
    final App(:ledger, :today) = App.of(context);
    final from = _places.current;
    try {
      final recent = await ledger.ask(RecentQuery(today: today));
      if (!mounted || _places.current != from) return;
      Recent? chosen;
      if (recent.isNotEmpty) {
        chosen = await chooseRecent(context, recent, folded: _folded.value);
        if (chosen == null || !mounted || _places.current != from) return;
      }
      _places.open(TransactionsPlace(isAdding: true, line: chosen?.line ?? ''));
    } on LedgerTrouble catch (trouble) {
      if (mounted) App.of(context).toasts.trouble(trouble);
    } finally {
      _isAsking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shape = DockShape.of(context), room = shape.roomIn(MediaQuery.sizeOf(context));
    return PopScope(
      canPop: !_places.canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _places.back();
      },
      child: DockScope(
        folded: _folded,
        unfold: () => _setFolded(false),
        child: ColoredBox(
          color: context.tones.paper,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: HeroControllerScope.none(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final tab in PhoneTab.values)
                        if (_trails[tab] case final trail?)
                          _TabView(
                            key: ValueKey(tab),
                            turn: _turn,
                            // From the side that it is on in the dock.
                            comesFrom: tab == _tab ? (_tab.index - _last.index).sign : null,
                            isLast: tab == _last,
                            child: _pagesOf(tab, trail, shape, room),
                          ),
                    ],
                  ),
                ),
              ),
              RepaintBoundary(
                child: PhoneDock(
                  tab: _tab,
                  folded: _folded,
                  shown: _shown,
                  isShown: _hasDock,
                  onTab: _open,
                  onAdd: _add,
                  onAddAgain: () => unawaited(_addAgain()),
                  onUnfold: () => _setFolded(false),
                ),
              ),
              if (!_showsToasts(_places.current))
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: _hasDock ? room + 10 : MediaQuery.viewPaddingOf(context).bottom + 12,
                  child: Center(child: ToastView(App.of(context).toasts)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pagesOf(PhoneTab tab, List<Place> trail, DockShape shape, double room) => Navigator(
    pages: [
      for (final (i, place) in trail.indexed)
        _PlacePage(
          i,
          key: ValueKey((i, _isNew(place))),
          from: _isNew(place) ? () => shape.plus(_folded.value) : null,
          child: _leavesDock(place) ? _AboveDock(room, child: _pageOf(place)) : _pageOf(place),
        ),
    ],
    onDidRemovePage: (page) {
      // Only if a finger did it. Otherwise the trail is shorter already.
      if (tab == _tab && _places.trail.length == (page as _PlacePage).at + 1) _places.back();
    },
  );

  static bool _isNew(Place place) => place is TransactionsPlace && place.isAdding;

  Widget _pageOf(Place place) => switch (place) {
    OverviewPlace() => OverviewPage(place),
    AccountsPlace(account: _?) => AccountPage(place),
    AccountsPlace() => AccountsPage(place),
    OwnersPlace() => const OwnersPage(),
    ReportsPlace(cell: _?) => ReportLinePage(place),
    ReportsPlace() => ReportsPage(place),
    TransactionsPlace(isAdding: true, :final line) => AddPage(line: line),
    TransactionsPlace(:final entryId?) => TransactionPage(entryId),
    TransactionsPlace() => TransactionsPage(place),
    FilesPlace(fileId: _?) => FilePage(place),
    FilesPlace(isImport: true) => const ImportPage(),
    FilesPlace() => const FilesPage(),
    PricesPlace() => const PricesPage(),
    InvestmentsPlace() => const _OnTheComputer(
      'Investments',
      'Your computer shows what you gained with shares and funds. What they are worth counts here '
          'too.',
    ),
    ReviewPlace() => ReviewPage(place),
    AgentsPlace() => const _OnTheComputer(
      'Agents',
      'AI apps only connect to Pursefolk on your computer, and it has the record of what they did.',
    ),
    YearEndPlace() => const _OnTheComputer(
      'Year end',
      'Your computer shows what a year still needs, and saves the files for your accountant.',
    ),
    DevicesPlace() => SyncPage(openSettings: widget.openSettings, scanner: widget.scanner),
  };
}

/// [at] is where it is in the trail. It grows out of [from] if that is given.
class _PlacePage extends MaterialPage<void> {
  const _PlacePage(this.at, {required super.child, this.from, super.key});
  final int at;
  final Rect Function()? from;

  @override
  Route<void> createRoute(BuildContext context) => switch (from) {
    null => super.createRoute(context),
    final from => RevealRoute(
      page: this,
      childOf: (page) => (page as _PlacePage).child,
      from: from,
      transitionDuration: motion(context, 420),
    ),
  };
}

/// Tells a page how much of its bottom the dock is over.
class _AboveDock extends StatelessWidget {
  const _AboveDock(this.room, {required this.child});
  final double room;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(padding: MediaQuery.paddingOf(context).copyWith(bottom: room)),
    child: child,
  );
}

/// The pages of one tab. They stay as they are while another one is on screen.
class _TabView extends StatelessWidget {
  const _TabView({
    required this.turn,
    required this.comesFrom,
    required this.isLast,
    required this.child,
    super.key,
  });
  final Animation<double> turn;

  /// Below zero for the left. Null if it isn't on screen, or is about to go.
  final int? comesFrom;
  final bool isLast;
  final Widget child;

  // One is gone before the other comes, so that no two texts are on top of each other.
  static const _going = Interval(0, 0.28), _coming = Interval(0.28, 1, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final from = comesFrom, isHere = from != null;
    return AnimatedBuilder(
      animation: turn,
      builder: (context, child) {
        final come = _coming.transform(turn.value);
        final seen = isHere
            ? come
            : isLast
            ? 1 - _going.transform(turn.value)
            : 0.0;
        return Offstage(
          offstage: !isHere && seen == 0,
          child: Opacity(
            opacity: seen,
            child: Transform.translate(
              offset: Offset(isHere ? 20.0 * from * (1 - come) : 0, 0),
              child: child,
            ),
          ),
        );
      },
      child: TickerMode(
        enabled: isHere,
        child: IgnorePointer(
          ignoring: !isHere,
          child: ExcludeFocus(
            excluding: !isHere,
            child: ExcludeSemantics(
              excluding: !isHere,
              // The back button is only about what is on screen.
              child: NotificationListener<NavigationNotification>(
                onNotification: (_) => !isHere,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// For what only the Mac can do yet.
class _OnTheComputer extends StatelessWidget {
  const _OnTheComputer(this.title, this.text);
  final String title, text;

  @override
  Widget build(BuildContext context) => PhonePage(
    title: title,
    child: (App.of(context).sync?.isOwn ?? false)
        ? const EmptyState(
            title: 'This needs a computer',
            text: 'Put your ledger on your computer too, and Pursefolk shows it there.',
          )
        : EmptyState(title: 'This is on your computer', text: text),
  );
}
