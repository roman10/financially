import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What came in and went out in the month, and what it cost by category, each against a usual month.
class SpendingList extends StatelessWidget {
  const SpendingList({required this.month, required this.whose, super.key});
  final Month month;
  final Whose whose;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: SpendingQuery(month: month, whose: whose, today: App.of(context).today),
    // Everything has to be matched for the rest, which takes a while in a long ledger.
    waiting: _heading(context, month, whose),
    builder: _shown,
  );

  static Widget _heading(BuildContext context, Month month, Whose whose, {bool isSoFar = false}) =>
      Semantics(
        header: true,
        child: Text(
          '${month.near(App.of(context).today)}${isSoFar ? ' so far' : ''}${switch (whose) {
            Everyone() => '',
            OnePerson(:final name) => ', $name’s part',
          }}',
          style: Type.heading,
        ),
      );

  static Widget _shown(BuildContext context, Spending spending) {
    final Spending(:whose, :month, :isSoFar, :rows, :unsorted, :opensUnsorted) = spending;
    final tones = context.tones;
    var most = 0.0;
    for (final SpendingRow(:amount, :usual) in rows) {
      most = max(most, max(_number(amount), usual == null ? 0 : _number(usual)));
    }
    final hasUsual = rows.any((row) => row.usual != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, month, whose, isSoFar: isSoFar),
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: SpendingSums(spending)),
        SpendingAbout(spending),
        for (final row in rows) _Row(row, most: most),
        if (!unsorted.amount.isZero)
          DecoratedBox(
            decoration: BoxDecoration(
              border: rows.isEmpty ? null : Border(top: BorderSide(color: tones.line)),
            ),
            child: _Line(
              name: 'Not sorted yet',
              amount: unsorted,
              label: 'Not sorted yet: ${unsorted.text}',
              opens: opensUnsorted,
            ),
          ),
        if (hasUsual && !_isLarge(context))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ExcludeSemantics(
              child: Wrap(
                spacing: 18,
                runSpacing: 6,
                children: [
                  _key(context, 'This month', height: 6, color: tones.lead, radius: 2),
                  _key(context, 'Usual month', height: 14, color: tones.band, radius: 3),
                ],
              ),
            ),
          ),
        if (spending.proposedSaid case final said?) _Proposed(said),
      ],
    );
  }

  /// Whether the text is so large that a name needs the room of its bar.
  static bool _isLarge(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) > 1.5;

  static Widget _key(
    BuildContext context,
    String name, {
    required double height,
    required Color color,
    required double radius,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 7,
    children: [
      _Bar(width: 18, height: height, color: color, radius: radius),
      Text(name, style: Type.small.copyWith(color: context.tones.ink2)),
    ],
  );
}

/// `1,235`, as the sentence above says which currency it is.
String _wholeNumber(Money money) {
  final (symbol, units, _) = Money(money.amount.withScale(0), money.currency).parts;
  return '${symbol.startsWith('−') ? '−' : ''}$units';
}

/// For the length of a bar.
double _number(Money money) => double.parse('${money.amount}');

/// What came in, what went out and what that leaves. Each leads to what it is made of.
class SpendingSums extends StatelessWidget {
  const SpendingSums(this.spending, {super.key});

  /// Null while it isn't known, which takes as much room.
  final Spending? spending;

  /// Fits `S$120,000` in [Type.title].
  static const _least = 88.0;

  @override
  Widget build(BuildContext context) {
    final spending = this.spending, kept = spending?.kept;
    final isLess = kept?.amount.isNegative ?? false, left = isLess ? kept?.negated : kept;
    final isCompany = spending?.isCompany ?? false;
    final sums = [
      _sum(context, 'Came in', spending?.cameIn, spending?.opensCameIn),
      _sum(context, 'Went out', spending?.wentOut, spending?.opens),
      _sum(
        context,
        isCompany ? (isLess ? 'Loss' : 'Profit') : (isLess ? 'More out than in' : 'Kept'),
        left,
        spending?.opensKept,
        said: left?.whole,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth / sums.length < MediaQuery.textScalerOf(context).scale(_least)
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sums)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final sum in sums) Expanded(child: sum)],
            ),
    );
  }

  /// With what VoiceOver says for the amount, if that isn't all of its cents.
  static Widget _sum(
    BuildContext context,
    String name,
    Money? money,
    Place? opens, {
    String? said,
  }) => Pressable(
    onPressed: opens == null ? null : () => App.of(context).places.open(opens),
    isLink: true,
    label: money == null ? name : '$name: ${said ?? money.text}',
    builder: (context, state) => Padding(
      padding: EdgeInsets.symmetric(vertical: isPhone(context) ? 4 : 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 4,
            children: [
              Flexible(
                child: Text(name, style: Type.small.copyWith(color: context.tones.ink2)),
              ),
              if (opens != null) PressSign.ofRow(context, state),
            ],
          ),
          Text(
            money?.whole ?? '',
            maxLines: 1,
            softWrap: false,
            style: Type.title.copyWith(
              decoration: state.isHovered ? TextDecoration.underline : null,
            ),
          ),
        ],
      ),
    ),
  );
}

