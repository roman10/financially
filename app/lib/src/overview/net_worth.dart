import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../parts/figure.dart';
import '../phone/text_room.dart';
import '../reports/report_head.dart' show MissingMark;
import '../screen.dart';
import 'month_steps.dart' show OtherMonth;
import 'period_form.dart';
import 'period_switch.dart';
import 'worth_chart.dart';
import 'worth_table.dart';

/// The one number, how it changed, and its line over the months that the person looks back on. A phone
/// has the parts of it in another order.
class NetWorth extends StatefulWidget {
  const NetWorth(this.overview, {required this.today, required this.isTable, super.key});
  final Overview overview;
  final Day today;
  final bool isTable;

  /// Of all of it with the chart, if what is below the number fits in two lines.
  static double heightOf(Overview overview) =>
      73 +
      _aboutHeight +
      (overview.people.isEmpty ? 0 : 25) +
      50 +
      _chartHeight +
      (overview.estimate == null ? 0 : 23);
  static const _chartHeight = 152.0, _aboutHeight = 37.0;

  @override
  State<NetWorth> createState() => _NetWorthState();
}

class _NetWorthState extends State<NetWorth> {
  /// Whether the person sees what isn't in the number.
  bool _isListing = false;

  @override
  Widget build(BuildContext context) {
    final NetWorth(:overview, :today, :isTable) = widget;
    final Overview(:worth, :month, :newest, :line, :leftOut) = overview;
    final tones = context.tones, places = App.of(context).places;
    final muted = TextStyle(color: tones.ink3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Semantics(
              header: true,
              child: Text(
                overview.titleOn(overview.day.longNear(today)),
                style: Type.name.copyWith(color: tones.ink2),
              ),
            ),
            if (month != newest)
              TextLink(
                'Back to ${newest.near(today)}',
                onPressed: () => places.replace(overview.placeAt(newest, isTable: isTable)),
                isAlone: true,
              )
            else if (overview.isUntilFiles)
              Text('The last month that most of your files cover', style: muted),
          ],
        ),
        WorthFigure(overview),
        const SizedBox(height: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: NetWorth._aboutHeight),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              if (overview.change != null) ChangeLink(overview, today: today),
              if (overview.changeInPeriodSaid(today) case final said?) Text(said, style: muted),
              if (leftOut.isNotEmpty)
                LeftOutLink(
                  leftOut.length,
                  isOpen: _isListing,
                  onPressed: () => setState(() => _isListing = !_isListing),
                ),
            ],
          ),
        ),
        if (_isListing && leftOut.isNotEmpty) LeftOutList(leftOut),
        if (overview.people.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: WorthByPerson(overview, isTable: isTable),
          ),
        if (line.length > 1) WorthOverTime(overview, today: today, isTable: isTable),
      ],
    );
  }
}

extension NetWorthWords on Overview {
  /// `Mei’s net worth, 30 November`, with [day] as it is written there.
  String titleOn(String day) => '$worthName, $day';

  /// `Up S$37,789 since November 2029`. Null if that is nothing more than [ChangeLink] says.
  String? changeInPeriodSaid(Day today) {
    final all = changeInPeriod;
    if (all == null) return null;
    final (:since, :change, :isEstimate) = all;
    final isUp = change.amount.sign > 0;
    return change.amount.isZero
        ? 'The same as in ${since.near(today)}.'
        : '${isUp ? 'Up' : 'Down'} ${isEstimate ? 'about ' : ''}'
              '${isUp ? change.whole : change.negated.whole} since ${since.near(today)}';
  }
}

/// The number, which leads to how it came to that.
class WorthFigure extends StatelessWidget {
  const WorthFigure(this.overview, {super.key});
  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final Overview(:worth, :opensReport) = overview;
    return switch (opensReport) {
      null => Figure(worth),
      final opens => Pressable(
        onPressed: () => App.of(context).places.open(opens),
        isLink: true,
        label: '${overview.worthName}: ${Money.isHidden ? 'hidden' : worth.text}',
        builder: (context, state) => Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Flexible(child: Figure(worth, isUnderlined: state.isHovered)),
            PressSign.ofRow(context, state),
          ],
        ),
      ),
    };
  }
}

/// How the net worth changed since the month before. It leads to what happened in the month.
class ChangeLink extends StatelessWidget {
  const ChangeLink(this.overview, {required this.today, super.key});

  /// With a change.
  final Overview overview;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final Overview(:month, :whose) = overview;
    final change = overview.change!;
    final before = (month + -1).near(today), muted = TextStyle(color: context.tones.ink3);
    if (change.amount.isZero) return Text('The same as in $before.', style: muted);
    final isUp = change.amount.sign > 0;
    return LinkChip(
      '${isUp ? 'Up' : 'Down'} ${isUp ? change.whole : change.negated.whole} since $before',
      onPressed: () => App.of(context).places.open(
        TransactionsPlace(
          filter: TransactionFilter(period: month.only, whose: whose),
        ),
      ),
    );
  }
}

