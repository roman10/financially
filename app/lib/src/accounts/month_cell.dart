import 'package:material_ui/material_ui.dart';

import '../parts/cell_grid.dart';
import '../screen.dart';

/// What each kind of cell is called, in the key and where one is alone.
const _names = {
  Known.addsUp: 'Adds up to the bank’s balance',
  Known.gap: 'Has a gap',
  Known.noBalance: 'No bank balance to check with',
  Known.noFile: 'No file yet',
};

/// One month of one account.
class MonthMark extends StatelessWidget {
  const MonthMark(
    this.cell, {
    required this.account,
    required this.month,
    required this.focusNode,
    super.key,
  });
  final MonthCell cell;
  final String account;
  final Month month;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final MonthCell(:known, :opens) = cell;
    if (opens == null) return const SizedBox.shrink();
    final name = _names[known]!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Tooltip(
        richMessage: TextSpan(
          text: '$name\n',
          style: type(12.5, weight: 600, color: context.tones.onInk),
          children: [TextSpan(text: '$account, ${month.full}', style: type(12.5))],
        ),
        excludeFromSemantics: true,
        child: Pressable(
          onPressed: () => App.of(context).places.open(opens),
          focusNode: focusNode,
          label: '$account, ${month.full}: $name',
          builder: (context, state) => SizedBox(
            height: isPhone(context) ? 44 : 24,
            child: Center(child: _Mark(known, isHovered: state.isHovered)),
          ),
        ),
      ),
    );
  }
}

/// The months of one account beside each other, below the first letters of their names.
class MonthStrip extends StatelessWidget {
  const MonthStrip(this.row, {required this.months, super.key});
  final AccountRow row;

  /// Those of its cells.
  final List<Month> months;

  @override
  Widget build(BuildContext context) => CellGrid(
    rows: [
      [for (final cell in row.cells) cell.opens != null],
    ],
    isLastApart: false,
    builder: (context, focusOf) => Row(
      children: [
        for (final (i, cell) in row.cells.indexed)
          Expanded(
            child: Column(
              children: [
                // Each cell says its month itself.
                ExcludeSemantics(
                  child: Text(
                    months[i].short.substring(0, 1),
                    // There is no room for larger ones on the smallest phone.
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
                    style: Type.small.copyWith(color: context.tones.ink3),
                  ),
                ),
                MonthMark(cell, account: row.name, month: months[i], focusNode: focusOf(0, i)),
              ],
            ),
          ),
      ],
    ),
  );
}

/// How many cells there are of each kind.
Map<Known, int> countOf(Iterable<MonthCell> cells) => {
  for (final known in Known.values) known: cells.where((cell) => cell.known == known).length,
};

/// What the cells mean, with how many there are.
class MonthKey extends StatelessWidget {
  const MonthKey(this.cells, {super.key});
  final Map<Known, int> cells;

  @override
  Widget build(BuildContext context) {
    final all = [
      for (final MapEntry(:key, :value) in cells.entries)
        if (key != Known.nothing) value,
    ].fold(0, (sum, count) => sum + count);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 18,
        runSpacing: 6,
        children: [
          for (final MapEntry(key: known, value: name) in _names.entries)
            if ((cells[known] ?? 0) > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  SizedBox(width: 20, child: _Mark(known)),
                  Flexible(
                    child: Text(
                      known == Known.addsUp ? '$name, ${cells[known]} of $all months' : name,
                      style: Type.small.copyWith(color: context.tones.ink2),
                    ),
                  ),
                ],
              ),
        ],
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.known, {this.isHovered = false});
  final Known known;
  final bool isHovered;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, corners = BorderRadius.circular(4);
    final mark = switch (known) {
      Known.addsUp => DecoratedBox(
        decoration: BoxDecoration(color: tones.quiet, borderRadius: corners),
      ),
      Known.gap => DecoratedBox(
        decoration: BoxDecoration(color: tones.gap, borderRadius: corners),
        child: Center(child: GlyphIcon(Glyph.gap, size: 12, stroke: 2.2, color: tones.paper)),
      ),
      Known.noBalance => DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: tones.line2, width: 1.5),
          borderRadius: corners,
        ),
        child: Center(child: GlyphIcon(Glyph.none, size: 12, stroke: 1.8, color: tones.ink3)),
      ),
      Known.noFile => CustomPaint(painter: DashedEdge(tones.ink3, stroke: 1.5, radius: 4)),
      Known.nothing => const SizedBox.shrink(),
    };
    return SizedBox(
      height: 14,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: isHovered
              ? Border.all(color: tones.ink, width: 2, strokeAlign: BorderSide.strokeAlignOutside)
              : null,
          borderRadius: corners,
        ),
        child: SizedBox.expand(child: mark),
      ),
    );
  }
}
