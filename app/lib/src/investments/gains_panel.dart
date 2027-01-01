import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'gain_lines.dart';

/// All gains together, once for each currency, and what isn't in them.
class GainsPanel extends StatelessWidget {
  const GainsPanel(this.investments, {super.key});
  final InvestmentsShown investments;

  @override
  Widget build(BuildContext context) {
    final InvestmentsShown(:totals, :withoutCost, :dividendsApart, :leftOut) = investments;
    final quiet = TextStyle(color: context.tones.ink2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        for (final InvestmentTotal(:currency, :gain, :returned, :without) in totals)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Semantics(
                header: true,
                child: Text(
                  totals.length == 1 ? 'Gains so far' : 'Gains so far in $currency',
                  style: Type.heading,
                ),
              ),
              GainLines(gain, returned),
              if (without.isNotEmpty) Text('Without ${listed(without)}.', style: quiet),
            ],
          ),
        if (withoutCost.isNotEmpty)
          Text(
            'The ledger doesn’t have what all of ${listed(withoutCost)} cost, so nothing is known '
            'about gains on what is missing.',
            style: quiet,
          ),
        if (dividendsApart.isNotEmpty)
          Text(
            'Without ${listed([for (final money in dividendsApart) money.text])} of dividends that '
            'don’t say which investment paid them.',
            style: quiet,
          ),
        Text('Before tax.', style: quiet),
        for (final (:id, :text, :why) in leftOut)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('Not counted. $text', style: TextStyle(color: context.tones.gap)),
              Text(why, style: quiet),
              TextLink(
                'Remove it',
                label: 'Remove $text',
                onPressed: () => unawaited(App.of(context).ledger.change(ForgetEvent(id))),
              ),
            ],
          ),
      ],
    );
  }
}
