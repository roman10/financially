import 'package:material_ui/material_ui.dart';

import '../parts/steps.dart';
import '../screen.dart';
import 'changed_report.dart';
import 'report_bars.dart';

/// The three reports, each with the number that it is about.
class ReportTabs extends StatelessWidget {
  const ReportTabs(
    this.report, {
    required this.kind,
    required this.index,
    required this.onChanged,
    super.key,
  });
  final Report report;
  final ReportKind kind;

  /// Of the month that the numbers are about. Null is all of them.
  final int? index;
  final ValueChanged<ReportKind> onChanged;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Three have to fit beside each other, and what they say is in larger text below.
    maxScaleFactor: 1.4,
    child: Row(
      children: [
        for (final each in ReportKind.values)
          if (_tab(context, each) case final tab) isPhone(context) ? Expanded(child: tab) : tab,
      ],
    ),
  );

  String _number(BuildContext context, ReportKind of) {
    final amount = report.headline(of, index: index);
    if (isPhone(context)) {
      final isMore = of == ReportKind.cash && amount.sign > 0;
      return '${isMore ? '+' : ''}${shortAmount(amount)}';
    }
    if (report.isOfCash(of)) return '${amount.sign > 0 ? '+' : ''}${report.cash(amount)}';
    if (report.isCompany && report.isOfKept(of)) {
      return '${report.cash(amount.abs())} ${amount.isNegative ? 'loss' : 'profit'}';
    }
    final isKept = of == ReportKind.cash && amount.sign > 0;
    return '${report.cash(amount)}${isKept ? ' kept' : ''}';
  }

  Widget _tab(BuildContext context, ReportKind each) {
    final tones = context.tones, isChosen = each == kind;
    final side = isPhone(context) ? 6.0 : 10.0;
    return Pressable(
      onPressed: () => onChanged(each),
      isSelected: isChosen,
      label: '${report.titleOf(each)}, ${report.cash(report.headline(each, index: index))}',
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: isChosen ? tones.lead : Colors.transparent, width: 2),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, 6, isPhone(context) ? side : 34, 9),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 1,
              children: [
                Text(
                  report.titleOf(each),
                  style: Type.label.copyWith(
                    color: isChosen || state.isHovered ? tones.ink : tones.ink2,
                  ),
                ),
                Text(
                  _number(context, each),
                  style: type(isPhone(context) ? 15 : 18, weight: 620, height: 1.25),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the report says, in a sentence.
class ReportAnswer extends StatelessWidget {
  const ReportAnswer(this.said, {super.key});
  final Said said;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Semantics(
          header: true,
          child: Text(said.title, style: type(20, weight: 640, spacing: -0.01, height: 1.25)),
        ),
        if (said.text.isNotEmpty) Text(said.text, style: TextStyle(color: context.tones.ink2)),
      ],
    ),
  );
}

/// Something that stands out, which leads to it. Also the way back from there.
class FindingButton extends StatelessWidget {
  const FindingButton(this.text, {required this.onPressed, this.isBack = false, super.key});
  final String text;
  final VoidCallback onPressed;
  final bool isBack;

  @override
  Widget build(BuildContext context) => LinkChip(
    text,
    sign: isBack ? Glyph.back : Glyph.forward,
    isWide: isPhone(context) && !isBack,
    onPressed: onPressed,
  );
}

/// Earlier and later months, around the name of these. While a month is chosen, it is about that one.
class SpanSteps extends StatelessWidget {
  const SpanSteps(this.report, {required this.place, required this.child, super.key});
  final Report report;
  final ReportsPlace place;
  final Widget child;

  /// `May 2030`, or all months if none is chosen.
  static String nameOf(Report report, ReportsPlace place) =>
      report.months.contains(place.month) ? place.month!.full : report.spanned;

  @override
  Widget build(BuildContext context) {
    final places = App.of(context).places;
    final at = place.month == null ? -1 : report.months.indexOf(place.month!);
    VoidCallback? step({required bool isLater}) {
      final to = at >= 0
          ? place.beside(at, report, isLater: isLater)
          : (isLater ? report.canGoLater : report.canGoEarlier)
          ? place.over(place.span, report.back + (isLater ? -1 : 1))
          : null;
      return to == null ? null : () => places.replace(to);
    }

    return Steps(
      of: at < 0 ? '' : 'month',
      onEarlier: step(isLater: false),
      onLater: step(isLater: true),
      child: child,
    );
  }
}

