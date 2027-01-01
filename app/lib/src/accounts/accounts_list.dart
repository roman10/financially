import 'package:material_ui/material_ui.dart';

import '../parts/cell_grid.dart';
import '../screen.dart';
import 'accounts_sum.dart';
import 'month_cell.dart';

/// Every account in its group, with a cell for each month that says how far it is proven. The arrow
/// keys go from one account to the next, and into its months.
class AccountsList extends StatelessWidget {
  const AccountsList(
    this.overview, {
    required this.chosen,
    required this.onChosen,
    required this.onNewest,
    super.key,
  });
  final Overview overview;

  /// The account that all is shown about. It can be one that has no row.
  final String chosen;
  final ValueChanged<String> onChosen;
  final VoidCallback onNewest;

  @override
  Widget build(BuildContext context) {
    final Overview(:groups, :months) = overview;
    final rows = [for (final group in groups) ...group.rows];
    final hasChosen = rows.any((row) => row.account == chosen);
    final hasCells = rows.any((row) => row.cells.isNotEmpty);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = _Columns.within(
          box.maxWidth - _edges.horizontal - _inside.horizontal,
          hasWhose: rows.any((row) => row.belongsTo.isNotEmpty),
          months: hasCells ? months.length : 0,
        );
        final hasMonths = columns.month != null;
        return PageScroll(
          key: const PageStorageKey('accounts'),
          padding: _edges,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: _inside,
                child: AccountsSum(overview, onNewest: onNewest),
              ),
              const SizedBox(height: 16),
              _Header(overview, columns: columns),
              CellGrid(
                rows: [
                  for (final AccountRow(:cells) in rows)
                    [
                      true,
                      if (hasMonths)
                        for (var i = 0; i < months.length; i++)
                          i < cells.length && cells[i].opens != null,
                    ],
                ],
                startRow: rows.indexWhere((row) => row.account == chosen),
                onRow: (at) => onChosen(rows[at].account),
                isLastApart: false,
                builder: (context, focusOf) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final group in groups) ...[
                      _GroupLine(group, columns: columns),
                      for (final row in group.rows)
                        _Row(
                          row,
                          key: ValueKey(row.account),
                          columns: columns,
                          months: months,
                          month: overview.month,
                          isChosen: row.account == chosen,
                          // The list has the keyboard even if the account isn't in it.
                          autofocus: hasChosen ? row.account == chosen : row == rows.first,
                          focusOf: (column) => focusOf(rows.indexOf(row), column),
                          onChosen: () => onChosen(row.account),
                        ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: _inside,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    const Rule(),
                    if (hasMonths) MonthKey(overview.cells),
                    _Notes(overview),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

const _edges = EdgeInsets.fromLTRB(16, 20, 16, 28), _inside = EdgeInsets.symmetric(horizontal: 12);
const _gap = 12.0;

/// How wide each column is besides that of the names, which have the rest. What has no column of its
/// own is below the name.
class _Columns {
  const _Columns({required this.whose, required this.month});
  final double? whose;

  /// Of one month.
  final double? month;

  static const change = 84.0, worth = 100.0, _whose = 104.0;

  /// Fits “OCBC securities •••• 4567”.
  static const _leastName = 186.0, _leastMonth = 14.0, _mostMonth = 30.0;

  factory _Columns.within(double width, {required bool hasWhose, required int months}) {
    var left = width - _leastName - change - worth - _gap * 2;
    final fitsWhose = hasWhose && left >= _whose + _gap;
    if (fitsWhose) left -= _whose + _gap;
    final month = months == 0 ? 0.0 : (left - _gap) / months;
    return _Columns(
      whose: fitsWhose ? _whose : null,
      month: month < _leastMonth ? null : month.clamp(_leastMonth, _mostMonth).floorToDouble(),
    );
  }
}

/// The columns, which every line has in the same places.
class _Line extends StatelessWidget {
  const _Line(
    this.columns, {
    required this.name,
    required this.change,
    required this.worth,
    this.whose,
    this.months,
  });
  final _Columns columns;
  final Widget name, change, worth;
  final Widget? whose, months;

  @override
  Widget build(BuildContext context) => Row(
    spacing: _gap,
    children: [
      Expanded(child: name),
      if (columns.whose case final width?) SizedBox(width: width, child: whose),
      if (columns.month case final width?) SizedBox(width: width * 12, child: months),
      SizedBox(width: _Columns.change, child: change),
      SizedBox(width: _Columns.worth, child: worth),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header(this.overview, {required this.columns});
  final Overview overview;
  final _Columns columns;

  @override
  Widget build(BuildContext context) {
    final Overview(:months, :month, :worth) = overview;
    final tones = context.tones, small = type(12, weight: 500, color: tones.ink3);
    final hasAll = (columns.month ?? 0) >= 26;
    Text right(String text, String label) =>
        Text(text, textAlign: TextAlign.right, semanticsLabel: label, style: small);
    return Padding(
      padding: _inside + const EdgeInsets.only(bottom: 5),
      child: _Line(
        columns,
        name: Text('Account', style: small),
        whose: Text(overview.whose is Everyone ? 'Whose' : 'Their part', style: small),
        // Each cell says its month itself.
        months: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (i, each) in months.indexed)
                if (hasAll || i == 0 || i == months.length - 1)
                  SizedBox(
                    width: hasAll ? columns.month : null,
                    child: Text(
                      each.short,
                      textAlign: TextAlign.center,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: each == month && hasAll
                          ? type(12, weight: 640, color: tones.ink)
                          : small,
                    ),
                  ),
            ],
          ),
        ),
        change: right(
          'Since ${(month + -1).short}',
          'How much more that is than in ${(month + -1).name}',
        ),
        worth: right(
          worth.parts.$1.replaceFirst('−', ''),
          'What they are worth in ${worth.currency}',
        ),
      ),
    );
  }
}

/// `+1,234.50`, or nothing if nothing changed.
Widget _changeOf(BuildContext context, Money? change) => change == null || change.amount.isZero
    ? const SizedBox.shrink()
    : _fit(Text(change.signedNumber, style: TextStyle(color: context.tones.ink2)));

/// At the right of its column, and smaller rather than cut off if it is more than that is made for.
Widget _fit(Text number) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: number);

class _GroupLine extends StatelessWidget {
  const _GroupLine(this.group, {required this.columns});
  final AccountGroup group;
  final _Columns columns;

