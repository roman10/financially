import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../files/formats_folder.dart';
import '../overview/spending.dart';
import '../reports/flows.dart';
import '../review/proposed.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/names.dart';
import '../shared/owners.dart';
import '../shared/pays_for.dart';
import '../shared/whose.dart';
import '../shared/words.dart' as words;
import 'company.dart';
import 'kind.dart';

/// The ledger as it is now, with what several queries need from it. After a change there is a new
/// one, so what takes long to work out can be kept here as a `late final`,
/// but no amounts as they are written: those can be hidden and shown without a change.
class LedgerNow {
  LedgerNow(this.ledger, {this.folder});
  final Ledger ledger;

  /// The folder with the formats that the person made by labelling columns. Null for a ledger without
  /// one beside it, as on a phone.
  final FormatsFolder? folder;

  /// Every format that a file in this ledger can have been read with. New ones are read as
  /// `FilesReader` does it.
  List<Format> formats() => mergeFormats(formatsHere(), formatsKept());

  /// Those that come with the app, and those in [folder] in their place.
  ///
  /// They aren't kept, because a format that was just made has to be there at once, and reading a few
  /// small files is quick.
  List<Format> formatsHere() => mergeFormats(builtInFormats(), folder?.formats() ?? const []);

  /// Those that this ledger has, wherever they were made, but for those in [folder], because a person
  /// can change them there.
  List<Format> formatsKept() {
    final here = {for (final format in folder?.formats() ?? const <Format>[]) format.id};
    return [
      for (final format in formatsFrom(ledger.formats))
        if (!here.contains(format.id)) format,
    ];
  }

  /// Leaves out those that a newer version of the app has made.
  static List<Format> formatsFrom(Map<String, String> texts) => [
    for (final text in texts.values) ?_formatOf(text),
  ];

  static Format? _formatOf(String text) {
    try {
      return Format.parse(text);
    } on FormatException {
      return null;
    }
  }

  /// Whether a person made it, and not only put it in the place of one that comes with the app.
  static bool isOwn(Format format) => !_builtIn.contains(format.id);
  static final _builtIn = {for (final format in builtInFormats()) format.id};

  /// Keeps [formats] in the ledger, for the other devices it is shared with.
  void keepFormats(Iterable<Format> formats) =>
      ledger.keepFormats({for (final Format(:id, :text) in formats.where(isOwn)) id: text});

  late final Names names = Names.of(ledger);

  /// Whose each account is.
  late final Owners owners = Owners.of(ledger, paysFor);

  /// What each debt pays for.
  late final PaysFor paysFor = PaysFor.of(ledger.entries);

  /// What each account has that belongs to [whose].
  Belongings of(Whose whose) => Belongings(owners, whose);

  /// The currency that totals are in: the one that was chosen for a business, or else the
  /// [usualCurrency].
  late final String mainCurrency =
      (isOfCompany(ledger) ? chosenCurrency(ledger) : null) ?? usualCurrency;

  /// The currency that most accounts are in.
  late final String usualCurrency = _mostCommon();

  /// The year of the reports. Only that of a business can end in another month than December.
  late final FinancialYear financialYear = isOfCompany(ledger)
      ? financialYearOf(ledger)
      : FinancialYear.calendar;

  /// Tells which transactions were with the same payee.
  late final Payees payees = Payees(ledger.entries.whereType<Transaction>().map(words.readOf));

  /// What to call a transaction. Empty if nothing is known about it.
  String titleOf(Transaction entry) => words.titleOf(entry, codes: _codes);

  /// What investments are called in the ledger, such as `KITE`.
  late final Set<String> _codes = {
    for (final entry in ledger.entries)
      ...switch (entry) {
        Commodity(:final currency) => [currency],
        Transaction(:final postings) => [
          for (final posting in postings)
            if (posting.isUnits) ?posting.currency,
        ],
        _ => const <String>[],
      },
  };

  /// What everything is worth.
  late final Prices prices = Prices.of(ledger);

  /// How much each category cost, and how much came in from each, month by month.
  CategoryTotals spendingOf(Whose whose) =>
      _spending[whose] ??= CategoryTotals.of(this, allSpending, whose);

  /// The same as a report counts it: what isn't sorted is under the category that is surely proposed
  /// for it, and what the CPF paid isn't in it. Everything has to be matched for that, which takes a
  /// while in a long ledger.
  CategoryTotals spendingAsInReport(Whose whose) => _asInReport[whose] ??= CategoryTotals.of(
    this,
    allSpending,
    whose,
    proposed: Proposed.of(this),
    isCpf: Flows.of(this, whose).isCpf,
  );
  CategoryTotals incomeOf(Whose whose) =>
      _income[whose] ??= CategoryTotals.of(this, 'Income', whose);
  final _spending = <Whose, CategoryTotals>{},
      _asInReport = <Whose, CategoryTotals>{},
      _income = <Whose, CategoryTotals>{};

  /// What the bank files say about each account, month by month.
  late final Cover cover = Cover.of(ledger);

  /// How the bank files here were read.
  late final HeldReadings readings = ledger.readings;

  /// Tells whether files are read as they were by another version, or before the person had a format.
  String reading() {
    final own = [...?folder?.formats(), ...formatsKept()]..sort((a, b) => a.id.compareTo(b.id));
    return [
      builtInReading,
      if (own.isNotEmpty) fingerprint([for (final format in own) format.text]),
    ].join(' ');
  }

  String _mostCommon() =>
      mostCommon([for (final account in ledger.bankAccounts) account.currency]) ?? 'SGD';
}

/// The currency that is in [all] most often, the first by its code if several are. Null if there is none.
String? mostCommon(List<String> all) {
  final uses = <String, int>{};
  for (final currency in all) {
    uses[currency] = (uses[currency] ?? 0) + 1;
  }
  final currencies = uses.keys.toList()
    ..sort((a, b) => uses[b] == uses[a] ? a.compareTo(b) : uses[b]!.compareTo(uses[a]!));
  return currencies.firstOrNull;
}
