import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What every question has: the question itself, what to know about it, and then the rest.
class QuestionPage extends StatelessWidget {
  const QuestionPage({
    required this.scroll,
    required this.question,
    required this.explanation,
    required this.children,
    this.slivers = const [],
    this.hasAmounts = false,
    super.key,
  });
  final ScrollController scroll;
  final String question, explanation;
  final List<Widget> children;

  /// More below, for what can be long.
  final List<Widget> slivers;

  /// Whether amounts help to answer it, so that an [AmountsLink] is below the explanation.
  final bool hasAmounts;

  /// An account and its number stay on one line.
  static String _together(String text) => text.replaceAll(' •••• ', '\u00a0••••\u00a0');

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final onPhone = isPhone(context), isLarge = hasLargeText(context);
      final edge = onPhone
          ? 20.0
          : constraints.maxWidth < 600
          ? 28.0
          : 44.0;
      return CustomScrollView(
        controller: scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(edge, onPhone ? 10 : 34, edge, slivers.isEmpty ? 90 : 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Text(
                        _together(question),
                        // It is large already, and an amount in it has to stay on one line.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
                        maxLines: isLarge ? null : 4,
                        overflow: isLarge ? null : TextOverflow.ellipsis,
                        style: Type.question,
                      ),
                    ),
                  ),
                  if (explanation.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 490),
                        child: Text(
                          _together(explanation),
                          style: type(14, color: context.tones.ink2),
                        ),
                      ),
                    ),
                  if (hasAmounts) const AmountsLink(padding: EdgeInsets.only(top: 9)),
                  ...children,
                ],
              ),
            ),
          ),
          for (final sliver in slivers)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              sliver: sliver,
            ),
          // The message at the bottom of the window covers the last of it otherwise.
          if (slivers.isNotEmpty) const SliverToBoxAdapter(child: SizedBox(height: 90)),
        ],
      );
    },
  );
}

/// Opens the line of a file that a row came from.
void openSeen(BuildContext context, SeenRow row) {
  final App(:ledger, :places) = App.of(context);
  unawaited(ledger.ask(WhereSeen(row.entryId)).then(places.open));
}

/// Where a row is from, with the row as the bank wrote it. It opens the file.
class SeenCard extends StatelessWidget {
  const SeenCard(
    this.row, {
    this.near,
    this.isMarked = true,
    this.isSide = false,
    this.action,
    super.key,
  });
  final SeenRow row;

  /// To say how many days it is away from another.
  final Day? near;

  /// Whether the amount is marked.
  final bool isMarked;

  /// Whether it is a side of a transfer, so that it says which way the money went.
  final bool isSide;

  /// Beside where it is from, such as a button that says it is this one.
  final Widget? action;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final today = App.of(context).today;
    final isLarge = hasLargeText(context);
    final ink2 = TextStyle(color: context.tones.ink2);
    final from = isSide && row.isAtBank
        ? MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.wentWhere, style: ink2),
                _Account(row),
              ],
            ),
          )
        : Text(
            row.isAtBank
                ? '${row.whoseAccount}, ${row.day.month.near(today)}'
                : 'Entered by you, ${row.whoseAccount}',
            maxLines: isLarge ? null : 2,
            overflow: isLarge ? null : TextOverflow.ellipsis,
            style: ink2,
          );
    final day = '${row.day.near(today)}${near == null ? '' : ', ${daysFrom(near!, row.day)}'}';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (action == null || isLarge) ...[
            from,
            ?action,
          ] else
            Row(
              spacing: 12,
              children: [
                Expanded(child: from),
                action!,
              ],
            ),
          Pressable(
            onPressed: () => openSeen(context, row),
            isLink: true,
            label:
                '${hideAmountsIn(row.text)}, ${row.size}, $day. '
                'Show ${row.isAtBank ? 'in the file' : 'it'}',
            builder: (context, state) => BankPaper(
              child: _Written(row, day: day, isMarked: isMarked, state: state),
            ),
          ),
        ],
      ),
    );
  }
}

/// The name of the account that a row is of, with its number marked if the other text has that.
class _Account extends StatelessWidget {
  const _Account(this.row);
  final SeenRow row;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final SeenRow(:account, :provenEnd) = row;
    final isLarge = hasLargeText(context);
    final from = account.length - provenEnd;
    return Text.rich(
      _marked(account, provenEnd == 0 ? null : (start: from, end: account.length)),
      maxLines: isLarge ? null : 2,
      overflow: isLarge ? null : TextOverflow.ellipsis,
      style: Type.strong,
    );
  }
}