/// That something isn't in the number, so that nobody thinks it is. What it is only on demand, as
/// most of it is also among what needs the person.
class LeftOutLink extends StatelessWidget {
  const LeftOutLink(this.count, {required this.isOpen, required this.onPressed, super.key});
  final int count;

  /// Whether the [LeftOutList] is there.
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => LinkChip(
    '${counted(count, 'thing')} not counted',
    // It starts with what is seen, because that is what somebody says to press it by voice.
    label: '${counted(count, 'thing')} not counted. ${isOpen ? 'Hide' : 'See which'}',
    onPressed: onPressed,
    sign: Glyph.down,
    isTurned: isOpen,
  );
}

/// The net worth in each month that the person looks back on, as a line or a table, and which months
/// these are.
class WorthOverTime extends StatefulWidget {
  const WorthOverTime(this.overview, {required this.today, required this.isTable, super.key});

  /// With more than one month.
  final Overview overview;
  final Day today;
  final bool isTable;

  @override
  State<WorthOverTime> createState() => _WorthOverTimeState();
}

class _WorthOverTimeState extends State<WorthOverTime> {
  /// Whether the person is choosing the months.
  bool _isChoosing = false;

  @override
  Widget build(BuildContext context) {
    final WorthOverTime(:overview, :isTable) = widget;
    final Overview(:month, :newest, :line) = overview;
    final tones = context.tones, places = App.of(context).places;
    void replace({Month? month, Period? period, bool? isTable}) => places.replace(
      overview.placeAt(month ?? overview.month, period: period, isTable: isTable ?? widget.isTable),
    );

    void show(Month month) => replace(month: month);
    // It ends with its last month, whichever was shown before.
    void lookBack(Period period) {
      setState(() => _isChoosing = false);
      replace(month: newest, period: period);
    }

    final onPhone = isPhone(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: PeriodSwitch.isNeeded(overview)
                  ? WrapAlignment.spaceBetween
                  : WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                if (PeriodSwitch.isNeeded(overview))
                  PeriodSwitch(
                    overview,
                    onChanged: lookBack,
                    onChoose: () => setState(() => _isChoosing = !_isChoosing),
                  ),
                if (onPhone && PeriodSwitch.isNeeded(overview))
                  // One word, so that both fit beside each other.
                  TextLink(
                    isTable ? 'Chart' : 'Table',
                    label: isTable ? 'Show the chart' : 'Show the table',
                    isAlone: true,
                    align: TextAlign.end,
                    onPressed: () => replace(isTable: !isTable),
                  )
                else
                  Segmented(
                    options: const {false: 'Chart', true: 'Table'},
                    selected: isTable,
                    onChanged: (isTable) => replace(isTable: isTable),
                  ),
              ],
            ),
          ),
        ),
        if (_isChoosing)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PeriodForm(
              oldest: overview.oldest,
              newest: newest,
              shown: switch (overview.period) {
                final Between own => own,
                _ => null,
              },
              onChosen: lookBack,
              onCancel: () => setState(() => _isChoosing = false),
            ),
          ),
        if (isTable)
          WorthTable(overview, onChosen: show)
        else
          SizedBox(
            height: onPhone ? 184 : NetWorth._chartHeight,
            child: WorthChart(
              line,
              label: overview.worthName,
              shown: month,
              estimated: overview.estimate?.months ?? const {},
              onChosen: show,
            ),
          ),
        if (overview.estimate case final estimate?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_whyEstimated(estimate), style: Type.small.copyWith(color: tones.ink3)),
          ),
      ],
    );
  }

  /// Which months are an estimate, and what it takes to know them.
  String _whyEstimated(Estimate estimate) {
    final Estimate(:months, :accounts, :units, :until) = estimate;
    final Overview(:before, :line) = widget.overview;
    final isAll = months.length == until - (before ?? line.first).month;
    final missing = [
      if (accounts.isNotEmpty) 'older files of ${listedUpTo(3, accounts)}',
      if (units.isNotEmpty) 'older prices of ${listedUpTo(3, units)}',
    ];
    return [
      isAll ? 'Estimated before ${until.full}.' : 'Some months before ${until.full} are estimated.',
      if (missing.isNotEmpty) 'Missing: ${missing.join(', and ')}.',
    ].join(' ');
  }
}

/// Each thing that isn't in the number, with why. It leads to where that shows.
class LeftOutList extends StatelessWidget {
  const LeftOutList(this.all, {super.key});
  final List<LeftOut> all;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: isPhone(context) ? 0 : 3,
      children: [
        for (final LeftOut(:text, :why, :opens) in all)
          Row(
            spacing: 7,
            children: [
              const MissingMark(),
              Flexible(
                child: TextLink.fact(
                  '$text, $why',
                  label: 'Not counted: $text, $why',
                  onPressed: () => App.of(context).places.open(opens),
                  isAlone: true,
                ),
              ),
            ],
          ),
      ],
    ),
  );
}

/// What of the number is whose. On the page of one person, only what isn't on anybody's.
class WorthByPerson extends StatelessWidget {
  const WorthByPerson(this.overview, {required this.isTable, super.key});
  final Overview overview;
  final bool isTable;

