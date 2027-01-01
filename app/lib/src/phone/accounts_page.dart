import 'package:material_ui/material_ui.dart';

import '../accounts/accounts_sum.dart';
import '../parts/figure.dart';
import '../reports/report_head.dart' show MissingMark;
import '../screen.dart';
import 'phone_page.dart';
import 'sync_line.dart';
import 'whose_choice.dart';

/// Every account and what it is worth. Each opens a page of its own.
class AccountsPage extends StatelessWidget {
  const AccountsPage(this.place, {super.key});
  final AccountsPlace place;

  @override
  Widget build(BuildContext context) {
    final App(:places, :today) = App.of(context);
    final AccountsPlace(:whose, :month) = place;
    return PhonePage(
      title: 'Accounts',
      whose: whose,
      onWhose: (whose) => places.replace(AccountsPlace(whose: whose, month: month)),
      child: PullToSync(
        child: LedgerBuilder(
          query: OverviewQuery.ofAccounts(whose: whose, month: month, today: today),
          builder: (context, overview) {
            final groups = overview?.groups ?? const <AccountGroup>[];
            return ListView(
              key: const PageStorageKey('accounts'),
              physics: pullable,
              padding: EdgeInsets.fromLTRB(phoneEdge - 10, 8, phoneEdge - 10, pageEnd(context)),
              children: [
                const WhoseNames(
                  padding: EdgeInsets.fromLTRB(10, 0, 10, WhoseNames.gap),
                  without: 14,
                ),
                if (overview == null || groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('No accounts yet.'),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: _Sum(
                      overview,
                      onNewest: () => places.replace(AccountsPlace(whose: whose)),
                    ),
                  ),
                  _Accounts(overview),
                ],
                if (overview != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 24, 10, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextLink(
                          'Your bank files',
                          sign: Glyph.forward,
                          onPressed: () => places.open(const FilesPlace()),
                          isAlone: true,
                        ),
                        // The accounts of a business belong to it, and not to people.
                        LedgerBuilder(
                          query: const IsCompanyQuery(),
                          builder: (context, isCompany) => isCompany
                              ? const SizedBox.shrink()
                              : TextLink(
                                  'Say whose each account is',
                                  sign: Glyph.forward,
                                  onPressed: () => places.open(const OwnersPlace()),
                                  isAlone: true,
                                ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// What all accounts come to. How that changed is said above the list, where the accounts explain it.
class _Sum extends StatelessWidget {
  const _Sum(this.overview, {required this.onNewest});
  final Overview overview;
  final VoidCallback onNewest;

  @override
  Widget build(BuildContext context) {
    final Overview(:worth, :later, :month, :newest) = overview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Above the number as on the Overview, so that it is clear at once what and whose that is.
        Semantics(
          header: true,
          child: Text(
            worthOn(overview, App.of(context).today),
            style: Type.name.copyWith(color: context.tones.ink2),
          ),
        ),
        const SizedBox(height: 2),
        Figure(worth, isSmall: true),
        const SizedBox(height: 4),
        DayLine(null, later: later, month: month, newest: newest, onNewest: onNewest),
        OwnedAndOwed(overview),
      ],
    );
  }
}

/// The accounts in their groups, and over them how many need a look. That leads to only those.
class _Accounts extends StatefulWidget {
  const _Accounts(this.overview);
  final Overview overview;

  @override
  State<_Accounts> createState() => _AccountsState();
}

class _AccountsState extends State<_Accounts> {
  /// Whether the person asked for what needs a look. Only for now, so it isn't in the place.
  bool _isLooking = false;

  @override
  void didUpdateWidget(_Accounts old) {
    super.didUpdateWidget(old);
    // Nothing is left of it, because the last one was put right or this is about somebody else. The
    // next one that comes up shouldn't hide the other accounts by itself.
    if (!_Look(widget.overview).canShow) _isLooking = false;
  }

  @override
  Widget build(BuildContext context) {
    final overview = widget.overview, look = _Look(overview);
    // Without hiding any if all of them need a look.
    final isLess = _isLooking && look.isSome;
    final groups = [
      for (final group in overview.groups)
        if (isLess ? [...group.rows.where(_Look.isAt)] : group.rows case final rows
            when rows.isNotEmpty)
          (group, rows),
    ];
    final since = _since(
      context,
      isLess: isLess,
      hasChanges: groups.any((group) => group.$2.any((row) => _changeOf(row) != null)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (look.isNeeded)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 0),
            child: _LookCard(
              look,
              isLooking: _isLooking,
              onPressed: () => setState(() => _isLooking = !_isLooking),
            ),
          ),
        if (_isLooking)
          for (final (i, left) in look.apart.indexed)
            Padding(padding: EdgeInsets.fromLTRB(10, i == 0 ? 8 : 0, 10, 0), child: _Apart(left)),
        if (since != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 18, 10, 0),
            child: Text(
              since,
              textAlign: hasLargeText(context) ? null : TextAlign.right,
              style: Type.small.copyWith(color: context.tones.ink3),
            ),
          ),
        for (final (i, (group, rows)) in groups.indexed) ...[
          _Group(group, hasSum: !isLess, top: i == 0 && since != null ? 4 : 18),
          for (final row in rows) _Account(row, before: overview.month + -1),
        ],
      ],
    );
  }

  /// What the small figures below are, and what they come to. That is about all accounts, so it isn't
  /// there with only some. Null if nothing is known to have changed.
  String? _since(BuildContext context, {required bool isLess, required bool hasChanges}) {
    final Overview(:change, :month) = widget.overview;
    if (change == null || !hasChanges) return null;
    final since = 'Since ${(month + -1).near(App.of(context).today)}';
    if (isLess) return since;
    final sign = change.amount.sign;
    if (sign == 0) return '$since, the same in all';
    return '$since, ${sign > 0 ? 'up ${change.whole}' : 'down ${change.negated.whole}'} in all';
  }
}

/// Null if nothing changed, or if that isn't known.
Money? _changeOf(AccountRow row) => switch (row.change) {
  final change? when !change.amount.isZero => change,
  _ => null,
};

/// What needs a look among the accounts of whoever the page is about.
class _Look {
  _Look(Overview overview)
    : accounts = overview.withProblem,
      all = overview.groups.fold(0, (sum, group) => sum + group.rows.length),
      things = overview.leftOut.length,
      apart = [
        for (final left in overview.leftOut)
          if (!left.isInProblem) left,
      ];
  final int accounts, all;

  /// How many things aren't in the numbers, as on the overview.
  final int things;

  /// Those of them that no account says in red, such as a share without a price.
  final List<LeftOut> apart;

  static bool isAt(AccountRow row) => row.problem.isNotEmpty;

  bool get isNeeded => accounts > 0 || things > 0;

  /// Whether only some accounts need one, so that it helps to hide the others.
  bool get isSome => accounts > 0 && accounts < all;

  /// Whether there is more to show than what the list has anyway.
  bool get canShow => isSome || apart.isNotEmpty;
}

/// How many accounts need a look, and the way to only those and back to all.
class _LookCard extends StatelessWidget {
  const _LookCard(this.look, {required this.isLooking, required this.onPressed});
  final _Look look;
  final bool isLooking;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final _Look(:accounts, :all, :things, :isSome, :canShow) = look;
    final tones = context.tones;
    final left = '${counted(things, 'thing isn’t', 'things aren’t')} in these numbers';
    final isLess = isLooking && isSome;
    final says = isLess
        ? 'Showing $accounts of ${counted(all, 'account')}'
        : accounts > 0
        ? '${counted(accounts, 'account needs', 'accounts need')} a look'
        : left;
    final more = accounts > 0 && things > 0 ? left : null;
    final leads = switch ((isSome, isLooking)) {
      (true, false) => accounts == 1 ? 'Show it' : 'Show them',
      (true, true) => 'Show all',
      (false, false) => 'See which',
      (false, true) => 'Hide',
    };
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          says,
          style: Type.strong.copyWith(color: accounts > 0 && !isLess ? tones.gap : tones.ink),
        ),
        if (more != null) Text(more, style: Type.small.copyWith(color: tones.ink3)),
      ],
    );
    final lead = Text(leads, style: Type.strong.copyWith(color: tones.lead));
    final card = Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tones.sunk,
        border: Border.all(color: tones.line),
        borderRadius: BorderRadius.circular(Sizes.buttonRadius),
      ),
      // Below each other if they don't fit on a line.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [text, if (canShow) lead],
      ),
    );
    return canShow
        ? Pressable(
            onPressed: onPressed,
            label: '$says${more == null ? '' : ', $more'}. $leads',
            radius: Sizes.buttonRadius,
            builder: (context, _) => card,
          )
        : MergeSemantics(child: card);
  }
}

