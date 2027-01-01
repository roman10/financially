import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The lines of a CSV, Excel or Beancount file, as they are there. A click on a line chooses it.
class LinesView extends StatefulWidget {
  const LinesView(
    this.source, {
    required this.rows,
    required this.chosen,
    required this.toLookAt,
    required this.isEnlarged,
    required this.onChoose,
    this.above,
    super.key,
  });

  /// A [TableSource] or a [TextSource].
  final FileSource source;
  final List<FileRow> rows;

  /// The first and the last line to mark in yellow.
  final (int, int)? chosen;

  /// Lines to outline, because nothing was read from them.
  final Set<int> toLookAt;

  /// Whether long texts are shown in full, so that not every column may be in sight.
  final bool isEnlarged;
  final void Function(int line) onChoose;

  /// Something that stays above each column while the lines scroll, such as what it holds. The
  /// columns are then as wide as what is in them, and wide enough for this.
  final Widget Function(int column, double width)? above;

  @override
  State<LinesView> createState() => _LinesViewState();
}

class _LinesViewState extends State<LinesView> {
  static const _lineHeight = 23.0, _gap = 14.0, _sheet = 14.0;

  /// Wide enough for what can stand above a column.
  static const _leastAbove = 112.0;
  // It starts where the chosen line is, and not where the last file was left.
  final _down = ScrollController(keepScrollOffset: false);
  final _across = ScrollController(keepScrollOffset: false);
  int? _hovered;

  /// By line, the first line of the row that it belongs to.
  late final Map<int, int> _rowAt = {
    for (final row in widget.rows)
      for (var line = row.line; line <= row.endLine; line++) line: row.line,
  };
  late final List<TableLine> _lines = switch (widget.source) {
    TableSource(:final lines) => lines,
    TextSource(:final lines) => [
      for (final (i, line) in lines.indexed) (line: i + 1, endLine: i + 1, cells: [line]),
    ],
    _ => const [],
  };
  late final int? _header = switch (widget.source) {
    TableSource(:final header) => header,
    _ => null,
  };
  late final Set<int> _numbers = switch (widget.source) {
    TableSource(:final numbers) => numbers,
    _ => const {},
  };
  bool get _isText => widget.source is TextSource;
  late final TextStyle _style = _isText ? Type.code : type(12, height: 1.35);
  late final _widths = _measure();

  /// Wide enough for the longest cell of each column, without and with its name. Letters differ in
  /// width, so the three longest cells are measured.
  ({List<double> cells, List<double> all}) _measure() {
    final longest = <List<String>>[], names = <String>[];
    for (final (:line, endLine: _, :cells) in _lines) {
      if (line < (_header ?? 0)) continue;
      if (line == _header) {
        names.addAll(cells);
        continue;
      }
      for (final (i, cell) in cells.indexed) {
        if (longest.length <= i) longest.add([]);
        final found = longest[i];
        if (found.length == 3 && found.last.length >= cell.length) continue;
        found
          ..add(cell)
          ..sort((a, b) => b.length.compareTo(a.length));
        if (found.length > 3) found.removeLast();
      }
    }
    final cells = [
      for (final cells in longest) [for (final cell in cells) _widthOf(cell)].fold(24.0, max),
    ];
    return (
      cells: cells,
      all: [
        for (final (i, width) in cells.indexed)
          i < names.length ? max(width, _widthOf(names[i])) : width,
      ],
    );
  }

  static double _sum(List<double> widths) =>
      widths.fold(2 * _sheet - _gap, (sum, width) => sum + width + _gap);

  /// Makes the names of columns and the longest texts shorter until everything fits, so that the
  /// amounts are in sight. If that would leave too little of the texts, some columns stay outside.
  List<double> _fitted(double room) {
    final (:cells, :all) = _widths;
    if (_sum(all) <= room) return all;
    List<double> upTo(double most) => [
      for (final (i, width) in cells.indexed) _numbers.contains(i) ? width : min(width, most),
    ];
    for (var most = 600.0; most >= 90; most -= 4) {
      if (upTo(most) case final widths when _sum(widths) <= room) return widths;
    }
    return upTo(200);
  }

