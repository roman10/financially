import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The same as the chart, for those who want the numbers. More than a year has a line for each year,
/// which opens to its months, so that decades still fit.
class WorthTable extends StatefulWidget {
  const WorthTable(this.overview, {required this.onChosen, super.key});
  final Overview overview;
  final ValueChanged<Month> onChosen;

  @override
  State<WorthTable> createState() => _WorthTableState();
}

class _WorthTableState extends State<WorthTable> {
  /// The years that the person opened or closed.
  final _isOpen = <int, bool>{};

  @override
  Widget build(BuildContext context) {
    final Overview(:line, :before, :month, :estimate) = widget.overview;
    final all = [?before, ...line], first = all.length - line.length;
    final byYear = <int, List<int>>{};
    for (var i = all.length - 1; i >= first; i--) {
      (byYear[all[i].month.year] ??= []).add(i);
    }
    bool isEstimate(int at) => estimate?.months.contains(all[at].month) ?? false;
    // Since the one before [from], or since [from] if the ledger starts there.
    Money? change(int from, int to) {
      final start = from > 0 ? from - 1 : from;
      if (start == to) return null;
      return Money(all[to].worth.amount - all[start].worth.amount, all[to].worth.currency);
    }

    Widget row(int i, {bool isInYear = false}) => _Row(
      // The year is above it already, or else short, so that a phone has room for the amounts.
      name: isInYear
          ? all[i].month.name
          : isPhone(context)
          ? '${all[i].month.short} ${all[i].month.year}'
          : all[i].month.full,
      said: all[i].month.full,
      isInYear: isInYear,
      worth: all[i].worth,
      change: change(i, i),
      isEstimate: isEstimate(i),
      isShown: all[i].month == month,
      onPressed: () {
        // The year that was open by itself stays so, or else the rows would move under the pointer.
        _isOpen.putIfAbsent(month.year, () => true);
        widget.onChosen(all[i].month);
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: _Columns.header(context, widget.overview.isCompany ? 'Net assets' : 'Net worth'),
        ),
        if (line.length <= 12)
          for (var i = all.length - 1; i >= first; i--) row(i)
        else
          for (final MapEntry(key: year, value: months) in byYear.entries) ...[
            _Row(
              name: '$year',
              said: '$year',
              isOpen: _isOpen[year] ?? year == month.year,
              worth: all[months.first].worth,
              change: change(months.last, months.first),
              isEstimate: isEstimate(months.first),
              onPressed: () =>
                  setState(() => _isOpen[year] = !(_isOpen[year] ?? year == month.year)),
            ),
            if (_isOpen[year] ?? year == month.year)
              for (final i in months) row(i, isInYear: true),
          ],
        const Rule(),
      ],
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns({required this.name, required this.change, required this.worth});
  final Widget name, change, worth;

  static Widget header(BuildContext context, String worth) {
    final style = Type.small.copyWith(color: context.tones.ink3);
    return _Columns(
      name: Text('Month', style: style),
      change: Text('Change', textAlign: TextAlign.right, style: style),
      worth: Text(worth, textAlign: TextAlign.right, style: style),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 6, vertical: isPhone(context) ? 11 : 5),
    child: Row(
      spacing: 8,
      children: [
        Expanded(flex: 10, child: name),
        Expanded(flex: 8, child: change),
        Expanded(flex: 10, child: worth),
      ],
    ),
  );
}

/// A month, or a year if [isOpen] says whether its months are below it.
class _Row extends StatelessWidget {
  const _Row({
    required this.name,
    required this.said,
    required this.worth,
    required this.change,
    required this.isEstimate,
    required this.onPressed,
    this.isOpen,
    this.isInYear = false,
    this.isShown = false,
  });
  final String name;

  /// The name for VoiceOver.
  final String said;
  final Money worth;
  final Money? change;
  final bool isEstimate, isInYear, isShown;
  final bool? isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, isYear = isOpen != null;
    final about = isEstimate ? 'about ' : '';
    final changed = switch (change) {
      null => null,
      Money(:final amount, :final whole) => amount.sign > 0 ? '+$whole' : whole,
    };
    return Pressable(
      onPressed: onPressed,
      autofocus: isShown,
      isSelected: isYear ? null : isShown,
      label: [
        '$said: $about${worth.text}',
        if (changed != null) 'change $changed',
        if (isOpen case final isOpen?) isOpen ? 'hide its months' : 'show its months',
      ].join(', '),
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: isShown
              ? tones.chosen
              : state.isHovered
              ? tones.sunk
              : null,
          border: Border(top: BorderSide(color: tones.line)),
        ),
        child: _Columns(
          name: Row(
            spacing: 5,
            children: [
              if (isOpen case final isOpen?)
                RotatedBox(
                  quarterTurns: isOpen ? 0 : 3,
                  child: GlyphIcon(Glyph.down, size: 14, color: tones.ink3),
                )
              else if (isInYear)
                const SizedBox(width: 14),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isYear || isShown ? Type.strong : Type.body,
                ),
              ),
            ],
          ),
          change: _Amount(changed ?? '', style: Type.body.copyWith(color: tones.ink2)),
          worth: _Amount(
            isEstimate ? 'about ${worth.whole}' : worth.text,
            style: (isYear || isShown ? Type.strong : Type.body).copyWith(
              color: isEstimate ? tones.ink2 : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// It gets smaller before a digit of it is left out.
class _Amount extends StatelessWidget {
  const _Amount(this.text, {required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerRight,
    child: Text(text, maxLines: 1, style: style),
  );
}
