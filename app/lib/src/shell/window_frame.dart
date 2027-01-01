import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../accounts/accounts_screen.dart';
import '../accounts/owners_screen.dart';
import '../agents/agents_screen.dart';
import '../app.dart';
import '../devices/devices_screen.dart';
import '../devices/get_ledger_screen.dart';
import '../devices/sharing.dart';
import '../files/ask_for_files.dart';
import '../files/files_screen.dart';
import '../ledger/ledger_builder.dart';
import '../investments/investments_screen.dart';
import '../overview/overview_screen.dart';
import '../parts/toast_view.dart';
import '../prices/prices_screen.dart';
import '../reports/reports_screen.dart';
import '../review/review_screen.dart';
import '../transactions/transactions_screen.dart';
import '../safety/safety.dart';
import '../year_end/year_end_screen.dart';
import 'commands.dart';
import 'drop_area.dart';
import 'places.dart';
import 'which_ledger.dart';
import 'sections.dart';
import 'sidebar.dart';
import 'window.dart';
import 'with_sidebar.dart';

/// Everything in the window once the ledger is open. It needs an [App] above it.
class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key});

  @override
  Widget build(BuildContext context) {
    final app = App.of(context);
    return LedgerBuilder(
      query: const ShellQuery(),
      waiting: Menus(
        app: app,
        switcher: app.switcher,
        layout: app.layout,
        safety: Safety.of(context),
        child: const _Frame(shell: null, child: SizedBox.shrink()),
      ),
      builder: (context, shell) => SectionsBuilder(
        shell,
        builder: (context, sections) => _WhileAwaiting(
          app.sharing,
          builder: (context, awaiting) => Menus(
            app: app,
            shell: shell,
            screens: sections,
            switcher: app.switcher,
            layout: app.layout,
            safety: Safety.of(context),
            // Otherwise the ledger could get something that would be mixed with what comes.
            isLocked: awaiting != null,
            child: awaiting == null
                ? AsksWhichLedger(
                    child: DropArea(
                      child: _Frame(
                        shell: shell,
                        sections: sections,
                        child: _Screen(isEmpty: shell.isEmpty),
                      ),
                    ),
                  )
                : _Frame(
                    shell: shell,
                    child: BelowWindowButtons(child: GetLedgerScreen(awaiting)),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Gives [builder] what is shared if this Mac waits for the ledger of a phone, and null otherwise.
class _WhileAwaiting extends StatelessWidget {
  const _WhileAwaiting(this.sharing, {required this.builder});
  final Sharing? sharing;
  final Widget Function(BuildContext context, Sharing? awaiting) builder;

  @override
  Widget build(BuildContext context) => switch (sharing) {
    null => builder(context, null),
    final sharing => ListenableBuilder(
      listenable: sharing,
      builder: (context, _) => builder(context, sharing.isAwaiting ? sharing : null),
    ),
  };
}

class _Frame extends StatelessWidget {
  const _Frame({
    required this.shell,
    this.sections = const Sections.household(),
    required this.child,
  });
  final Shell? shell;
  final Sections sections;
  final Widget child;

  @override
  Widget build(BuildContext context) => EscDismissesToast(
    App.of(context).toasts,
    child: WithSidebar(
      layout: App.of(context).layout!,
      sidebar: Sidebar(
        shell,
        sections: sections,
        switcher: App.of(context).switcher,
        coming: App.of(context).places.section,
      ),
      child: Stack(
        children: [
          Positioned.fill(child: child),
          Positioned(
            left: 24,
            right: 24,
            bottom: 22,
            child: Center(child: ToastView(App.of(context).toasts)),
          ),
        ],
      ),
    ),
  );
}

/// The screen of the current place.
class _Screen extends StatefulWidget {
  const _Screen({required this.isEmpty});
  final bool isEmpty;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  // After the last thing on the screen, Tab goes on to the sidebar.
  final _focus = FocusScopeNode(
    debugLabel: 'Screen',
    traversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
  );
  late final Places _places = App.of(context).places;
  late Section _section = _places.section;

  @override
  void initState() {
    super.initState();
    _places.addListener(_onPlace);
  }

  void _onPlace() {
    final isOther = _places.section != _section;
    setState(() => _section = _places.section);
    // So that the keyboard works on the new screen at once.
    if (isOther) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Another ledger can be open by then.
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _places.removeListener(_onPlace);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final place = _places.current;
    return FocusScope(
      node: _focus,
      autofocus: true,
      child: KeyedSubtree(
        // Where lists were scrolled to is kept if they have a `PageStorageKey`.
        key: PageStorageKey(_section),
        child: switch (place) {
          // The first import shows its progress there.
          _ when widget.isEmpty && place is! FilesPlace => const AskForFiles(),
          OverviewPlace() => OverviewScreen(place),
          AccountsPlace() => AccountsScreen(place),
          OwnersPlace() => const OwnersScreen(),
          ReportsPlace() => ReportsScreen(place),
          ReviewPlace() => ReviewScreen(place),
          TransactionsPlace() => TransactionsScreen(place),
          FilesPlace() => FilesScreen(place),
          PricesPlace() => PricesScreen(place),
          InvestmentsPlace() => InvestmentsScreen(place),
          DevicesPlace() => const DevicesScreen(),
          AgentsPlace() => AgentsScreen(place),
          YearEndPlace() => YearEndScreen(place),
        },
      ),
    );
  }
}