  static const _spacing = 16.0, _between = 8.0, _beforeSign = 4.0;

  @override
  Widget build(BuildContext context) {
    final Overview(:whose, :people, :nobodys) = overview;
    final onPhone = isPhone(context), isAll = whose is Everyone;
    final all = Wrap(
      crossAxisAlignment: onPhone ? WrapCrossAlignment.center : WrapCrossAlignment.start,
      spacing: _spacing,
      runSpacing: 2,
      children: [
        if (isAll)
          for (final (:name, :worth) in people) _person(context, name, worth),
        if (nobodys case (:final accounts, :final worth)) _chip(context, accounts, worth),
      ],
    );
    return onPhone && isAll
        ? LayoutBuilder(builder: (context, space) => _columns(context, space.maxWidth) ?? all)
        : all;
  }

  /// What isn't on anybody's page yet, and the way to change that.
  Widget _chip(BuildContext context, int accounts, Money worth) {
    final isAll = overview.whose is Everyone;
    return LinkChip(
      isAll
          ? '${worth.whole} is nobody’s yet'
          : '${counted(accounts, 'account isn’t', 'accounts aren’t')} anybody’s yet, so not '
                'counted',
      label: isAll
          ? '${worth.whole} in ${counted(accounts, 'account')} is nobody’s yet. Say whose'
          : '${counted(accounts, 'account isn’t', 'accounts aren’t')} anybody’s yet, so not '
                'counted. Say whose',
      onPressed: () => _sayWhose(context),
    );
  }

  void _sayWhose(BuildContext context) => App.of(context).places.open(const OwnersPlace());

  /// Two beside each other on each line, so that the amounts can be compared. Each amount is below its
  /// name if somebody's doesn't fit beside it. What is nobody's is among them if it fits. Null if
  /// somebody needs more room than that.
  Widget? _columns(BuildContext context, double width) {
    final Overview(:people, :nobodys) = overview;
    final half = ((width - _between) / 2).floorToDouble();
    bool fits(String name, Money worth, {required bool isBelow, double sign = 0}) {
      final nameWidth = sizeOfText(context, isBelow ? name : '$name ', const TextStyle()).width;
      final amount = sizeOfText(context, worth.whole, Type.strong).width;
      return (isBelow ? max(nameWidth, amount) : nameWidth + amount) + sign <= half;
    }

    final isBelow = !people.every((it) => fits(it.name, it.worth, isBelow: false));
    if (isBelow && !people.every((it) => fits(it.name, it.worth, isBelow: true))) return null;
    final hasCell =
        nobodys != null &&
        fits(
          _nobodys,
          nobodys.worth,
          isBelow: isBelow,
          sign: _beforeSign + PressSign.widthOf(context),
        );
    final cells = [
      for (final (:name, :worth) in people) _person(context, name, worth, isBelow: isBelow),
      if (nobodys case (:final accounts, :final worth) when hasCell)
        Pressable(
          onPressed: () => _sayWhose(context),
          isLink: true,
          label: '$_nobodys: ${worth.text}, in ${counted(accounts, 'account')}. Say whose',
          builder: (context, state) => _cell(
            context,
            _nobodys,
            worth,
            nameColor: context.tones.ink2,
            isBelow: isBelow,
            sign: PressSign.ofRow(context, state),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i += 2)
          Row(
            spacing: _between,
            children: [
              for (final cell in cells.skip(i).take(2)) SizedBox(width: half, child: cell),
            ],
          ),
        if (nobodys case (:final accounts, :final worth) when !hasCell)
          _chip(context, accounts, worth),
      ],
    );
  }

  static const _nobodys = 'Nobody’s';

  Widget _person(BuildContext context, String name, Money worth, {bool isBelow = false}) =>
      Pressable(
        onPressed: () => App.of(context).places
            .replace(overview.placeAt(overview.month, isTable: isTable, whose: OnePerson(name))),
        isLink: true,
        label: '$name: ${worth.text}',
        builder: (context, state) => _cell(
          context,
          name,
          worth,
          nameColor: context.tones.lead,
          isUnderlined: state.isHovered,
          isBelow: isBelow,
        ),
      );

  Widget _cell(
    BuildContext context,
    String name,
    Money worth, {
    required Color nameColor,
    bool isUnderlined = false,
    bool isBelow = false,
    Widget? sign,
  }) {
    final text = Text.rich(
      TextSpan(
        text: isBelow ? '$name\n' : '$name ',
        style: TextStyle(
          color: nameColor,
          decoration: isUnderlined ? TextDecoration.underline : null,
        ),
        children: [
          TextSpan(
            text: worth.whole,
            style: Type.strong.copyWith(color: context.tones.ink),
          ),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: !isPhone(context)
            ? 0
            : isBelow
            ? 5
            : 11,
      ),
      child: sign == null
          ? text
          : Row(
              spacing: _beforeSign,
              children: [
                Flexible(child: text),
                sign,
              ],
            ),
    );
  }
}
