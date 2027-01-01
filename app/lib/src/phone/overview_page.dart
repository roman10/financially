import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../overview/month_steps.dart';
import '../overview/needs_list.dart';
import '../overview/net_worth.dart';
import '../overview/uncounted.dart';
import '../screen.dart';
import 'month_spending.dart';
import 'phone_imports.dart';
import 'phone_page.dart';
import 'sync_line.dart';
import 'text_room.dart';
import 'whose_choice.dart';

/// What the person has, how the month went and what needs them, and further down how it came to that.
class OverviewPage extends StatelessWidget {
  const OverviewPage(this.place, {super.key});
  final OverviewPlace place;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return PhonePage(
      title: 'Overview',
      whose: place.whose,
      onWhose: (whose) => App.of(context).places.replace(place.of(whose)),
      child: PullToSync(
        child: LedgerBuilder(
          query: OverviewQuery(
            month: place.month,
            period: place.period,
            whose: place.whose,
            today: today,
          ),
          builder: (context, overview) => ListView(
            key: const PageStorageKey('overview'),
            physics: pullable,
            padding: EdgeInsets.fromLTRB(phoneEdge, 8, phoneEdge, pageEnd(context)),
            children: [
              if (overview == null)
                const _Nothing()
              else
                // In one piece, so that what is open stays open while it is scrolled away.
                _parts(overview, today),
            ],
          ),
        ),
      ),
    );
  }

  Widget _parts(Overview overview, Day today) {
    final Overview(:month, :whose, :line) = overview;
    final spending = SpendingQuery(month: month, whose: whose, today: today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const WhoseNames(without: 0),
        if (overview.uncounted.isEmpty)
          _Worth(overview, today: today, isTable: place.isTable)
        else
          Uncounted(
            overview.uncounted,
            worthName: overview.isCompany ? 'what the company has' : 'your net worth',
          ),
        const SizedBox(height: 14),
        LedgerBuilder(
          query: spending,
          // Everything has to be matched for it, which takes a while in a long ledger. What is below
          // stays where it is then.
          waiting: MonthSums(null, month: month, whose: whose),
          builder: (context, spending) =>
              MonthSums(spending, month: spending.month, whose: spending.whose),
        ),
        const SizedBox(height: 22),
        NeedsList(today, whose: whose),
        if (line.length > 1 && overview.uncounted.isEmpty) ...[
          const SizedBox(height: 28),
          _OverTime(overview, today: today, isTable: place.isTable),
        ],
        LedgerBuilder(query: spending, builder: (context, spending) => WhereItWent(spending)),
      ],
    );
  }
}

/// For a ledger that has just begun: the two ways to put something into it.
class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: Text('Nothing is here yet', style: Type.question)),
      const SizedBox(height: 8),
      Text(
        'Add a file that you got from your bank: a statement or a list of transactions, as PDF, '
        'CSV or Excel. It is read on this phone, and nothing is uploaded.',
        style: TextStyle(color: context.tones.ink2),
      ),
      const SizedBox(height: 18),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          Button('Add a bank file', onPressed: () => unawaited(PhoneImports.of(context).choose())),
          Button(
            'Type what you paid',
            isQuiet: true,
            onPressed: () => App.of(context).places.open(const TransactionsPlace(isAdding: true)),
          ),
        ],
      ),
    ],
  );
}

/// The one number and whose it is, and how it changed since the month before.
class _Worth extends StatefulWidget {
  const _Worth(this.overview, {required this.today, required this.isTable});
  final Overview overview;
  final Day today;
  final bool isTable;

  @override
  State<_Worth> createState() => _WorthState();
}

class _WorthState extends State<_Worth> {
  /// Whether the person sees what isn't in the number.
  bool _isListing = false;

  @override
  Widget build(BuildContext context) {
    final _Worth(:overview, :today, :isTable) = widget;
    final Overview(:people, :change, :leftOut, :month, :newest) = overview;
    final muted = TextStyle(color: context.tones.ink3), isAll = overview.whose is Everyone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context),
        // The eye is in the top of the page.
        WorthFigure(overview),
        if (people.isNotEmpty && isAll) WorthByPerson(overview, isTable: isTable),
        if (change != null) ChangeLink(overview, today: today),
        if (leftOut.isNotEmpty)
          LeftOutLink(
            leftOut.length,
            isOpen: _isListing,
            onPressed: () => setState(() => _isListing = !_isListing),
          ),
        if (_isListing && leftOut.isNotEmpty) LeftOutList(leftOut),
        // For one person, it only says what isn't in the number either.
        if (people.isNotEmpty && !isAll) WorthByPerson(overview, isTable: isTable),
        // Otherwise it is at the line of all months.
        if (overview.isUntilFiles && overview.line.length < 2)
          Text(overview.untilFilesSaid(today), style: muted),
        if (month != newest)
          TextLink(
            'Back to ${newest.near(today)}',
            onPressed: () =>
                App.of(context).places.replace(overview.placeAt(newest, isTable: isTable)),
            isAlone: true,
          ),
      ],
    );
  }

  /// What the number is, and the months at the other end of the line, whatever the name is.
  Widget _title(BuildContext context) {
    final _Worth(:overview, :today, :isTable) = widget;
    final style = Type.name.copyWith(color: context.tones.ink2);
    final long = overview.titleOn(overview.day.longNear(today));
    final short = overview.titleOn(overview.day.near(today));
    // On two lines, a day stays in one piece.
    final whole = overview.titleOn(overview.day.longNear(today).replaceAll(' ', '\u00a0'));
    Widget said(String text) => Semantics(
      header: true,
      child: Text(text, style: style, semanticsLabel: long),
    );
    final steps = MonthSteps(overview, today: today, isTable: isTable);
    return LayoutBuilder(
      builder: (context, space) {
        final beside = space.maxWidth - 8 - MonthSteps.widthOf(context, overview.month, today);
        final onOneLine = [
          for (final text in [long, short])
            if (sizeOfText(context, text, style).width <= beside) text,
        ].firstOrNull;
        final line = sizeOfText(context, 'N', style).height;
        // Two lines are no higher than the steps.
        final isLong = sizeOfText(context, whole, style, maxWidth: beside).height > line * 2.5;
        return hasLargeText(context) || isLong
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  said(whole),
                  Align(alignment: Alignment.centerRight, child: steps),
                ],
              )
            : Row(
                spacing: 8,
                children: [
                  Expanded(child: said(onOneLine ?? whole)),
                  steps,
                ],
              );
      },
    );
  }
}

/// The line of all months, with what it says in words.
class _OverTime extends StatelessWidget {
  const _OverTime(this.overview, {required this.today, required this.isTable});
  final Overview overview;
  final Day today;
  final bool isTable;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('${overview.worthName} over time', style: Type.heading),
        ),
        if (overview.changeInPeriodSaid(today) case final said?)
          Text(said, style: TextStyle(color: tones.ink3)),
        WorthOverTime(overview, today: today, isTable: isTable),
        if (overview.isUntilFiles)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              overview.untilFilesSaid(today),
              style: Type.small.copyWith(color: tones.ink3),
            ),
          ),
      ],
    );
  }
}

extension on Overview {
  /// Why there is nothing after the newest month. The end stays together, so that no word is alone on
  /// a line.
  String untilFilesSaid(Day today) =>
      '${newest.near(today)} is the last month that most of\u00a0your\u00a0files\u00a0cover.';
}
