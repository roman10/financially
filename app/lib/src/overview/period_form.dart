import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks for the first and the last month to look back on. The second one that is pressed closes it,
/// and it doesn't matter which of them is first. Escape closes it too.
class PeriodForm extends StatefulWidget {
  const PeriodForm({
    required this.oldest,
    required this.newest,
    required this.shown,
    required this.onChosen,
    required this.onCancel,
    super.key,
  });

  /// What there is to choose from.
  final Month oldest, newest;

  /// What the person chose the last time, if that is still shown.
  final Between? shown;
  final ValueChanged<Between> onChosen;
  final VoidCallback onCancel;

  @override
  State<PeriodForm> createState() => _PeriodFormState();
}

class _PeriodFormState extends State<PeriodForm> {
  late final _start = widget.shown?.last ?? widget.newest;
  late int _year = _start.year;

  /// On the same month of whichever year is shown, or the nearest that is there.
  final _focus = FocusNode(debugLabel: 'Month to look back on');

  /// The first one pressed, and the one under the pointer.
  Month? _one, _under;

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _press(Month month) {
    if (_one case final one? when one != month) return widget.onChosen(Between(one, month));
    // Pressed again, it is let go.
    setState(() => _one = _one == null ? month : null);
  }

  void _show(int year) {
    final had = FocusManager.instance.primaryFocus;
    setState(() => _year = year);
    // What had the keyboard can be something that isn't there in this year. The keyboard would leave
    // the form then, and Escape wouldn't close it any more.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (had == _focus || !(had?.canRequestFocus ?? false))) _focus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final PeriodForm(:oldest, :newest, :shown, :onChosen, :onCancel) = widget;
    final tones = context.tones;
    final marked = switch (_one) {
      final one? => Between(one, _under ?? one),
      null => shown,
    };
    bool isThere(Month month) => month.compareTo(oldest) >= 0 && month.compareTo(newest) <= 0;
    final months = [for (var month = 1; month <= 12; month++) Month(_year, month)];
    final there = months.where(isThere).toList();
    final same = months[_start - Month(_start.year, 1)];
    final focused = there.isEmpty || there.contains(same)
        ? same
        : same.compareTo(there.first) < 0
        ? there.first
        : there.last;
    final years = [for (var year = newest.year; year >= oldest.year; year--) year];
    final columns = isPhone(context) ? 4 : 6;
    return Actions(
      actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => onCancel())},
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: tones.paper,
          border: Border.all(color: tones.line2),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: isPhone(context) ? 2 : 6,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(switch (_one) {
                      null => 'Choose the first month',
                      final one => 'From ${one.full} to …',
                    }, style: Type.strong),
                  ),
                ),
                TextLink('Cancel', onPressed: onCancel),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Arrow(
                      label: 'The year before',
                      onPressed: _year > oldest.year ? () => _show(_year - 1) : null,
                    ),
                    Flexible(
                      child: ChoiceMenu<int>(
                        label: 'Year',
                        all: '${years.first}',
                        chosen: _year == years.first ? null : _year,
                        choices: [for (final year in years.skip(1)) (year, '$year')],
                        onChosen: (year) => _show(year ?? years.first),
                      ),
                    ),
                    _Arrow(
                      label: 'The year after',
                      isForward: true,
                      onPressed: _year < newest.year ? () => _show(_year + 1) : null,
                    ),
                  ],
                ),
                if (there.length > 1)
                  TextLink(
                    there.length == 12 ? 'All of $_year' : 'All there is of $_year',
                    onPressed: () => onChosen(Between(there.first, there.last)),
                  ),
              ],
            ),
            Column(
              children: [
                for (var row = 0; row < 12; row += columns)
                  Row(
                    children: [
                      for (final month in months.skip(row).take(columns))
                        Expanded(
                          child: _MonthButton(
                            month,
                            isEnd: month == marked?.first || month == marked?.last,
                            isWithin:
                                marked != null &&
                                month.compareTo(marked.first) >= 0 &&
                                month.compareTo(marked.last) <= 0,
                            focusNode: month == focused ? _focus : null,
                            onHover: (isOver) => setState(() => _under = isOver ? month : null),
                            onPressed: isThere(month) ? () => _press(month) : null,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.label, required this.onPressed, this.isForward = false});
  final String label;
  final VoidCallback? onPressed;
  final bool isForward;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    label: label,
    radius: Sizes.rowRadius,
    builder: (context, state) => Padding(
      padding: EdgeInsets.all(isPhone(context) ? 13 : 7),
      child: Transform.flip(
        flipX: isForward,
        child: GlyphIcon(
          Glyph.back,
          color: state.isEnabled ? context.tones.ink : context.tones.line2,
        ),
      ),
    ),
  );
}

class _MonthButton extends StatelessWidget {
  const _MonthButton(
    this.month, {
    required this.isEnd,
    required this.isWithin,
    required this.focusNode,
    required this.onHover,
    required this.onPressed,
  });
  final Month month;

  /// Whether it is the first or the last one, and whether it is one of them or between them.
  final bool isEnd, isWithin;
  final FocusNode? focusNode;
  final ValueChanged<bool> onHover;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return MouseRegion(
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: Pressable(
        onPressed: onPressed,
        label: month.full,
        isSelected: isWithin,
        focusNode: focusNode,
        radius: Sizes.rowRadius,
        builder: (context, state) => Container(
          margin: const EdgeInsets.all(1),
          constraints: BoxConstraints(minHeight: isPhone(context) ? 44 : 30),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: !state.isEnabled
                ? null
                : isEnd
                ? tones.lead
                : isWithin
                ? tones.chosen
                : state.isHovered
                ? tones.sunk
                : null,
            borderRadius: BorderRadius.circular(Sizes.rowRadius),
          ),
          child: Text(
            month.short,
            style: Type.name.copyWith(
              color: !state.isEnabled
                  ? tones.line2
                  : isEnd
                  ? tones.onLead
                  : tones.ink,
            ),
          ),
        ),
      ),
    );
  }
}