  double _widthOf(String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text.length > 400 ? text.substring(0, 400) : text,
        // The header is the boldest.
        style: Type.base.merge(_style).merge(_isText ? null : type(12, weight: 600)),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width + 1;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void didUpdateWidget(LinesView old) {
    super.didUpdateWidget(old);
    if (old.chosen != widget.chosen) WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _down.dispose();
    _across.dispose();
    super.dispose();
  }

  void _show() {
    final chosen = widget.chosen;
    if (!mounted || chosen == null || !_down.hasClients) return;
    final at = _lines.indexWhere((line) => line.endLine >= chosen.$1);
    if (at < 0) return;
    final position = _down.position, view = position.viewportDimension;
    final top = _sheet + at * _lineHeight;
    // With some of what is around it.
    const room = _lineHeight * 2;
    if (top - room >= position.pixels && top + room <= position.pixels + view) return;
    final to = (top - view / 2).clamp(0.0, position.maxScrollExtent);
    _down.animateTo(to, duration: motion(context, 160), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final above = widget.above;
      final widths = above != null
          ? [for (final width in _widths.all) max(width, _leastAbove)]
          : widget.isEnlarged || _isText
          ? _widths.all
          : _fitted(box.maxWidth);
      final width = max(_sum(widths), box.maxWidth);
      final lines = ListView.builder(
        controller: _down,
        padding: const EdgeInsets.symmetric(vertical: _sheet),
        itemExtent: _lineHeight,
        itemCount: _lines.length,
        itemBuilder: (context, i) => _line(context, _lines[i], widths),
      );
      return BankPaper(
        padding: EdgeInsets.zero,
        child: Scrollbar(
          controller: _across,
          notificationPredicate: (scroll) => scroll.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: _across,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: above == null
                  ? lines
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(_sheet, 10, _sheet, 6),
                          child: Row(
                            spacing: _gap,
                            children: [
                              for (final (i, width) in widths.indexed)
                                SizedBox(width: width, child: above(i, width)),
                            ],
                          ),
                        ),
                        Expanded(child: lines),
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );

  Widget _line(BuildContext context, TableLine line, List<double> widths) {
    final row = _rowAt[line.line], header = _header ?? 0;
    final isMarked = switch (widget.chosen) {
      (final first, final last) => line.endLine >= first && line.line <= last,
      null => false,
    };
    final isToLookAt = widget.toLookAt.contains(line.line);
    final canChoose = row != null || isToLookAt;
    final style = _style.merge(
      line.line == header
          ? type(12, weight: 600, color: Tones.onPage)
          : TextStyle(
              color: isMarked
                  ? Tones.onMark
                  : line.line < header || !canChoose && !_isText
                  ? Tones.onPage2
                  : Tones.onPage,
            ),
    );
    final cells = line.cells;
    return Semantics(
      container: true,
      button: canChoose,
      selected: canChoose ? isMarked : null,
      label: [...cells.where((cell) => cell.isNotEmpty)].join(', '),
      excludeSemantics: true,
      onTap: canChoose ? () => widget.onChoose(row ?? line.line) : null,
      child: MouseRegion(
        onEnter: canChoose ? (_) => setState(() => _hovered = line.line) : null,
        onExit: canChoose
            ? (_) => setState(() => _hovered = _hovered == line.line ? null : _hovered)
            : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canChoose ? () => widget.onChoose(row ?? line.line) : null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isMarked
                  ? Tones.mark
                  : _hovered == line.line
                  ? Tones.hovered
                  : null,
              border: isToLookAt
                  ? Border.all(color: Tones.light.gap, width: 2)
                  : line.line == header
                  ? Border(bottom: BorderSide(color: Tones.light.line2))
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _sheet),
              child: Align(
                alignment: Alignment.centerLeft,
                child: line.line < header || _isText
                    ? Text(
                        // A line above the names is read as one, so its empty cells are no columns.
                        [
                          for (final cell in cells)
                            if (cell.isNotEmpty) cell,
                        ].join('   '),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      )
                    : Row(
                        spacing: _gap,
                        children: [
                          for (final (i, cell) in cells.indexed)
                            SizedBox(
                              width: widths[i],
                              child: Text(
                                cell,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textAlign: _numbers.contains(i) ? TextAlign.right : null,
                                style: style,
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