/// Something that isn't in the numbers and that no account in the list says. It leads to where that
/// shows.
class _Apart extends StatelessWidget {
  const _Apart(this.left);
  final LeftOut left;

  @override
  Widget build(BuildContext context) {
    final LeftOut(:text, :why, :opens) = left;
    return Row(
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
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.group, {required this.hasSum, required this.top});
  final AccountGroup group;

  /// The sum is of all accounts in the group, so it isn't there with only some of them.
  final bool hasSum;
  final double top;

  @override
  Widget build(BuildContext context) {
    final children = [
      Semantics(header: true, child: Text(group.name, style: Type.heading)),
      if (hasSum && group.rows.any((row) => row.worth != null))
        Text(group.worth.text, style: Type.heading),
    ];
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, top, 10, 4),
        child: hasLargeText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)
            : Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: children),
      ),
    );
  }
}

class _Account extends StatelessWidget {
  const _Account(this.row, {required this.before});
  final AccountRow row;

  /// The month that the change is since.
  final Month before;

  @override
  Widget build(BuildContext context) {
    final AccountRow(:name, :worth, :problem, :opens) = row;
    final change = _changeOf(row);
    final notes = [
      for (final text in [row.belongsTo, row.note])
        if (text.isNotEmpty) text,
    ];
    final note = notes.join(' · '), isLarge = hasLargeText(context);
    final tones = context.tones, quiet = Type.small.copyWith(color: tones.ink3);
    final title = Text(name, style: Type.name);
    final about = [
      if (problem.isNotEmpty) Text(capital(problem), style: quiet.copyWith(color: tones.gap)),
      // Whose it is has a line of its own once the texts take several.
      for (final text in isLarge ? notes : [if (note.isNotEmpty) note])
        Text(capital(text), style: quiet),
    ];
    final amounts = [
      Text(worth?.number ?? 'not counted', style: worth == null ? quiet : null),
      if (change != null) Text(change.signedNumber, style: quiet),
    ];
    return ListRow(
      onPressed: () => App.of(context).places.open(opens),
      padding: const EdgeInsets.all(10),
      label: [
        name,
        if (problem.isNotEmpty) problem,
        if (note.isNotEmpty) note,
        worth?.text ?? 'Not counted',
        if (change != null) '${change.signed} since ${before.name}',
      ].join(', '),
      child: ConstrainedBox(
        // With the room around it, enough for a finger.
        constraints: const BoxConstraints(minHeight: 24),
        // An amount beside a name would leave neither enough room, and break in the middle.
        child: isLarge
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, ...amounts, ...about],
              )
            : Row(
                spacing: 12,
                // The amount is on the line of the name, however much is below that.
                crossAxisAlignment: about.isEmpty
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, ...about],
                    ),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: amounts),
                ],
              ),
      ),
    );
  }
}