/// [text] with the marker over a [part] of it.
TextSpan _marked(String text, ({int start, int end})? part) => part == null
    ? TextSpan(text: hideAmountsIn(text))
    : TextSpan(
        children: [
          TextSpan(text: hideAmountsIn(text.substring(0, part.start))),
          TextSpan(
            text: hideAmountsIn(text.substring(part.start, part.end)),
            style: const TextStyle(backgroundColor: Tones.mark, color: Tones.onMark),
          ),
          TextSpan(text: hideAmountsIn(text.substring(part.end))),
        ],
      );

/// What the bank wrote, with the day below it, and the amount beside it if there is room.
class _Written extends StatelessWidget {
  const _Written(this.row, {required this.day, required this.state, this.isMarked = true});
  final SeenRow row;

  /// Below the text. It can have the account too.
  final String day;
  final PressState state;
  final bool isMarked;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final isLarge = hasLargeText(context);
    final amount = Highlight(isOn: isMarked, child: Text(row.size.text));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                _marked(row.text, row.proof),
                maxLines: isLarge ? null : 3,
                overflow: isLarge ? null : TextOverflow.ellipsis,
                style: _linked(state),
              ),
              if (isLarge) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: amount),
              Text(day, style: Type.small.copyWith(color: Tones.onPage2)),
            ],
          ),
        ),
        if (!isLarge) amount,
        Padding(padding: const EdgeInsets.only(top: 4), child: _onPage(state)),
      ],
    );
  }
}

/// That a row leads to its file. The paper stays white in the dark, so its colours are its own.
Widget _onPage(PressState state) =>
    PressSign(Glyph.forward, color: state.isHovered ? Tones.onPage : Tones.onPage2);

TextStyle _linked(PressState state) =>
    TextStyle(decoration: state.isHovered ? TextDecoration.underline : null);

/// Rows that are alike, each with its account if they are of several: a few of them, until the person
/// wants to see all.
class SeenRows extends StatefulWidget {
  const SeenRows(this.asked, {super.key});
  final AskedFor asked;

  @override
  State<SeenRows> createState() => _SeenRowsState();
}

class _SeenRowsState extends State<SeenRows> {
  bool _isAll = false;
  static const _few = 4;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final AskedFor(:rows, :newest, :total) = widget.asked;
    final tones = context.tones, today = App.of(context).today;
    // One more line for a single row would only say that there is one.
    final shown = _isAll || rows.length <= _few + 1 ? rows : rows.take(_few);
    final months = MonthRange(rows.last.day.month, newest.day.month);
    // Without its year, a day of another one would look like one of this.
    final isOneYear = months.first.year == months.last.year;
    String dayOf(SeenRow row) => isOneYear ? row.day.short : row.day.full;
    final accounts = widget.asked.accounts.length, isOneAccount = accounts == 1;
    String? accountOf(SeenRow row) => isOneAccount ? null : row.whoseAccount;
    final where = isOneAccount ? newest.whoseAccount : counted(accounts, 'account');
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          DefaultTextStyle.merge(
            style: TextStyle(color: tones.ink2),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 14,
              children: [
                Text(
                  '$where, ${months.near(today)}',
                  maxLines: hasLargeText(context) ? null : 2,
                  overflow: hasLargeText(context) ? null : TextOverflow.ellipsis,
                ),
                Text('${widget.asked.isOut ? total.negated : total} together'),
              ],
            ),
          ),
          BankPaper(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              children: [
                // The builder is called later, see [AmountsHere.write].
                for (final (row, text, size) in [
                  for (final row in shown) (row, hideAmountsIn(row.text), row.size.text),
                ])
                  Pressable(
                    onPressed: () => openSeen(context, row),
                    isLink: true,
                    label:
                        '${[text, size, dayOf(row), ?accountOf(row)].join(', ')}. '
                        'Show in the file',
                    builder: (context, state) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: isPhone(context)
                          ? _Written(
                              row,
                              day: [dayOf(row), ?accountOf(row)].join(', '),
                              state: state,
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 12,
                              children: [
                                SizedBox(
                                  width: isOneYear ? 46 : 76,
                                  child: Text(
                                    dayOf(row),
                                    style: Type.small.copyWith(color: Tones.onPage2),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        text,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: _linked(state),
                                      ),
                                      if (accountOf(row) case final account?)
                                        Text(
                                          account,
                                          style: Type.small.copyWith(color: Tones.onPage2),
                                        ),
                                    ],
                                  ),
                                ),
                                Highlight(child: Text(size)),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: _onPage(state),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
          ),
          if (shown.length < rows.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                'Show all ${rows.length}',
                sign: Glyph.down,
                isAlone: true,
                onPressed: () => setState(() => _isAll = true),
              ),
            ),
        ],
      ),
    );
  }
}
