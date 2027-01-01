import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../parts/glyph.dart';

/// The screens in the sidebar, in the order of ⌘1 to ⌘9. Those after the ninth have no key. A business
/// has them in the order of `Sections`.
enum Section {
  overview('Overview', Glyph.home, OverviewPlace()),
  accounts('Accounts', Glyph.accounts, AccountsPlace()),
  investments('Investments', Glyph.rising, InvestmentsPlace()),
  reports('Reports', Glyph.report, ReportsPlace()),
  review('Review', Glyph.review, ReviewPlace()),
  transactions('Transactions', Glyph.transactions, TransactionsPlace()),
  files('Files', Glyph.file, FilesPlace()),
  prices('Prices', Glyph.price, PricesPlace()),
  devices('Devices', Glyph.phone, DevicesPlace()),
  agents('Agents', Glyph.plug, AgentsPlace()),
  yearEnd('Year end', Glyph.calendar, YearEndPlace());

  const Section(this.title, this.glyph, this.start);
  final String title;
  final Glyph glyph;

  /// Those about the ledger, as the sidebar groups them: what there is, what happened, and where it
  /// comes from. [devices] and [agents] are apart from them, and not always there. [yearEnd] is only for
  /// a business.
  static const groups = [
    [overview, accounts, investments, reports],
    [review, transactions],
    [files, prices],
  ];

  /// All of the [groups], in the order of the enum.
  static final main = [for (final group in groups) ...group];

  /// The screen with nothing chosen.
  final Place start;

  static Section of(Place place) => switch (place) {
    OverviewPlace() => overview,
    AccountsPlace() || OwnersPlace() => accounts,
    ReportsPlace() => reports,
    ReviewPlace() => review,
    TransactionsPlace() => transactions,
    FilesPlace() => files,
    PricesPlace() => prices,
    InvestmentsPlace() => investments,
    DevicesPlace() => devices,
    AgentsPlace() => agents,
    YearEndPlace() => yearEnd,
  };
}

/// What the window shows. Get it with `App.of(context).places`.
///
/// A screen gets its [Place] and follows it: what is chosen, the filter and the month are there and
/// not in the screen, so that every other screen can open exactly that.
class Places extends ChangeNotifier {
  Place _current = Section.overview.start;
  final _past = <Place>[];
  final _last = <Section, Place>{};

  /// The overview as the person last had it.
  OverviewPlace get lastOverview => _lastOverview;
  OverviewPlace _lastOverview = const OverviewPlace();

  Place get current => _current;
  Section get section => Section.of(_current);

  /// How the person got here, which ends with [current].
  List<Place> get trail => [..._past, _current];
  bool get canGoBack => _past.isNotEmpty;

  /// Opens something, from which [back] leads here again.
  void open(Place place) {
    _past.add(_current);
    if (_past.length > 50) _past.removeAt(0);
    replace(place);
  }

  /// Changes what this screen shows, such as the chosen row. That isn't a step to go back from.
  void replace(Place place) {
    _current = place;
    // Nobody comes back to a screen to set it up again.
    if (place is! OwnersPlace) _last[Section.of(place)] = place;
    if (place is OverviewPlace) _lastOverview = place;
    notifyListeners();
  }

  /// Opens a screen as the person left it, or with nothing chosen if it is open already.
  void show(Section to) => open(to == section ? to.start : _last[to] ?? to.start);

  /// Begins again at [place], from which nothing leads back.
  void reset(Place place) => resume([place]);

  /// Goes to the end of a [trail] that was left before, from which [back] leads along it.
  void resume(List<Place> trail) {
    _past
      ..clear()
      ..addAll(trail.take(trail.length - 1));
    replace(trail.last);
  }

  void back() {
    if (canGoBack) replace(_past.removeLast());
  }
}
