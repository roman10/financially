import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/filter_bar.dart' show ChangedFilter;
import '../transactions/suggested.dart' show Accepting;
import '../transactions/transaction_tile.dart';
import 'filter_sheet.dart';
import 'phone_page.dart';
import 'sync_line.dart';
import 'text_room.dart';
import 'whose_choice.dart';

/// Every transaction that fits the filter, under its month and the day it was on.
class TransactionsPage extends StatefulWidget {
  const TransactionsPage(this.place, {super.key});
  final TransactionsPlace place;

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  late final _search = TextEditingController(text: _filter.search);

  TransactionFilter get _filter => widget.place.filter;

  @override
  void didUpdateWidget(TransactionsPage old) {
    super.didUpdateWidget(old);
    if (_filter.search != _search.text) _search.text = _filter.search;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(TransactionFilter filter) =>
      App.of(context).places.replace(TransactionsPlace(filter: filter));

  /// From the sheet, which stays open. By then another page can have come below it.
  void _showBehind(TransactionFilter filter) {
    if (mounted && App.of(context).places.current == widget.place) _show(filter);
  }

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today, filter = _filter;
    final search = Input(
      label: 'Search',
      controller: _search,
      corrects: false,
      canClear: true,
      onChanged: (text) => _show(filter.withSearch(text)),
    );
    final button = FilterButton(filter, onChanged: _showBehind);
    return PhonePage(
      title: 'Transactions',
      // A main page has it in its top already.
      trailing: const AmountsEye(),
      whose: filter.whose,
      onWhose: (whose) => _show(filter.withWhose(whose)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const WhoseNames(
            padding: EdgeInsets.fromLTRB(phoneEdge, 8, phoneEdge, WhoseNames.gap),
            without: 4,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(phoneEdge, 0, phoneEdge, 8),
            child: hasLargeText(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [search, button],
                  )
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: search),
                        const SizedBox(width: 8),
                        button,
                      ],
                    ),
                  ),
          ),
          Expanded(
            child: PullToSync(
              child: LedgerBuilder(
                query: TransactionsQuery(filter, today: today),
                // The list waits for the number too, so that it isn't pushed down a moment later.
                builder: (context, list) => LedgerBuilder(
                  query: const ToReviewQuery(),
                  builder: (context, toReview) => _List(
                    list,
                    toReview: toReview.values.fold(0, (sum, count) => sum + count),
                    // They say what is chosen now, also before the list is about that.
                    chips: FilterChips(filter, onChanged: _show),
                    onShowAll: () => _show(filter.cleared),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _List extends StatefulWidget {
  const _List(this.list, {required this.toReview, required this.chips, required this.onShowAll});
  final TransactionList list;

  /// How many questions there are in all months, about everyone's money.
  final int toReview;

  /// What it is filtered by. It scrolls away, because several take a lot of room, and the button that
  /// stays says how many there are.
  final Widget chips;
  final VoidCallback onShowAll;

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> with Accepting<_List> {
  @override
  void didUpdateWidget(_List old) {
    super.didUpdateWidget(old);
    if (widget.list != old.list) forgetAccepted(widget.list.rows);
    // It is another list then, which starts at its top.
    if (widget.list.filter != old.list.filter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final scroll = PrimaryScrollController.maybeOf(context);
        if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final _List(:list, :toReview, :chips, :onShowAll) = widget;
    final TransactionList(:rows, :about, :filter) = list;
    final today = App.of(context).today;
    final search = filter.search.trim();
    // Whose money it is says the top of the page, and isn't something to take away.
    final isWhole = filter == TransactionFilter(whose: filter.whose);
    final suggested = rows.where((row) => row.suggestion != null).length;
    // Each month with the first of its rows.
    final months = [
      for (final (i, row) in rows.indexed)
        if (i == 0 || rows[i - 1].day.month != row.day.month) (row.day.month, i),
    ];
    Widget rowAt(int i, {required bool isFirst}) {
      final row = rows[i];
      final shown = TransactionTile(
        row,
        isAccepted: isAccepted(row),
        onAccepted: ({required isTap}) => take(row, isTap: isTap),
        onPressed: () => open(row),
        keepsTickRoom: suggested > 0,
      );
      return !isFirst && rows[i - 1].day == row.day
          ? shown
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [GroupLabel(row.day.near(today)), shown],
            );
    }

    return CustomScrollView(
      key: const PageStorageKey('transactions'),
      physics: pullable,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: chips),
        _SteadySliver(
          // Not with one person chosen either, because Review asks about everyone's money.
          child: toReview > 0 && filter.isEmpty
              ? _ToReview(toReview, suggested: suggested)
              : const SizedBox.shrink(),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: phoneEdge - 10),
          sliver: SliverList.list(
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 24, 10, 0),
                  child: Text(
                    search.isNotEmpty
                        ? switch (filter.whose) {
                            OnePerson(:final name) => 'No transactions of $name’s match “$search”',
                            Everyone() => 'No transactions match “$search”',
                          }
                        : switch (filter.whose) {
                            OnePerson(:final name) when isWhole => 'No transactions of $name’s',
                            OnePerson(:final name) => 'No transactions of $name’s here',
                            Everyone() => 'No transactions here',
                          },
                    textAlign: TextAlign.center,
                    style: Type.heading,
                  ),
                ),
              // The amounts are only their part, and no more than that needs saying.
              if (isWhole && about != null && rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                  child: Text(
                    '${about.title}, ${counted(rows.length, 'transaction')}',
                    style: TextStyle(color: context.tones.ink2),
                  ),
                ),
              if (!isWhole && about != null)
                _About(about, filter: filter, isVain: rows.isEmpty, onShowAll: onShowAll),
            ],
          ),
        ),
        for (final (at, (month, first)) in months.indexed)
          SliverMainAxisGroup(
            slivers: [
              PinnedHeaderSliver(child: _MonthHeading(month.near(today), list.months[month] ?? '')),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: phoneEdge - 10),
                sliver: SliverList.builder(
                  itemCount: (months.elementAtOrNull(at + 1)?.$2 ?? rows.length) - first,
                  itemBuilder: (context, i) => rowAt(first + i, isFirst: i == 0),
                ),
              ),
            ],
          ),
        SliverPadding(padding: EdgeInsets.only(top: pageEnd(context))),
      ],
    );
  }
}

