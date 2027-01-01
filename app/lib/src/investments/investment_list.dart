import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'event_forms.dart';
import 'gain_lines.dart';

/// Every investment with what it gained: first what the person has, then what they had. One of them
/// can be open, to show how that came about.
class InvestmentList extends StatelessWidget {
  const InvestmentList(this.investments, {required this.opened, required this.today, super.key});
  final InvestmentsShown investments;

  /// The code of the one that is open.
  final String? opened;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final InvestmentsShown(:held, :sold) = investments;
    final first = held.firstOrNull ?? sold.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, some) in [('What you have', held), ('What you sold', sold)])
          if (some.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.only(top: some.first == first ? 0 : 22, bottom: 4),
              child: Semantics(header: true, child: Text(title, style: Type.heading)),
            ),
            for (final (i, investment) in some.indexed) ...[
              if (i > 0) const Rule(),
              _InvestmentRow(
                investment,
                key: ValueKey((investment.code, investment.cost.currency)),
                isOpen: investment.code == opened,
                isFirst: investment == first,
                accounts: investments.accounts,
                today: today,
              ),
            ],
          ],
      ],
    );
  }
}

class _InvestmentRow extends StatelessWidget {
  const _InvestmentRow(
    this.investment, {
    required this.isOpen,
    required this.isFirst,
    required this.accounts,
    required this.today,
    super.key,
  });
  final InvestmentShown investment;
  final bool isOpen, isFirst;

  /// Everywhere that units can move to.
  final List<HoldingAccount> accounts;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final InvestmentShown(:code, :name, :units, :isHeld, :cost, :worth, :dealings, :gain) =
        investment;
    final places = App.of(context).places, tones = context.tones;
    final about = units.isNegative
        ? '${Money(units.abs(), code, called: '').number} more sold than came in'
        : isHeld
        ? '${Money(units, code, called: '').number} for ${cost.text}'
        : 'until ${dealings.first.day.near(today)}';
    final now = !isHeld ? null : worth?.text ?? 'no price yet';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onPressed: () => places.replace(InvestmentsPlace(code: isOpen ? null : code)),
          autofocus: isFirst,
          label: [
            name,
            about,
            if (now != null) worth == null ? now : 'worth $now',
            'gained ${gain.afterFees?.signed ?? 'not known'}',
          ].join(', '),
          builder: (context, state) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Expanded(
                  child: _two(
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Type.strong.copyWith(
                        decoration: state.isHovered ? TextDecoration.underline : null,
                      ),
                    ),
                    Text(about, style: Type.small.copyWith(color: tones.ink3)),
                  ),
                ),
                _two(
                  GainText(gain.afterFees, style: Type.strong),
                  now == null
                      ? null
                      : Text(
                          worth == null ? now : 'worth $now',
                          style: Type.small.copyWith(color: tones.ink3),
                        ),
                  isRight: true,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: PressSign.ofRow(context, state, glyph: Glyph.down, isTurned: isOpen),
                ),
              ],
            ),
          ),
        ),
        if (isOpen) _Opened(investment, accounts: accounts, today: today),
      ],
    );
  }

  static Widget _two(Widget above, Widget? below, {bool isRight = false}) => Column(
    crossAxisAlignment: isRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    spacing: 1,
    children: [above, ?below],
  );
}

/// How the gain of one investment adds up, and everything that was bought and sold.
class _Opened extends StatelessWidget {
  const _Opened(this.investment, {required this.accounts, required this.today});
  final InvestmentShown investment;
  final List<HoldingAccount> accounts;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final InvestmentShown(:code, :name, :gain, :dealings, :isHeld, :wasShort, :hasOldUnits) =
        investment;
    final tones = context.tones, places = App.of(context).places;
    final wrong = [
      if (wasShort)
        'More was sold than had come in. Import older files if something is missing. Selling what '
            'you don’t have yet isn’t supported.',
      if (hasOldUnits)
        'Some units are from before a share split that the ledger doesn’t know, so these numbers are '
            'wrong. Add the split to put them right.',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final text in wrong) Text(text, style: TextStyle(color: tones.gap)),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                GainLines(gain, investment.returned),
                if (investment.averageCost case final each?)
                  Text(
                    'They cost ${each.text} each, on average',
                    style: Type.small.copyWith(color: tones.ink2),
                  ),
                if (isHeld)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextLink.fact(
                      _priceText,
                      label: '$name, $_priceText',
                      onPressed: () => places.open(PricesPlace(code: code)),
                      style: Type.small.copyWith(
                        color: investment.isOldPrice ? tones.gap : tones.ink2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final dealing in dealings) _DealingRow(dealing, today: today)],
          ),
          _Additions(investment, accounts: accounts, today: today),
        ],
      ),
    );
  }

  /// What the gain on the rest is worked out with. Prices are changed where it leads.
  String get _priceText {
    final InvestmentShown(:price, :priceDay, :isPaidPrice, :isOldPrice) = investment;
    if (price == null || priceDay == null) return 'Say what one is worth';
    final day = priceDay.near(today);
    return [
      '${price.text} each',
      if (isPaidPrice) 'what was paid on $day' else '${isOldPrice ? 'only from' : 'on'} $day',
    ].join(', ');
  }
}

/// What a person can add that no file tells of.
class _Additions extends StatefulWidget {
  const _Additions(this.investment, {required this.accounts, required this.today});
  final InvestmentShown investment;
  final List<HoldingAccount> accounts;
  final Day today;

  @override
  State<_Additions> createState() => _AdditionsState();
}

class _AdditionsState extends State<_Additions> {
  EventForm? _adding;

  void _set(EventForm? adding) => setState(() => _adding = adding);

  @override
  Widget build(BuildContext context) {
    final _Additions(:investment, :accounts, :today) = widget;
    return switch (_adding) {
      final form? => EventPanel(
        form,
        investment,
        accounts: accounts,
        today: today,
        onDone: () => _set(null),
      ),
      null => Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          for (final form in EventForm.values)
            if (form.fits(investment, accounts))
              TextLink(
                form.link,
                label: '${investment.name}, ${form.link.toLowerCase()}',
                onPressed: () => _set(form),
                sign: Glyph.down,
                style: Type.small,
              ),
        ],
      ),
    };
  }
}

/// A purchase, a sale or the like, which opens its transaction.
class _DealingRow extends StatelessWidget {
  const _DealingRow(this.dealing, {required this.today});
  final DealingShown dealing;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final DealingShown(:day, :text, :gain, :opens) = dealing;
    return Pressable(
      onPressed: () => App.of(context).places.open(opens),
      isLink: true,
      label: [day.near(today), text, if (gain != null) 'gained ${gain.signed}'].join(', '),
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            SizedBox(
              width: 88,
              child: Text(day.near(today), style: TextStyle(color: context.tones.ink3)),
            ),
            Expanded(
              child: Text(
                text,
                style: TextStyle(decoration: state.isHovered ? TextDecoration.underline : null),
              ),
            ),
            if (gain != null) GainText(gain),
            Padding(padding: const EdgeInsets.only(top: 4), child: PressSign.ofRow(context, state)),
          ],
        ),
      ),
    );
  }
}
