import 'package:material_ui/material_ui.dart';

import '../prices/rates_panel.dart';
import '../screen.dart';
import '../shell/sections.dart';
import 'phone_page.dart';

/// Whether this phone fetches exchange rates, which it does by itself. Other prices are set on the Mac.
class PricesPage extends StatelessWidget {
  const PricesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return LedgerBuilder(
      query: const IsCompanyQuery(),
      builder: (context, isCompany) => PhonePage(
        title: isCompany ? Sections.companyPrices : 'Prices',
        child: LedgerBuilder(
          query: PricesQuery(today: today),
          builder: (context, prices) => ListView(
            key: const PageStorageKey('prices'),
            padding: const EdgeInsets.fromLTRB(phoneEdge, 10, phoneEdge, 40),
            children: [
              RatesPanel(prices, today: today),
              const SizedBox(height: 28),
              Semantics(header: true, child: Text('Shares and other prices', style: Type.heading)),
              const SizedBox(height: 8),
              Text(
                (App.of(context).sync?.isOwn ?? false)
                    ? 'These can only be set in Pursefolk on a computer. Put your ledger there to '
                          'have them.'
                    : 'These are set on your computer. What you enter there comes here when this phone '
                          'syncs. What your computer fetches with your own key doesn’t, so a share can '
                          'have an older price here, or none.',
                style: TextStyle(color: context.tones.ink2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