  @override
  Widget build(BuildContext context) {
    final strong = type(13, weight: 620);
    return MergeSemantics(
      child: Padding(
        padding: _inside,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.tones.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: _Line(
              columns,
              name: Semantics(header: true, child: Text(group.name, style: strong)),
              change: _changeOf(context, group.change),
              worth: group.rows.any((row) => row.worth != null)
                  ? _fit(Text(group.worth.number, semanticsLabel: group.worth.text, style: strong))
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row(
    this.row, {
    required this.columns,
    required this.months,
    required this.month,
    required this.isChosen,
    required this.autofocus,
    required this.focusOf,
    required this.onChosen,
    super.key,
  });
  final AccountRow row;
  final _Columns columns;
  final List<Month> months;

  /// The one that the worth is from.
  final Month month;
  final bool isChosen, autofocus;
  final FocusNode Function(int column) focusOf;
  final VoidCallback onChosen;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    // Another screen can open one that is further down.
    if (widget.isChosen) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  void _reveal() {
    if (!mounted) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(context, alignmentPolicy: policy);
    }
  }

  void _choose() {
    // So that the arrow keys go on from here.
    widget.focusOf(0).requestFocus();
    widget.onChosen();
  }

  @override
  Widget build(BuildContext context) {
    final _Row(:row, :columns, :months, :isChosen, :focusOf) = widget;
    final tones = context.tones;
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      // All of it can be pressed. For the keyboard and VoiceOver that is the name.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _choose,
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
            child: _Line(
              columns,
              name: _name(context),
              whose: ExcludeSemantics(
                child: Text(
                  row.belongsTo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Type.small.copyWith(color: tones.ink2),
                ),
              ),
              months: Row(
                children: [
                  for (final (i, cell) in row.cells.indexed)
                    SizedBox(
                      width: columns.month,
                      child: MonthMark(
                        cell,
                        account: row.name,
                        month: months[i],
                        focusNode: focusOf(i + 1),
                      ),
                    ),
                ],
              ),
              change: ExcludeSemantics(child: _changeOf(context, row.change)),
              worth: ExcludeSemantics(
                child: _fit(
                  Text(
                    row.worth?.number ?? 'not counted',
                    style: row.worth == null ? TextStyle(color: tones.ink3) : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// With a few smaller words below it, and in red what is wrong.
  Widget _name(BuildContext context) {
    final _Row(:row, :columns, :isChosen, :focusOf) = widget;
    final tones = context.tones, small = Type.small.copyWith(color: tones.ink3);
    final note = [
      if (columns.whose == null) row.belongsTo,
      row.note,
    ].where((text) => text.isNotEmpty).join(' · ');
    return Pressable(
      onPressed: _choose,
      isSelected: isChosen,
      autofocus: widget.autofocus,
      focusNode: focusOf(0),
      label: [
        row.name,
        row.worth?.text ?? 'Not counted',
        row.problem,
        row.belongsTo,
        row.note,
        if (row.change case final change? when !change.amount.isZero)
          '${change.signed} since ${(widget.month + -1).name}',
      ].where((text) => text.isNotEmpty).join(', '),
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 32),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(row.name, maxLines: 3, overflow: TextOverflow.ellipsis, style: Type.name),
            if (row.problem.isNotEmpty)
              Text(capital(row.problem), style: small.copyWith(color: tones.gap)),
            if (note.isNotEmpty) Text(capital(note), style: small),
          ],
        ),
      ),
    );
  }
}

/// Which rates were used, and which accounts aren't shown.
class _Notes extends StatelessWidget {
  const _Notes(this.overview);
  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final Overview(:rates, :idle) = overview;
    final small = Type.small.copyWith(color: context.tones.ink3);
    if (rates.isEmpty && idle == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 10,
        runSpacing: 3,
        children: [
          if (rates.isNotEmpty) Text('Converted at', style: small),
          for (final RateUsed(:text, :day, :opens) in rates)
            TextLink.fact(
              '$text on $day',
              label: 'Rate: $text on $day',
              onPressed: () => App.of(context).places.open(opens),
              style: small,
            ),
          if (idle > 0)
            Text(
              '${counted(idle, 'account')} with nothing in ${idle == 1 ? 'it' : 'them'} all year '
              '${idle == 1 ? 'isn’t' : 'aren’t'} shown.',
              style: small,
            ),
        ],
      ),
    );
  }
}
