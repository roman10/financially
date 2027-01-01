import 'dart:async';

import 'package:flutter/widgets.dart';

/// A table to walk through with the arrow keys. Tab goes into it and out of it, and not through
/// every cell.
class CellGrid extends StatefulWidget {
  const CellGrid({
    required this.rows,
    required this.builder,
    this.startRow = 0,
    this.onRow,
    this.isLastApart = true,
    super.key,
  });

  /// Whether each cell can be pressed, with as many in every row.
  final List<List<bool>> rows;

  /// The row that Tab leads to at first, and again when it changes.
  final int startRow;

  /// Told when the arrow keys lead to another row.
  final ValueChanged<int>? onRow;

  /// Whether the last column is for something else than those before it, such as a total. It can
  /// always be pressed then. The first column is always apart.
  final bool isLastApart;

  /// Gives a `Pressable` in the row and column the node it needs.
  final Widget Function(BuildContext context, FocusNode Function(int row, int column) focusOf)
  builder;

  @override
  State<CellGrid> createState() => _CellGridState();
}

typedef _Cell = (int row, int column);

class _CellGridState extends State<CellGrid> {
  final _nodes = <_Cell, FocusNode>{};

  /// The one that Tab leads to.
  late _Cell _current = _firstIn(widget.startRow);

  /// The column that up and down stay in, also after a row that has nothing there.
  int? _column;

  FocusNode _nodeAt(int row, int column) => _nodes.putIfAbsent((row, column), () {
    final node = FocusNode(skipTraversal: (row, column) != _current);
    node.addListener(() {
      // Afterwards, because the focus manager still goes through what changed, and what this changes
      // would be added to that.
      if (node.hasPrimaryFocus) {
        scheduleMicrotask(() {
          if (mounted) _goTo((row, column));
        });
      }
    });
    return node;
  });

  void _goTo(_Cell cell) {
    if (cell == _current) return;
    _nodes[_current]?.skipTraversal = true;
    _nodes[_current = cell]?.skipTraversal = false;
  }

  _Cell _firstIn(int row) {
    if (row < 0 || row >= widget.rows.length) return (0, 0);
    final column = widget.rows[row].indexOf(true);
    return (row, column < 0 ? 0 : column);
  }

  bool _isThere(int row, int column) =>
      row >= 0 &&
      row < widget.rows.length &&
      column >= 0 &&
      column < widget.rows[row].length &&
      widget.rows[row][column];

  @override
  void didUpdateWidget(CellGrid old) {
    super.didUpdateWidget(old);
    final start = widget.startRow;
    if (start != old.startRow && start >= 0 && start != _current.$1) _goTo(_firstIn(start));
    if (!_isThere(_current.$1, _current.$2)) _goTo(_firstIn(0));
  }

  void _move(TraversalDirection direction) {
    final isAcross = direction == TraversalDirection.left || direction == TraversalDirection.right;
    if (isAcross) _column = null;
    final next = switch (direction) {
      TraversalDirection.left => _beside(-1),
      TraversalDirection.right => _beside(1),
      TraversalDirection.up => _inRow(_current.$1 - 1),
      TraversalDirection.down => _inRow(_current.$1 + 1),
    };
    if (next == null) {
      // Out of the table, up or down.
      if (!isAcross) _nodes[_current]?.focusInDirection(direction);
      return;
    }
    if (next.$1 != _current.$1) widget.onRow?.call(next.$1);
    final node = _nodeAt(next.$1, next.$2)..requestFocus();
    if (node.context case final context?) {
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: policy);
      }
    }
  }

  _Cell? _beside(int step) {
    final (row, from) = _current;
    for (var column = from + step; column >= 0; column += step) {
      if (column >= widget.rows[row].length) return null;
      if (widget.rows[row][column]) return (row, column);
    }
    return null;
  }

  /// The cell in another row that is nearest to the column, but the first column is for itself, and so
  /// can be the last.
  _Cell? _inRow(int row) {
    if (row < 0 || row >= widget.rows.length) return null;
    final column = _column ??= _current.$2, last = widget.rows[row].length - 1;
    final isApart = widget.isLastApart, end = isApart ? last : last + 1;
    if (column == 0 || isApart && column == last) return (row, column);
    for (var off = 0; off < end; off++) {
      for (final near in [column - off, column + off]) {
        if (near > 0 && near < end && widget.rows[row][near]) return (row, near);
      }
    }
    return (row, 0);
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (intent) => _move(intent.direction),
      ),
    },
    child: widget.builder(context, _nodeAt),
  );
}
