import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../ledger/ledger_builder.dart';
import 'places.dart';

/// Which screens a ledger has in the sidebar and the menus, and in what order.
///
/// The ledger of a business puts its reports first, and has what it rarely needs at the end. That of a
/// household has the order of [Section].
class Sections {
  const Sections.household() : isCompany = false, hasInvestments = true;
  const Sections.company({this.hasInvestments = false}) : isCompany = true;
  final bool isCompany;

  /// Whether Investments is there, which a business only gets once it has some.
  final bool hasInvestments;

  /// As the sidebar groups them, from the top.
  List<List<Section>> get groups => !isCompany
      ? Section.groups
      : [
          [
            Section.overview,
            Section.reports,
            Section.accounts,
            if (hasInvestments) Section.investments,
          ],
          [Section.review, Section.transactions],
          [Section.files, Section.yearEnd],
        ];

  /// Those at the bottom, before Devices and Agents.
  List<Section> get foot => isCompany ? const [Section.prices] : const [];

  /// All of them, in the order of ⌘1 to ⌘9. Devices and Agents aren't in every version of the app, but
  /// keep their keys.
  List<Section> get all => [
    for (final group in groups) ...group,
    ...foot,
    Section.devices,
    Section.agents,
  ];

  String titleOf(Section section) =>
      isCompany && section == Section.prices ? companyPrices : section.title;

  /// What Prices is called for a business, whose main use for it are exchange rates.
  static const companyPrices = 'Rates and assets';
}

/// Gives [builder] the sections of the ledger that [shell] is about.
class SectionsBuilder extends StatelessWidget {
  const SectionsBuilder(this.shell, {required this.builder, super.key});
  final Shell shell;
  final Widget Function(BuildContext context, Sections sections) builder;

  @override
  Widget build(BuildContext context) => !shell.isCompany
      ? builder(context, const Sections.household())
      : LedgerBuilder(
          query: HasInvestmentsQuery(today: App.of(context).today),
          waiting: builder(context, const Sections.company()),
          builder: (context, hasInvestments) =>
              builder(context, Sections.company(hasInvestments: hasInvestments)),
        );
}