/// How many questions there are, and the way to them. What is [suggested] can be accepted together,
/// also as part of one of those questions, so the two are never added up. Both are beside each other if
/// they fit, so that the list begins higher up.
class _ToReview extends StatelessWidget {
  const _ToReview(this.count, {required this.suggested});
  final int count, suggested;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, places = App.of(context).places;
    void accept() => places.open(const ReviewPlace.everywhere());
    void review() => places.open(const ReviewPlace());
    final questions = counted(count, 'question'), suggestions = '$suggested suggestions';
    final below = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One has its tick.
        if (suggested > 1) ...[
          _Way(
            '$suggested suggested categories',
            leads: 'Check and accept',
            label: '$suggested suggested categories. Check and accept',
            onPressed: accept,
          ),
          const Rule(),
        ],
        _Way('$questions to review', leads: 'Review', onPressed: review),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(phoneEdge, 4, phoneEdge, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tones.sunk,
          border: Border.all(color: tones.line),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: LayoutBuilder(
          builder: (context, space) {
            final first = _ShortWay.widthOf(context, suggestions);
            final left = space.maxWidth - 1 - first - _ShortWay.widthOf(context, questions);
            if (suggested < 2 || left < 0) return below;
            return IntrinsicHeight(
              child: Row(
                children: [
                  SizedBox(
                    // What is left is shared, however long the words are.
                    width: first + left / 2,
                    child: _ShortWay(
                      suggestions,
                      label: '$suggestions for categories. Check and accept',
                      onPressed: accept,
                    ),
                  ),
                  const Rule.upright(),
                  Expanded(
                    child: _ShortWay(questions, label: '$questions to review', onPressed: review),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One of two things to do that are beside each other.
class _ShortWay extends StatelessWidget {
  const _ShortWay(this.text, {required this.label, required this.onPressed});
  final String text;

  /// For VoiceOver, what it does. It starts with [text], because that is what somebody says to press it
  /// by voice.
  final String label;
  final VoidCallback onPressed;

  static const _edge = 9.0, _between = 4.0;

  static double widthOf(BuildContext context, String text) =>
      sizeOfText(context, text, Type.strong).width +
      _between +
      PressSign.widthOf(context) +
      2 * _edge;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    isLink: true,
    label: label,
    radius: Sizes.buttonRadius,
    builder: (context, _) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _edge, vertical: 10),
        child: Row(
          spacing: _between,
          children: [
            Expanded(child: Text(text, style: Type.strong)),
            const PressSign(Glyph.forward),
          ],
        ),
      ),
    ),
  );
}

/// What there is to do, and where it [leads]. That goes below it if both don't fit in one line.
class _Way extends StatelessWidget {
  const _Way(this.text, {required this.leads, required this.onPressed, this.label});
  final String text, leads;
  final VoidCallback onPressed;

  /// For VoiceOver, if [text] alone doesn't say what it does.
  final String? label;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    label: label ?? text,
    radius: Sizes.buttonRadius,
    builder: (context, _) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(text, style: Type.strong),
                Text(leads, style: Type.label.copyWith(color: context.tones.lead)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Something above a list that can come and go. Whoever has scrolled down still sees the same rows
/// then, because the list is scrolled by as much.
class _SteadySliver extends SliverToBoxAdapter {
  const _SteadySliver({super.child});

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) => _RenderSteadySliver();
}

class _RenderSteadySliver extends RenderSliverToBoxAdapter {
  /// Null before the first layout, when the list is where the person left it already.
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final extent = geometry!.scrollExtent, scrolled = constraints.scrollOffset;
    final by = max(extent - (_last ?? extent), -scrolled);
    _last = extent;
    if (by != 0 && scrolled > 0) geometry = SliverGeometry(scrollOffsetCorrection: by);
  }
}

/// The month of the rows below it, and what they come to. It stays in sight above them.
class _MonthHeading extends StatelessWidget {
  const _MonthHeading(this.name, this.sums);
  final String name, sums;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.tones.paper,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(phoneEdge, 8, phoneEdge, 4),
      child: MergeSemantics(
        child: Semantics(
          header: true,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(name, style: Type.heading),
              if (sums.isNotEmpty)
                Text(sums, style: Type.small.copyWith(color: context.tones.ink2)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What the filter shows, and the way back to everything.
class _About extends StatelessWidget {
  const _About(this.about, {required this.filter, required this.isVain, required this.onShowAll});
  final AboutFilter about;

  final TransactionFilter filter;
  final bool isVain;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final AboutFilter(:title, :text, :missing) = about;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Column(
        crossAxisAlignment: isVain ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          if (!isVain) ...[
            Semantics(header: true, child: Text(title, style: Type.heading)),
            Text(text, style: TextStyle(color: context.tones.ink2)),
            if (missing != null) Text(missing, style: TextStyle(color: context.tones.gap)),
          ],
          Wrap(
            spacing: 16,
            children: [
              if (filter.accountPlace case final place? when !isVain)
                TextLink(
                  'See the account',
                  sign: Glyph.forward,
                  onPressed: () => App.of(context).places.open(place),
                  isAlone: true,
                ),
              TextLink(
                switch (filter.whose) {
                  Everyone() => 'Show all transactions',
                  OnePerson(:final name) => 'Show all of $name’s transactions',
                },
                onPressed: onShowAll,
                isAlone: true,
                align: isVain ? TextAlign.center : TextAlign.start,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