/// What stands out, and what isn't in the sums.
class SpendingAbout extends StatelessWidget {
  const SpendingAbout(this.spending, {this.saysAbove = true, super.key});
  final Spending spending;

  /// Whether to say what is furthest above usual, which a list can say by itself.
  final bool saysAbove;

  @override
  Widget build(BuildContext context) {
    final Spending(
      :above,
      :paidFromCpf,
      :cameInWithoutRate,
      :withoutRate,
      :tradesApart,
      :rows,
      :unsorted,
    ) = spending;
    final muted = TextStyle(color: context.tones.ink2);
    Widget link(String text, Place opens) =>
        TextLink.fact(text, onPressed: () => App.of(context).places.open(opens), isAlone: true);
    String listOf(List<Money> all) => listed([for (final money in all) money.text]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 4,
        runSpacing: 1,
        children: [
          if (rows.isEmpty && unsorted.amount.isZero) Text('Nothing was spent.', style: muted),
          if (above case (final name, final by) when saysAbove)
            Text('$name is ${by.whole} above usual.', style: muted),
          if (!paidFromCpf.amount.isZero)
            Text('${paidFromCpf.whole} was paid from CPF, and isn’t in this.', style: muted),
          if (cameInWithoutRate.isNotEmpty)
            link(
              'Without ${listOf(cameInWithoutRate)} that came in, which no rate is known for.',
              spending.opensCameIn,
            ),
          if (withoutRate.isNotEmpty)
            link('Without ${listOf(withoutRate)}, which no rate is known for.', spending.opens),
          if (tradesApart > 0)
            link(
              'Without what ${counted(tradesApart, 'trade')} cost, which can’t be sorted yet.',
              spending.opensTrades,
            ),
        ],
      ),
    );
  }
}

extension SpendingWords on Spending {
  /// How much is only proposed. Null if nothing is.
  String? get proposedSaid => proposed.amount.isZero
      ? null
      : '${proposed.whole} is only proposed, the same as you filed before.';

  static const accept = 'Accept it in Review';
}

/// Says how much is only proposed, and leads to where it can be taken.
class _Proposed extends StatelessWidget {
  const _Proposed(this.said);
  final String said;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextLink(
      SpendingWords.accept,
      said: said,
      sign: Glyph.forward,
      style: Type.small,
      onPressed: () => App.of(context).places.open(const ReviewPlace.everywhere()),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.row, {required this.most});
  final SpendingRow row;

  /// What the longest bar stands for.
  final double most;

  @override
  Widget build(BuildContext context) {
    final SpendingRow(:name, :amount, :proposed, :usual, :opens) = row;
    final tones = context.tones;
    return Tooltip(
      message: [
        '$name: ${amount.text}',
        if (row.isProposed) '${proposed.whole} proposed',
        if (usual != null) 'Usual month ${usual.whole}',
      ].join('\n'),
      excludeFromSemantics: true,
      child: _Line(
        name: name,
        amount: amount,
        label: [
          '$name: ${amount.text}',
          if (row.isProposed) '${proposed.whole} proposed',
          if (usual != null) 'usual month ${usual.whole}',
        ].join(', '),
        opens: opens,
        bar: LayoutBuilder(
          builder: (context, constraints) {
            double widthOf(Money money) =>
                most == 0 ? 0 : max(0, _number(money)) / most * constraints.maxWidth;
            return SizedBox(
              height: 16,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (usual != null)
                    _Bar(width: widthOf(usual), height: 16, color: tones.band, radius: 4),
                  _Bar(width: widthOf(amount), height: 6, color: tones.lead, radius: 3),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A name, a bar if there is one, and an amount.
class _Line extends StatelessWidget {
  const _Line({
    required this.name,
    required this.amount,
    required this.label,
    required this.opens,
    this.bar,
  });
  final String name, label;
  final Money amount;
  final Place opens;
  final Widget? bar;

  @override
  Widget build(BuildContext context) {
    // Large text needs the room of the bar for the name, and more lines if that isn't enough.
    final isLarge = SpendingList._isLarge(context);
    final number = Text(
      _wholeNumber(amount),
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.right,
    );
    return Pressable(
      onPressed: () => App.of(context).places.open(opens),
      isLink: true,
      label: label,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                name,
                maxLines: isLarge ? null : 1,
                overflow: isLarge ? null : TextOverflow.ellipsis,
                style: Type.name.copyWith(
                  decoration: state.isHovered ? TextDecoration.underline : null,
                ),
              ),
            ),
            if (bar case final bar? when !isLarge) Expanded(flex: 3, child: bar),
            if (isLarge)
              number
            else
              // Room for the tens of millions that rupiah and yen come to.
              SizedBox(width: MediaQuery.textScalerOf(context).scale(72), child: number),
            PressSign.ofRow(context, state),
          ],
        ),
      ),
    );
  }
}

/// Straight at the left, where it starts.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.width,
    required this.height,
    required this.color,
    required this.radius,
  });
  final double width, height, radius;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.horizontal(right: Radius.circular(radius)),
      ),
    ),
  );
}
