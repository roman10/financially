import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../parts/key_sight.dart';
import '../screen.dart';
import 'suggested.dart';

const _extent = 34.0, _gap = 12.0;
const _around = EdgeInsets.fromLTRB(14, 4, 14, 14), _inside = EdgeInsets.symmetric(horizontal: 10);

/// The rows, under the month that they were in. The keyboard sees them as one thing, in which the
/// arrow keys choose, because Tab would take forever to get past them.
class TransactionListView extends StatefulWidget {
  const TransactionListView({
    required this.list,
    required this.chosen,
    required this.focusNode,
    required this.autofocus,
    required this.onChosen,
    required this.onAccepted,
    required this.onReturn,
    required this.onSlash,
    super.key,
  });
  final TransactionList list;

  /// The id of the one whose detail is shown. It can have left the list, for example because it is
  /// sorted now.
  final String? chosen;
  final FocusNode focusNode;
  final bool autofocus;
  final ValueChanged<TransactionRow> onChosen;

  /// It is what the app suggests. Says whether it was filed.
  final Future<bool> Function(TransactionRow) onAccepted;

  /// Return, and the key that searches on many screens.
  final VoidCallback onReturn, onSlash;

  @override
  State<TransactionListView> createState() => _TransactionListViewState();
}

class _TransactionListViewState extends State<TransactionListView>
    with Accepting<TransactionListView> {
  final _scroll = ScrollController();
  bool _hasFocus = false;

  /// Where the chosen row is, or was before it left.
  int _index = 0;
  bool _isThere = false;
  late double _amountWidth, _dayWidth;

  /// The months with the first of their rows, and how many headings are above each row with its own.
  List<(Month, int)> _months = const [];
  List<int> _headings = const [];

  /// Whether each row would only repeat the account that the filter is about.
  bool _isOneAccount = false;

  List<TransactionRow> get _rows => widget.list.rows;

  @override
  void initState() {
    super.initState();
    _group();
    _find();
    _afterFrame(() => _reveal(inTheMiddle: true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void didUpdateWidget(TransactionListView old) {
    super.didUpdateWidget(old);
    final isOther = widget.list.filter != old.list.filter;
    if (widget.list != old.list) {
      _group();
      _measure();
      forgetAccepted(_rows);
    }
    if (widget.list == old.list && widget.chosen == old.chosen) return;
    _find();
    _afterFrame(() {
      if (isOther && !_isThere) return _scroll.jumpTo(0);
      if (isOther || widget.chosen != old.chosen) _reveal(inTheMiddle: isOther);
    });
  }

  void _afterFrame(VoidCallback act) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) act();
  });

  void _group() {
    final months = <(Month, int)>[], headings = <int>[];
    for (final (i, row) in _rows.indexed) {
      if (i == 0 || _rows[i - 1].day.month != row.day.month) months.add((row.day.month, i));
      headings.add(months.length);
    }
    _months = months;
    _headings = headings;
    _isOneAccount =
        widget.list.filter.account != null &&
        {
              for (final row in _rows)
                if (!row.isTransfer) row.account,
            }.length <
            2;
  }

  void _find() {
    final index = _rows.indexWhere((row) => row.isAbout(widget.chosen));
    _isThere = index >= 0;
    if (_isThere) _index = index;
  }

  void _measure() {
    double widthOf(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    final today = App.of(context).today, rows = _rows;
    _amountWidth = widthOf(widget.list.widest, _strong).clamp(76, 170);
    // The first and the last say whether any is in another year.
    final hasYears =
        rows.isNotEmpty &&
        [rows.first, rows.last].any((row) => row.day.near(today) != row.day.short);
    _dayWidth = widthOf(hasYears ? '30 Nov 2030' : '30 Nov', Type.body) + 4;
  }

  /// Scrolls no further than it has to, or puts the row in the middle if it can't be seen yet.
  void _reveal({bool inTheMiddle = false}) {
    if (!_isThere) return;
    final position = _scroll.position;
    final top = _around.top + (_index + _headings[_index]) * _extent, bottom = top + _extent;
    // The heading of its month stays over the first row in sight.
    final first = position.pixels + _extent, last = position.pixels + position.viewportDimension;
    if (top >= first && bottom <= last) return;
    final to = inTheMiddle
        ? top - (position.viewportDimension - _extent) / 2
        : top < first
        ? top - _extent
        : bottom + _around.top - position.viewportDimension;
    _scroll.jumpTo(to.clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent || CommandKey.isAnotherPressed) return KeyEventResult.ignored;
    final isCommand = CommandKey.isPressed;
    final isReturn = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    if (isCommand && isReturn && event is KeyDownEvent && _isThere) {
      if (_rows[_index].suggestion == null) return KeyEventResult.ignored;
      _accept(_rows[_index], isTap: false);
      return KeyEventResult.handled;
    }
    if (!isCommand && event is KeyDownEvent) {
      if (event.character == '/') {
        widget.onSlash();
        return KeyEventResult.handled;
      }
      if (isReturn) {
        widget.onReturn();
        return KeyEventResult.handled;
      }
    }
    final last = _rows.length - 1;
    final page = _scroll.hasClients ? _scroll.position.viewportDimension ~/ _extent - 1 : 1;
    final to = switch (key) {
      LogicalKeyboardKey.arrowDown when isCommand => last,
      LogicalKeyboardKey.arrowUp when isCommand => 0,
      _ when isCommand => null,
      // Where a row has left, the next one is now.
      LogicalKeyboardKey.arrowDown => _isThere ? _index + 1 : _index,
      LogicalKeyboardKey.arrowUp => _index - 1,
      LogicalKeyboardKey.pageDown => _index + page,
      LogicalKeyboardKey.pageUp => _index - page,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    if (last >= 0) widget.onChosen(_rows[to.clamp(0, last)]);
    return KeyEventResult.handled;
  }

  void _accept(TransactionRow row, {required bool isTap}) {
    widget.focusNode.requestFocus();
    unawaited(accept(row, () => widget.onAccepted(row), isTap: isTap));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today, rows = _rows;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      includeSemantics: false,
      onKeyEvent: _onKey,
      onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = _Columns.within(
            box.maxWidth - _around.horizontal - _inside.horizontal,
            day: _dayWidth,
            amount: _amountWidth,
            showsAccount: !_isOneAccount,
          );
          Widget rowAt(int i) {
            final row = rows[i], isChosen = _isThere && i == _index;
            return _Row(
              row,
              columns: columns,
              day: row.day.near(today),
              // Once for each day is easier to read.
              showsDay: i == 0 || rows[i - 1].day != row.day,
              isChosen: isChosen,
              hasFocus: isChosen && _hasFocus,
              isAccepted: isAccepted(row),
              onChosen: () {
                if (isDoubleTapElsewhere) return;
                widget.focusNode.requestFocus();
                widget.onChosen(row);
              },
              onAccepted: () => _accept(row, isTap: true),
            );
          }

          return CustomScrollView(
            key: const PageStorageKey('transactions'),
            controller: _scroll,
            slivers: [
              SliverPadding(padding: EdgeInsets.only(top: _around.top)),
              for (final (at, (month, first)) in _months.indexed)
                SliverMainAxisGroup(
                  slivers: [
                    PinnedHeaderSliver(
                      child: _MonthHeading(month.near(today), widget.list.months[month] ?? ''),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.only(left: _around.left, right: _around.right),
                      sliver: SliverFixedExtentList.builder(
                        itemExtent: _extent,
                        itemCount: (_months.elementAtOrNull(at + 1)?.$2 ?? rows.length) - first,
                        addAutomaticKeepAlives: false,
                        itemBuilder: (context, i) => rowAt(first + i),
                      ),
                    ),
                  ],
                ),
              SliverPadding(padding: EdgeInsets.only(top: _around.bottom)),
            ],
          );
        },
      ),
    );
  }
}

