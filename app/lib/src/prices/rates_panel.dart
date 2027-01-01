import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ledger/ledger_switcher.dart';
import '../phone/phone_ledgers.dart';
import '../reports/company_settings.dart';
import '../screen.dart';
import '../shell/sections.dart';

/// The rate of each currency in the ledger, and whether this device fetches them. The Mac and the phone
/// both show it, because each has a switch of its own.
class RatesPanel extends StatelessWidget {
  const RatesPanel(this.prices, {required this.today, super.key});
  final PricesShown prices;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.prices, app.switcher, app.phones]),
      builder: (context, _) => _build(context, app),
    );
  }

  Widget _build(BuildContext context, App app) {
    final PricesShown(:rates, :isFetching, :trouble, :mainCurrency) = prices;
    final small = Type.small.copyWith(color: context.tones.ink3);
    final isOnPhone = isPhone(context), device = ThisDevice.name;
    // Null if it is the only one.
    final ledger = switch (app) {
      App(switcher: LedgerSwitcher(isMany: true, :final current)) => current.title,
      App(phones: PhoneLedgers(isMany: true, :final current?)) => current.title,
      _ => null,
    };
    final forIt = ledger == null ? '' : ' for $ledger';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(header: true, child: Text('Exchange rates', style: Type.heading)),
        if (rates.isEmpty)
          Text(
            'Everything is in $mainCurrency, so none are needed.',
            style: TextStyle(color: context.tones.ink2),
          ),
        for (final rate in rates) _RateLine(rate, today: today),
        if (prices.isCompany)
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink(
              'Change the reporting currency',
              sign: Glyph.forward,
              onPressed: () => unawaited(showCompanySettings(context, app)),
            ),
          ),
        Text(
          isFetching
              ? '${rates.isEmpty ? 'If another currency comes in, this' : 'This'} $device fetches '
                    'them$forIt once a day from central banks by Frankfurter, or else from '
                    'Currency API. Both are free. They are asked for the same list for everybody, '
                    'so they don’t see which currencies you have.'
              : 'This $device doesn’t fetch any$forIt. Those that it has stay, and those in your '
                    'ledger count.',
          style: small,
        ),
        if (isFetching && trouble != null)
          Text(trouble, style: small.copyWith(color: context.tones.gap)),
        Text(
          isOnPhone
              ? 'This counts only for this phone. Your computer and other phones have their own '
                    'switch.'
              : 'This counts only for this $device. Each phone has its own switch, on its '
                    '${prices.isCompany ? Sections.companyPrices : 'Prices'} page.',
          style: small,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (isFetching)
              Button(
                app.prices.isRunning ? 'Fetching…' : 'Fetch now',
                isQuiet: true,
                onPressed: app.prices.isRunning
                    ? null
                    : () => unawaited(app.prices.update(isAgain: true)),
              ),
            Button(
              isFetching ? 'Turn off' : 'Turn on',
              isQuiet: true,
              onPressed: () =>
                  unawaited(app.ledger.change(FetchRates(isOn: !isFetching, ledger: ledger))),
            ),
          ],
        ),
      ],
    );
  }
}

class _RateLine extends StatelessWidget {
  const _RateLine(this.shown, {required this.today});
  final RateShown shown;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final RateShown(:currency, :rate, :day, :isOld) = shown;
    final tones = context.tones;
    return MergeSemantics(
      // Below each other if the person needs large text.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 10,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: Text(currency, style: Type.name),
              ),
              Flexible(child: Text(rate == null ? 'no rate' : _written(rate))),
            ],
          ),
          if (day != null)
            Text(
              '${isOld ? 'only from' : 'on'} ${day.near(today)}',
              style: Type.small.copyWith(color: isOld ? tones.gap : tones.ink3),
            ),
        ],
      ),
    );
  }

  /// Four digits are enough to see it move, also for a yen.
  static String _written(Money rate) {
    var scale = 4;
    for (var least = Decimal.one; rate.amount < least && scale < 12; least = least / _ten) {
      scale++;
    }
    final short = Money(rate.amount.withScale(scale).trimmed, rate.currency);
    // Everybody knows these.
    return Money.exactly(() => short.text);
  }

  static final _ten = Decimal.parse('10');
}
