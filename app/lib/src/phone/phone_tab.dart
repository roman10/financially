import '../screen.dart';

/// The main pages of the phone, in the order of its dock.
enum PhoneTab {
  overview('Overview', Glyph.home),
  accounts('Accounts', Glyph.accounts),
  reports('Reports', Glyph.report),
  transactions('Transactions', Glyph.transactions);

  const PhoneTab(this.title, this.glyph);
  final String title;
  final Glyph glyph;

  /// The page with nothing chosen, still about the same person as the one before it, and with the
  /// months that the person last looked back on.
  Place startIn(Places places) {
    final OverviewPlace(:period, :isTable) = places.lastOverview;
    final whose = whoseIn(places.trail);
    return switch (this) {
      overview => OverviewPlace(period: period, isTable: isTable, whose: whose),
      accounts => AccountsPlace(whose: whose),
      reports => ReportsPlace(whose: whose),
      transactions => TransactionsPlace(filter: TransactionFilter(whose: whose)),
    };
  }

  /// How the person left it, which [kept] says, or else its start. It also begins again if it was
  /// about somebody else. A month that was chosen on the overview is only for a look.
  List<Place> resumeIn(Places places, List<Place>? kept) {
    final start = startIn(places);
    if (kept == null || whoseIn(kept) != whoseIn(places.trail)) return [start];
    return [
      this == overview ? start : kept.first,
      // What came of an import is only said once.
      ...kept.skip(1).where((place) => !(place is FilesPlace && place.isImport)),
    ];
  }

  /// Whom the pages of a [trail] are about.
  static Whose whoseIn(List<Place> trail) => switch (trail.first) {
    OverviewPlace(:final whose) ||
    AccountsPlace(:final whose) ||
    ReportsPlace(:final whose) => whose,
    TransactionsPlace(:final filter) => filter.whose,
    _ => const Everyone(),
  };

  static PhoneTab of(Place place) => switch (place) {
    AccountsPlace() || OwnersPlace() => accounts,
    ReportsPlace() => reports,
    TransactionsPlace() => transactions,
    _ => overview,
  };
}
