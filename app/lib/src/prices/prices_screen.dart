import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart' show keyedSources;

import '../screen.dart';
import '../shell/sections.dart';
import 'asset_form.dart';
import 'asset_list.dart';
import 'key_panel.dart';
import 'rates_panel.dart';

/// What everything is worth that isn't money in the main currency, and where that is from.
class PricesScreen extends StatefulWidget {
  const PricesScreen(this.place, {super.key});
  final PricesPlace place;

  @override
  State<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends State<PricesScreen> {
  bool _isAdding = false;

  /// With less than this for everything, both parts are below each other.
  static const _wide = 860.0;

  void _add(bool isAdding) => setState(() => _isAdding = isAdding);

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return Column(
      children: [
        LedgerBuilder(
          query: const IsCompanyQuery(),
          waiting: const TopBar(''),
          builder: (context, isCompany) => TopBar(
            isCompany ? Sections.companyPrices : 'Prices',
            children: [Button('Add something you own', isQuiet: true, onPressed: () => _add(true))],
          ),
        ),
        Expanded(
          child: LedgerBuilder(
            query: PricesQuery(today: today),
            builder: (context, prices) => LayoutBuilder(
              builder: (context, constraints) => PageScroll(
                key: const PageStorageKey('prices'),
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                child: _parts(prices, today, isWide: constraints.maxWidth - 56 >= _wide),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _parts(PricesShown prices, Day today, {required bool isWide}) {
    final own = FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isAdding) AssetForm(currency: prices.mainCurrency, onDone: () => _add(false)),
          AssetList(prices, opened: widget.place.code, today: today),
        ],
      ),
    );
    final sources = FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 26,
        children: [
          RatesPanel(prices, today: today),
          // A business rarely has shares, so nothing is asked about them before it does.
          if (!prices.isCompany ||
              prices.assets.any((asset) => asset.kind.isTraded) ||
              keyedSources.any((source) => App.of(context).prices.hasKey(source.id)))
            const KeyPanel(),
        ],
      ),
    );
    return isWide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 36,
            children: [
              Expanded(child: own),
              SizedBox(width: 300, child: sources),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 26,
            children: [own, sources],
          );
  }
}
