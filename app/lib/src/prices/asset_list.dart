import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart';

import '../accounts/owners_line.dart';
import '../screen.dart';
import 'flat_form.dart';
import 'follow_form.dart';
import 'price_form.dart';

/// Everything that a person has and that isn't money, with what it's worth. One of them can be open,
/// to change its price.
class AssetList extends StatelessWidget {
  const AssetList(this.prices, {required this.opened, required this.today, super.key});
  final PricesShown prices;

  /// The code of the one that is open.
  final String? opened;
  final Day today;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(header: true, child: Text('What you own', style: Type.heading)),
      ),
      if (prices.assets.isEmpty)
        Text(
          prices.isCompany
              ? 'Only money so far. Property or shares can be added here, and count in net assets.'
              : 'Only money so far. A home, shares or a coin can be added here, and count in your net worth.',
          style: TextStyle(color: context.tones.ink2),
        ),
      for (final (i, asset) in prices.assets.indexed) ...[
        if (i > 0) const Rule(),
        _AssetRow(asset, key: ValueKey(asset.code), isOpen: asset.code == opened, today: today),
      ],
    ],
  );
}

class _AssetRow extends StatelessWidget {
  const _AssetRow(this.asset, {required this.isOpen, required this.today, super.key});
  final AssetShown asset;
  final bool isOpen;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final AssetShown(:name, :kind, :units, :worth, :isOne, :isOld, :trouble) = asset;
    final places = App.of(context).places, tones = context.tones;
    final about = [if (!isOne) Money.isHidden ? Money.dots : '$units', kind.title].join(' · ');
    void show(bool isOpen) => places.replace(PricesPlace(code: isOpen ? asset.code : null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onPressed: () => show(!isOpen),
          label: [name, about, worth?.text ?? 'not counted', _priceText].join(', '),
          builder: (context, state) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Type.strong.copyWith(
                          decoration: state.isHovered ? TextDecoration.underline : null,
                        ),
                      ),
                      Text(about, style: Type.small.copyWith(color: tones.ink3)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 1,
                    children: [
                      Text(
                        worth?.text ?? 'not counted',
                        style: Type.strong.copyWith(color: worth == null ? tones.ink3 : null),
                      ),
                      Text(
                        _priceText,
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Type.small.copyWith(color: isOld ? tones.gap : tones.ink3),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: PressSign.ofRow(context, state, glyph: Glyph.down, isTurned: isOpen),
                ),
              ],
            ),
          ),
        ),
        if (isOpen) ...[
          if (trouble != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(trouble, style: TextStyle(color: tones.gap)),
            ),
          for (final account in asset.accounts) _Owned(account, asset: asset),
          _AssetForms(asset, today: today, onDone: () => show(false)),
        ],
      ],
    );
  }

  /// Where the price is from, and how old it is.
  String get _priceText {
    final AssetShown(:price, :day, :origin, :source, :isOne, :isOld) = asset;
    if (price == null || day == null) return 'no price yet';
    final from = switch (origin) {
      PriceOrigin.entered => 'by you',
      PriceOrigin.statement => 'from a statement',
      PriceOrigin.trade => 'what was paid',
      PriceOrigin.fetched =>
        'from ${keyedSources.where((one) => one.id == source).firstOrNull?.name ?? source}',
      null => null,
    };
    return [
      if (!isOne) '${price.text} each',
      ?from,
      '${isOld ? 'only from' : 'on'} ${day.near(today)}',
    ].join(', ');
  }
}

/// Whose the account is that something is in. All that is in an account belongs to the same people, so
/// it says so if there is more.
class _Owned extends StatelessWidget {
  const _Owned(this.held, {required this.asset});
  final AssetAccount held;
  final AssetShown asset;

  @override
  Widget build(BuildContext context) {
    final AssetAccount(:account, :name, :hasMore) = held;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A home has an account of its own, with the same name.
          if (asset.accounts.length > 1 || hasMore || name != asset.name)
            Text(hasMore ? '$name, with all that is in it' : name, style: Type.label),
          OwnersLine(account),
        ],
      ),
    );
  }
}

/// What can be done about the price of something that is open: type it, or have it looked up.
class _AssetForms extends StatefulWidget {
  const _AssetForms(this.asset, {required this.today, required this.onDone});
  final AssetShown asset;
  final Day today;
  final VoidCallback onDone;

  @override
  State<_AssetForms> createState() => _AssetFormsState();
}

class _AssetFormsState extends State<_AssetForms> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _AssetForms(:asset, :today, :onDone) = widget;
    final updates = App.of(context).prices;
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PriceForm(asset, amount: _amount, today: today, onDone: onDone),
          if (asset.kind == AssetKind.property)
            if (updates.flats case final flats?)
              FlatForm(asset, flats: flats, onChosen: (amount) => _amount.text = amount),
          if (asset.kind.isTraded)
            for (final source in keyedSources)
              if (updates.hasKey(source.id)) FollowForm(asset, source: source),
        ],
      ),
    );
  }
}