/// Puts the year before beside the report, if the ledger goes back that far.
class YearBefore extends StatelessWidget {
  const YearBefore({required this.isOn, required this.onChanged, super.key});
  final bool isOn;

  /// Null if there is no year before.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, isChecked = isOn && onChanged != null;
    final box = Semantics(
      checked: isChecked,
      child: Pressable(
        onPressed: onChanged == null ? null : () => onChanged!(!isOn),
        label: 'Year before',
        radius: Sizes.rowRadius,
        builder: (context, state) => Opacity(
          opacity: state.isEnabled ? 1 : 0.45,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: isPhone(context) ? 12 : 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 7,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: isChecked ? tones.lead : null,
                    border: Border.all(color: isChecked ? tones.lead : tones.line2, width: 1.5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: SizedBox.square(
                    dimension: 16,
                    child: isChecked
                        ? GlyphIcon(Glyph.tick, size: 12, stroke: 2, color: tones.onLead)
                        : null,
                  ),
                ),
                Flexible(
                  child: Text(
                    'Year before',
                    style: Type.name.copyWith(color: state.isHovered ? tones.ink : tones.ink2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return onChanged != null
        ? box
        : Tooltip(message: 'There is nothing of the year before.', child: box);
  }
}

/// How whole the report is, in one line that opens to all there is to know about that.
class ReportTrust extends StatefulWidget {
  const ReportTrust(this.report, {required this.kind, required this.index, super.key});
  final Report report;
  final ReportKind kind;

  /// Of the month that it is about. Null is all of them.
  final int? index;

  @override
  State<ReportTrust> createState() => _ReportTrustState();
}

class _ReportTrustState extends State<ReportTrust> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final ReportTrust(:report, :kind, :index) = widget;
    final notes = report.notesOf(kind, index: index), tones = context.tones;
    if (notes.isEmpty) return const SizedBox.shrink();
    final brief = report.briefly(kind, index: index);
    final small = Type.small.copyWith(color: tones.ink2), isLarge = isPhone(context);
    if (notes.every((note) => note.about == NoteAbout.proven)) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: isLarge ? 12 : 3),
        child: Text(brief, style: small),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          onPressed: () => setState(() => _isOpen = !_isOpen),
          label: '$brief, ${_isOpen ? 'hide' : 'show'} more about this',
          radius: Sizes.rowRadius,
          builder: (context, state) => Padding(
            padding: EdgeInsets.symmetric(vertical: isLarge ? 13 : 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 7,
              children: [
                if (notes.any((note) => note.isMissing)) const MissingMark(),
                Flexible(
                  child: Text(
                    brief,
                    style: small.copyWith(color: state.isHovered ? tones.ink : null),
                  ),
                ),
                AnimatedRotation(
                  turns: _isOpen ? 0.5 : 0,
                  duration: motion(context, 160),
                  child: GlyphIcon(Glyph.down, size: 11, color: tones.ink3),
                ),
              ],
            ),
          ),
        ),
        if (_isOpen)
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: isLarge ? 14 : 6),
            child: _Notes(notes),
          ),
      ],
    );
  }
}

/// What is missing has the mark of a month without a file.
class _Notes extends StatelessWidget {
  const _Notes(this.notes);
  final List<ReportNote> notes;

  @override
  Widget build(BuildContext context) {
    final small = Type.small.copyWith(color: context.tones.ink2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        for (final note in notes)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 7,
            children: [
              if (note.isMissing)
                const Padding(padding: EdgeInsets.only(top: 4), child: MissingMark()),
              Flexible(
                child: switch (note.opens) {
                  final opens? => TextLink.fact(
                    note.text,
                    style: small,
                    onPressed: () => App.of(context).places.open(opens),
                  ),
                  null => Text(note.text, style: small),
                },
              ),
            ],
          ),
      ],
    );
  }
}

/// Beside a month that a file is missing for.
class MissingMark extends StatelessWidget {
  const MissingMark({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: DashedEdge(context.tones.ink3, stroke: 1.5, radius: 2.5),
    size: const Size.square(9),
  );
}
