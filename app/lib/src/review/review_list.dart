import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What there is to answer in a month, and below it what was matched without asking.
class ReviewList extends StatefulWidget {
  const ReviewList({
    required this.asked,
    required this.matched,
    required this.chosen,
    required this.onChosen,
    super.key,
  });
  final List<Asked> asked;
  final List<MatchedPair> matched;

  /// Counted through both lists.
  final int? chosen;
  final ValueChanged<int> onChosen;

  @override
  State<ReviewList> createState() => _ReviewListState();
}

class _ReviewListState extends State<ReviewList> {
  final _scroll = ScrollController();

  /// A line is a group's name, or a number in both lists.
  late List<Object> _lines;

  @override
  void initState() {
    super.initState();
    _setLines();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void didUpdateWidget(ReviewList old) {
    super.didUpdateWidget(old);
    _setLines();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _setLines() {
    final ReviewList(:asked, :matched) = widget;
    _lines = [
      if (asked.isNotEmpty) 'Needs you',
      for (var i = 0; i < asked.length; i++) i,
      if (matched.isNotEmpty) 'Matched for you',
      for (var i = 0; i < matched.length; i++) asked.length + i,
    ];
  }

  /// Every row is equally high, so that one far away can be found without making those between.
  double _heightOf(Object line) => switch (line) {
    String() when line != _lines.first => 44,
    String() => 32,
    _ => MediaQuery.textScalerOf(context).scale(37) + 20,
  };

  /// Scrolls no further than needed.
  void _reveal() {
    final at = widget.chosen == null ? -1 : _lines.indexOf(widget.chosen!);
    if (at < 0 || !mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    var top = _padding;
    for (final line in _lines.take(at)) {
      top += _heightOf(line);
    }
    final bottom = top + _heightOf(_lines[at]) + _padding;
    // With the name of the group, if it is the first.
    if (_lines[at - 1] is String) top -= _heightOf(_lines[at - 1]);
    if (top - _padding < position.pixels) {
      _scroll.jumpTo(top - _padding);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(bottom - position.viewportDimension);
    }
  }

  static const _padding = 10.0;

  @override
  Widget build(BuildContext context) => Focus(
    // The arrow keys go through the list from anywhere, so Tab doesn't stop at each.
    canRequestFocus: false,
    descendantsAreTraversable: false,
    child: Scrollbar(
      controller: _scroll,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: _padding),
          itemCount: _lines.length,
          itemExtentBuilder: (i, _) => i < _lines.length ? _heightOf(_lines[i]) : null,
          itemBuilder: (context, i) => switch (_lines[i]) {
            final int at => _row(context, at),
            final line => Align(alignment: Alignment.bottomLeft, child: GroupLabel('$line')),
          },
        ),
      ),
    ),
  );

  Widget _row(BuildContext context, int at) {
    final ReviewList(:asked, :matched, :chosen, :onChosen) = widget;
    final (String title, String subtitle) = at < asked.length
        ? (asked[at].title, asked[at].subtitle)
        : (matched[at - asked.length].title, matched[at - asked.length].subtitle);
    return ListRow(
      onPressed: () => onChosen(at),
      isSelected: at == chosen,
      label: '$title, $subtitle',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type(13, weight: 590)),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.tones.ink2),
          ),
        ],
      ),
    );
  }
}