/// The month of the rows below it, and what they come to. It stays in sight above them.
class _MonthHeading extends StatelessWidget {
  const _MonthHeading(this.name, this.sums);
  final String name, sums;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _extent,
    child: ColoredBox(
      color: context.tones.paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          _around.left + _inside.left,
          8,
          _around.right + _inside.right,
          4,
        ),
        child: MergeSemantics(
          child: Semantics(
            header: true,
            child: Row(
              spacing: _gap,
              children: [
                Text(name, style: Type.heading),
                Expanded(
                  child: Text(
                    sums,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: Type.small.copyWith(color: context.tones.ink2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// How wide each column is. The account is only in the detail if the window is narrow, or if it would
/// be the same in each row.
typedef _Widths = ({double day, double title, double purpose, double? account, double amount});

abstract final class _Columns {
  static _Widths within(
    double width, {
    required double day,
    required double amount,
    required bool showsAccount,
  }) {
    final hasAccount = showsAccount && width > 540;
    final rest = width - day - amount - _gap * (hasAccount ? 4 : 3);
    final part = rest / (hasAccount ? 3.6 : 2.5);
    return (
      day: day,
      title: part * (hasAccount ? 1.45 : 1.55),
      purpose: part * (hasAccount ? 0.75 : 0.95),
      account: hasAccount ? part * 1.4 : null,
      amount: amount,
    );
  }
}

final _strong = type(13, weight: 570);

class _Row extends StatefulWidget {
  const _Row(
    this.row, {
    required this.columns,
    required this.day,
    required this.showsDay,
    required this.isChosen,
    required this.hasFocus,
    required this.isAccepted,
    required this.onChosen,
    required this.onAccepted,
  });
  final TransactionRow row;
  final _Widths columns;
  final String day;
  final bool showsDay, isChosen, hasFocus;

  /// Whether the person took what is suggested, which the ledger may not know yet.
  final bool isAccepted;
  final VoidCallback onChosen, onAccepted;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final _Row(:row, :columns, :day, :showsDay, :isChosen, :hasFocus) = widget;
    final _Row(:isAccepted, :onChosen, :onAccepted) = widget;
    final TransactionRow(:title, :account, :amount, :cameIn, :suggestion) = row;
    final purpose = isAccepted ? suggestion!.name : row.purpose;
    final isUnsorted = row.isUnsorted && !isAccepted;
    final canAccept = suggestion != null && !isAccepted;
    final tones = context.tones;
    final plain = Type.body.copyWith(color: tones.ink2);
    Widget cell(double width, String text, TextStyle style, [TextAlign? align]) => SizedBox(
      width: width,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: style,
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      selected: isChosen,
      focusable: true,
      focused: hasFocus,
      label: [
        day,
        if (title.isNotEmpty) title,
        purpose,
        if (canAccept) 'suggested ${suggestion.name}',
        account,
        amount,
      ].join(', '),
      onTap: onChosen,
      customSemanticsActions: canAccept
          ? {CustomSemanticsAction(label: 'File under ${suggestion.name}'): onAccepted}
          : null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => onChosen(),
          child: CustomPaint(
            foregroundPainter: hasFocus && KeySight.isOn(context)
                ? FocusRing(tones.lead, Sizes.rowRadius - 3)
                : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isChosen
                    ? tones.chosen
                    : _isHovered
                    ? tones.sunk
                    : null,
                borderRadius: BorderRadius.circular(Sizes.rowRadius),
              ),
              child: Padding(
                padding: _inside,
                child: Row(
                  spacing: _gap,
                  children: [
                    cell(
                      columns.day,
                      showsDay || isChosen ? day : '',
                      Type.body.copyWith(color: tones.ink3),
                    ),
                    cell(columns.title, title.isEmpty ? 'No name' : title, _strong),
                    if (canAccept)
                      SizedBox(
                        width: columns.purpose,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onAccepted,
                            child: Suggested(suggestion.name, isReady: isChosen || _isHovered),
                          ),
                        ),
                      )
                    else
                      cell(
                        columns.purpose,
                        // The other account of a transfer has no column of its own then.
                        columns.account == null && row.isTransfer && account.isNotEmpty
                            ? account
                            : purpose,
                        isUnsorted ? Type.name.copyWith(color: tones.ink) : plain,
                      ),
                    if (columns.account case final width?) cell(width, account, plain),
                    cell(
                      columns.amount,
                      amount,
                      cameIn ? _strong.copyWith(color: tones.cameIn) : Type.body,
                      TextAlign.right,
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
