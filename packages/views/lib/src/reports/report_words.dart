import 'package:ledger/ledger.dart' show Decimal;

import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../shared/words.dart';
import 'report.dart';

/// The answer that a report gives, and what is behind it.
typedef Said = ({String title, String text});

/// Something worth knowing in a report. It leads to a month, or to one amount, which is the one that
/// [text] says.
class Finding {
  const Finding(this.text, {required this.month, this.line});
  final String text;

  /// Null for [line] in all months.
  final Month? month;

  /// Null for the whole month.
  final ReportLine? line;
}

/// One part of what changed the net worth, for each month and for all of them.
typedef ChangePart = ({
  String name,
  List<Decimal> amounts,
  Decimal total,
  List<Decimal>? before,
  Decimal? totalBefore,
});

/// What a report says in words. Amounts are in whole dollars here, as nobody reads cents in a
/// sentence.
extension ReportWords on Report {
  String cash(Decimal amount) => Money(amount.withScale(0), currency).whole;

  /// How much of [row] is only proposed, in the month at [index] or in all of them. Null if nothing
  /// is.
  String? proposedIn(ReportRow row, int? index) {
    if (!row.isProposed) return null;
    final amount = index == null
        ? row.proposed.fold(Decimal.zero, (sum, amount) => sum + amount)
        : row.proposed[index];
    return _isMoney(amount) ? '${cash(amount)} proposed' : null;
  }

  /// `Balance sheet` for a business, whose net worth is called its net assets.
  /// Its income is a profit and loss, with the costs in it too.
  String titleOf(ReportKind kind) => switch (kind) {
    ReportKind.income when isCompany => 'Profit and loss',
    ReportKind.assets when isCompany => 'Balance sheet',
    _ => kind.title,
  };
  String get worthName => isCompany ? 'Net assets' : 'Net worth';

  /// What came in and what went out are called this where they are summed up.
  String get cameInName => isCompany ? 'Income' : 'Came in';
  String get wentOutName => isCompany ? 'Costs' : 'Went out';

  /// What came in and didn't go out. It is below zero after a loss.
  String get keptName => isCompany ? 'Profit' : 'Kept';

  /// What [WorthChange.prices] is for. Most businesses only have money, in more than one currency.
  String get pricesName => !isCompany
      ? 'Prices'
      : hasUnits
      ? 'Rates and prices'
      : 'Exchange rates';

  /// What a sum of a business can't have, because no file says it.
  static const _onlyMoney = 'Only counts money received and paid, not unpaid invoices or bills';

  String get _you => switch (whose) {
    Everyone() => 'You',
    OnePerson(:final name) => name,
  };
  String get _have => whose is Everyone ? 'have' : 'has';

  /// `Dec 2029 – Nov 2030`, `2030 so far`, `2029`
  String get spanned {
    final MonthRange(:first, :last) = period;
    if (span == ReportSpan.year) {
      final name = this.year.nameOf(this.year.of(last));
      return isSoFar ? '$name so far' : name;
    }
    final year = last.year;
    if (first == last) return '${last.short} $year';
    final from = first.year;
    return '${first.short}${from == year ? '' : ' $from'} – ${last.short} $year';
  }

  /// `March`, or with its year if the report has two.
  String nameOf(Month month) => period.first.year == period.last.year ? month.name : month.full;

  /// The number of each report, for the month at [index] or for all of them.
  Decimal headline(ReportKind kind, {int? index}) {
    final change = index == null ? all : changes[index];
    return switch (kind) {
      _ when isOfCash(kind) => cashIn(index).change,
      _ when isOfKept(kind) => keptOf(change),
      ReportKind.cash => keptOf(change),
      ReportKind.income => change.cameIn,
      ReportKind.assets => change.to,
    };
  }

  /// How the cash of a business changed in the month at [index], or in all of them.
  CashChange cashIn(int? index) =>
      index == null ? CashChange.over(cashChanges!) : cashChanges![index];
  CashChange cashBefore(int? index) =>
      index == null ? CashChange.over(cashChangesBefore!) : cashChangesBefore![index];

  /// What the numbers in the chart are, if the number of the report doesn't say that.
  String? captionOf(ReportKind kind) => isOfCash(kind)
      ? 'Change in cash each month'
      : kind == ReportKind.assets
      ? 'Change since ${_dayBefore(period.first)}'
      : null;

  /// What there is to know about a report, for the month at [index] or for all of them.
  List<ReportNote> notesOf(ReportKind kind, {int? index}) => [
    for (final note in index == null ? notes : monthNotes[index])
      if (note.kinds.any((of) => _isAbout(kind, of))) note,
  ];

  /// Whether what matters for a household's report [of] a kind does for this one. The profit and loss of a
  /// business has all that came in and went out, and its cash depends on what accounts hold.
  bool _isAbout(ReportKind kind, ReportKind of) => !isCompany
      ? kind == of
      : switch (kind) {
          ReportKind.cash || ReportKind.assets => of == ReportKind.assets,
          ReportKind.income => of != ReportKind.assets,
        };

  /// All of [notesOf] in a few words: “S$9,681 is only proposed, and 2 accounts miss a file”. Empty if
  /// there are none.
  String briefly(ReportKind kind, {int? index}) {
    final notes = notesOf(kind, index: index);
    List<String> of(NoteAbout about) => {
      for (final note in notes)
        if (note.about == about) note.of,
    }.toList();
    final missing = of(NoteAbout.noFile), uncounted = of(NoteAbout.notCounted);
    final proposed = of(NoteAbout.proposed), waiting = of(NoteAbout.waiting);
    final said = [
      if (proposed.isNotEmpty)
        '${listed(proposed)} ${proposed.length == 1 ? 'is' : 'are'} only proposed'
      else if (waiting.isNotEmpty)
        '${listed(waiting)} ${waiting.length == 1 ? 'waits' : 'wait'} in Review',
      if (missing.length == 1)
        '${missing.single} misses a file'
      else if (missing.isNotEmpty)
        '${missing.length} accounts miss a file',
      if (of(NoteAbout.gap).isNotEmpty) 'not every balance adds up',
      if (uncounted.length == 1)
        '${uncounted.single} isn’t fully counted'
      else if (uncounted.isNotEmpty)
        '${uncounted.length} things aren’t fully counted',
    ];
    return capital(switch (said) {
      [] when of(NoteAbout.assumed).isNotEmpty => 'some early balances are assumed',
      [] => of(NoteAbout.proven).isEmpty ? '' : notes.last.text,
      [final one] => one,
      [final one, final other] => '$one, and $other',
      _ => listed(said),
    });
  }

  /// What a report says, about the month at [index] or about all of them. [isShort] is for a phone,
  /// where the number has to come first.
  Said say(ReportKind kind, {int? index, bool isCompared = false, bool isShort = false}) =>
      index == null
      ? _sayAll(kind, isCompared: isCompared && canCompare, isShort: isShort)
      : _sayMonth(kind, index, isCompared: isCompared && canCompare, isShort: isShort);

  Said _sayAll(ReportKind kind, {required bool isCompared, required bool isShort}) {
    final all = this.all, before = isCompared ? allBefore : null, kept = keptOf(all);
    switch (kind) {
      case _ when isOfCash(kind):
        return _sayCash(null, isCompared: before != null, isShort: isShort);
      case _ when isOfKept(kind):
        final isKept = !_isBelowZero(kept), part = _partOf(kept, all.cameIn);
        final ofWhat = part == null || !isKept || isCompany && _isMostlyUnsorted
            ? ''
            : '$part% of ${isCompany ? 'income' : 'what came in'}';
        return (
          title: isCompany
              ? isShort || ofWhat.isEmpty
                    ? _profit(kept)
                    : '${_profit(kept)}, $ofWhat'
              : !isKept
              ? '${cash(-kept)} more went out than came in'
              : isShort
              ? '${cash(kept)} kept'
              : ['$_you kept ${cash(kept)}', if (ofWhat.isNotEmpty) ofWhat].join(', '),
          text: _sentences([
            if (isShort) ofWhat,
            if (before == null)
              ..._cpf(all)
            else if (isKept && !_isBelowZero(keptOf(before)))
              _against(kept, keptOf(before))
            else
              _keptBefore(keptOf(before)),
            if (isCompany) ...[_unsettled(null), _onlyMoney],
          ]),
        );
      case ReportKind.income || ReportKind.cash:
        return (
          title: '${cash(all.cameIn)}${isShort ? '' : ' came in'}',
          text: _sentences([
            if (before != null)
              _against(all.cameIn, before.cameIn)
            else if (months.length > 1)
              'About ${cash(all.cameIn / Decimal.parse('${months.length}'))} a month',
            if (_isMoney(all.cpfIn)) 'Another ${cash(all.cpfIn)} went to CPF',
          ]),
        );
      case ReportKind.assets:
        final since = _against(all.to, all.from, than: 'on ${_dayBefore(period.first)}');
        return (
          title: isShort
              ? cash(all.to)
              : isCompany
              ? '${_worthOf(whose)} ${back > 0 ? 'were' : 'are'} ${cash(all.to)}, ${_uncapital(since)}'
              : '$_you ${back > 0 ? 'had' : _have} ${cash(all.to)}, ${_uncapital(since)}',
          text: isShort
              ? _sentences([since, if (isCompany) _onlyMoney])
              : _sentences([
                  _why(all),
                  if (before != null) 'The year before it changed by ${_signed(before.change)}',
                  if (isCompany) _onlyMoney,
                ]),
        );
    }
  }

  Said _sayMonth(ReportKind kind, int index, {required bool isCompared, required bool isShort}) {
    final month = months[index], change = changes[index], name = nameOf(month);
    final before = isCompared ? changesBefore![index] : null, kept = keptOf(change);
    switch (kind) {
      case _ when isOfCash(kind):
        return _sayCash(index, isCompared: before != null, isShort: isShort);
      case _ when isOfKept(kind):
        return (
          title: isCompany
              ? '${_profit(kept)} in $name'
              : _isBelowZero(kept)
              ? '$name cost ${cash(-kept)} more than came in'
              : isShort
              ? '${cash(kept)} kept in $name'
              : '$_you kept ${cash(kept)} in $name',
          text: _sentences([
            if (before != null) _keptBefore(keptOf(before)),
            if (isCompany) _unsettled(index),
          ]),
        );
      case ReportKind.income || ReportKind.cash:
        return (
          title:
              '${cash(change.cameIn)}${isShort ? '' : ' came in'} ${isShort ? 'in' : 'during'} $name',
          text: _sentences([
            if (before != null) _against(change.cameIn, before.cameIn),
            if (_isMoney(change.cpfIn)) '${cash(change.cpfIn)} went to CPF on top of that',
          ]),
        );
      case ReportKind.assets:
        return (
          title:
              '${isShort
                  ? ''
                  : isCompany
                  ? '${_worthOf(whose)} were '
                  : '$_you had '}${cash(change.to)} on ${month.last.full}',
          text: _sentences([_why(change)]),
        );
    }
  }

  /// How much more or less cash there is, and why.
  Said _sayCash(int? index, {required bool isCompared, required bool isShort}) {
    final now = cashIn(index), change = now.change;
    final during = index == null ? '' : ' in ${nameOf(months[index])}';
    final way = _isBelowZero(change) ? 'down' : 'up', by = cash(change.abs());
    String part(Decimal amount, String more, String less) =>
        '${cash(amount.abs())} ${_isBelowZero(amount) ? less : more}';
    final why = [
      if (_isMoney(now.byBusiness))
        part(now.byBusiness, 'from the business', 'used by the business'),
      if (_isMoney(now.byOwner)) part(now.byOwner, 'from the owner', 'to the owner'),
      if (_isMoney(now.byOthers)) part(now.byOthers, 'from everything else', 'to everything else'),
    ];
    final before = isCompared ? cashBefore(index).change : null;
    return (
      title: !_isMoney(change)
          ? 'Cash stayed at ${cash(now.to)}$during'
          : isShort
          ? 'Cash $way $by$during'
          : 'Cash went $way by $by$during, to ${cash(now.to)}',
      text: _sentences([
        listed(why),
        if (before != null)
          _isMoney(before)
              ? 'A year before, it went ${_isBelowZero(before) ? 'down' : 'up'} by ${cash(before.abs())}'
              : 'A year before, it stayed the same',
      ]),
    );
  }

  static String _worthOf(Whose whose) => worthNameOf(whose, isCompany: true);

  static Decimal _unsortedOf(List<ReportRow> rows, int? index) => rows
      .where((row) => row.isUnsorted)
      .fold(Decimal.zero, (sum, row) => sum + (index == null ? row.total : row.amounts[index]));

  /// Whether nobody has said yet what most of the income is. Some of it can be the owner's own money
  /// then, so a part of it says nothing.
  bool get _isMostlyUnsorted => _unsortedOf(cameIn, null) * Decimal.parse('2') > all.cameIn;

  /// Why a profit isn't the last word, in the month at [index] or in all of them. Empty if it is.
  String _unsettled(int? index) {
    final unsorted = [
      for (final (rows, name) in [(cameIn, 'income'), (wentOut, 'costs')])
        if (_unsortedOf(rows, index) case final sum when _isMoney(sum)) '${cash(sum)} of $name',
    ];
    if (unsorted.isEmpty) return '';
    return 'This can still change, because ${listed(unsorted)} '
        '${unsorted.length == 1 ? 'isn’t' : 'aren’t'} sorted yet';
  }

  /// `S$1,200 profit`, `S$300 loss`
  String _profit(Decimal kept) =>
      _isBelowZero(kept) ? '${cash(-kept)} loss' : '${cash(kept)} profit';

  List<String> _cpf(WorthChange change) => [
    if (_isMoney(change.cpfIn)) 'Another ${cash(change.cpfIn)} went to CPF',
    if (_isMoney(change.cpfOut)) '${cash(change.cpfOut)} was paid from CPF, and isn’t in this',
  ];

  /// What changed the net worth: “S$75,476 kept, S$54,120 added to CPF and S$3,000 from prices”
  String _why(WorthChange change) {
    final WorthChange(:cpf, :prices) = change;
    final kept = keptOf(change);
    final byOwner = change.others[OtherChange.owner] ?? Decimal.zero;
    final uncounted = change.others[OtherChange.notCounted] ?? Decimal.zero;
    final others = _otherOf(change) - byOwner - uncounted;
    final ofPrices = pricesName.toLowerCase();
    return listed([
      if (_isMoney(kept))
        isCompany
            ? _profit(kept)
            : _isBelowZero(kept)
            ? '${cash(-kept)} spent from savings'
            : '${cash(kept)} kept',
      if (_isMoney(cpf))
        _isBelowZero(cpf) ? '${cash(-cpf)} paid from CPF' : '${cash(cpf)} added to CPF',
      if (_isMoney(prices))
        _isBelowZero(prices)
            ? '${cash(-prices)} lost to $ofPrices'
            : '${cash(prices)} from $ofPrices',
      if (_isMoney(byOwner))
        _isBelowZero(byOwner)
            ? '${cash(-byOwner)} paid to the owner'
            : '${cash(byOwner)} put in by the owner',
      // It isn't lost: nobody knows how much is there.
      if (_isMoney(uncounted))
        _isBelowZero(uncounted)
            ? '${cash(-uncounted)} moved to accounts that aren’t counted'
            : '${cash(uncounted)} from accounts that aren’t counted',
      if (_isMoney(others))
        _isBelowZero(others)
            ? '${cash(-others)} lost to other changes'
            : '${cash(others)} from other changes',
    ]);
  }

  /// With what can't be explained, if it is more than rounding.
  static Decimal _otherOf(WorthChange change) =>
      change.isClosed ? change.other : change.other + change.rest;

  String _keptBefore(Decimal kept) => isCompany
      ? 'A year before, it was a ${_isBelowZero(kept) ? 'loss' : 'profit'} of ${cash(kept.abs())}'
      : _isBelowZero(kept)
      ? 'A year before, ${cash(-kept)} more went out than came in'
      : 'A year before, ${cash(kept)} was kept';

  String _against(Decimal now, Decimal before, {String than = 'a year before'}) {
    // Not of the rounded ones, so that it is what the table says.
    final more = (now - before).withScale(0);
    return more.isZero
        ? 'The same as $than'
        : '${cash(more.abs())} ${more.isNegative ? 'less' : 'more'} than $than';
  }

  String _signed(Decimal amount) => '${_isBelowZero(amount) ? '' : '+'}${cash(amount)}';

  static String _dayBefore(Month month) => (month + -1).last.full;
  static bool _isMoney(Decimal amount) => !amount.withScale(0).isZero;
  static bool _isBelowZero(Decimal amount) => amount.withScale(0).isNegative;
  static String _sentences(Iterable<String> all) => [
    for (final one in all)
      if (one.isNotEmpty) '${capital(one)}.',
  ].join(' ');
  static String _uncapital(String text) => text.startsWith('The ') ? 't${text.substring(1)}' : text;

  static int? _partOf(Decimal part, Decimal all) =>
      all.sign <= 0 ? null : int.parse('${(part * Decimal.parse('100') / all).withScale(0)}');

  /// A few things that stand out, the most important first.
  List<Finding> findings(ReportKind kind) => switch (kind) {
    _ when isOfCash(kind) => const [],
    _ when isOfKept(kind) => [..._aboutCash, if (isCompany) ?_unsortedIn(cameIn)],
    ReportKind.income || ReportKind.cash => [?_highest(cameIn), ?_unsortedIn(cameIn)],
    ReportKind.assets => _aboutAssets,
  };

  List<Finding> get _aboutCash {
    int? worst;
    for (final (i, change) in changes.indexed) {
      final kept = keptOf(change);
      if (kept.isNegative && (worst == null || kept < keptOf(changes[worst]))) worst = i;
    }
    return [
      if (worst != null)
        Finding(
          '${nameOf(months[worst])} ${isCompany ? 'made a loss' : 'cost more than came in'}'
          '${switch (_reasonFor(worst)) {
            null => '',
            final row => ', mostly for ${_inText(row.name)}',
          }}',
          month: months[worst],
        ),
      ?_highest(wentOut, without: worst),
      ?_unsortedIn(wentOut),
    ];
  }

  Finding? _unsortedIn(List<ReportRow> rows) {
    final row = rows.where((row) => row.isUnsorted).firstOrNull;
    if (row == null || !_isMoney(row.total)) return null;
    // A profit and loss has both.
    final what = !isCompany
        ? ''
        : row.line.kind == ReportLineKind.cameIn
        ? ' of income'
        : ' of costs';
    return Finding('${cash(row.total)}$what isn’t sorted yet', month: null, line: row.line);
  }

  /// “Eating out” in the middle of a sentence. A name with other capitals stays as it is.
  static String _inText(String name) =>
      name.substring(1) == name.substring(1).toLowerCase() ? name.toLowerCase() : name;

  /// The category that was furthest above usual in a month. Null if none was.
  ReportRow? _reasonFor(int index) {
    ReportRow? most;
    Decimal above(ReportRow row) => row.amounts[index] - (row.usual ?? Decimal.zero);
    for (final row in wentOut) {
      if (!row.high.contains(index)) continue;
      if (most == null || above(row) > above(most)) most = row;
    }
    return most;
  }

  Finding? _highest(List<ReportRow> rows, {int? without}) {
    (ReportRow, int, Decimal)? most;
    for (final row in rows) {
      for (final i in row.high) {
        if (i == without) continue;
        final by = row.amounts[i] - (row.usual ?? Decimal.zero);
        if (most == null || by > most.$3) most = (row, i, by);
      }
    }
    if (most == null) return null;
    final (row, i, _) = most;
    final usual = row.usual;
    return Finding(
      '${row.name} in ${nameOf(months[i])}: ${cash(row.amounts[i])}'
      '${usual == null ? '' : ', usually ${cash(usual)}'}',
      month: months[i],
      line: row.line,
    );
  }

  String get _whatTheyOwn => 'what ${whose is Everyone ? 'you own' : '$_you owns'}';

  List<Finding> get _aboutAssets {
    final last = months.last, owned = accounts.where((row) => !row.isOwed).toList();
    final all = owned.fold(Decimal.zero, (sum, row) => sum + row.amounts.last);
    ReportRow? largest;
    for (final row in owned) {
      if (largest == null || row.amounts.last > largest.amounts.last) largest = row;
    }
    var worst = 0;
    for (final (i, change) in changes.indexed) {
      if (change.prices < changes[worst].prices) worst = i;
    }
    return [
      if (_isBelowZero(changes[worst].prices))
        Finding(
          '$pricesName took ${cash(-changes[worst].prices)} in ${nameOf(months[worst])}',
          month: months[worst],
        ),
      if (largest != null && owned.length > 1)
        if (_partOf(largest.amounts.last, all) case final part?)
          Finding(
            '${largest.name} is $part% of ${isCompany ? 'all assets' : _whatTheyOwn}',
            month: last,
            line: largest.line,
          ),
      for (final row in accounts)
        if (row.name == 'Loans' && row.total.sign > 0 && _isMoney(row.total))
          Finding('${cash(row.total)} of the loans is paid off', month: last, line: row.line),
    ];
  }

  /// The sum behind [ReportKind.assets]: every part of how the net worth changed. Together they are
  /// that, but for the cents that [keptOf] leaves out.
  List<ChangePart> get parts {
    ChangePart part(String name, Decimal Function(WorthChange) of) => (
      name: name,
      amounts: changes.map(of).toList(),
      total: of(all),
      before: changesBefore?.map(of).toList(),
      totalBefore: allBefore == null ? null : of(allBefore!),
    );
    final candidates = [
      part(keptName, keptOf),
      part('CPF', (change) => change.cpf),
      part(pricesName, (change) => change.prices),
      for (final why in OtherChange.values)
        part(nameOfOther(why), (change) => change.others[why] ?? Decimal.zero),
      part('Not explained', (change) => change.isClosed ? Decimal.zero : change.rest),
    ];
    return [
      for (final one in candidates)
        if (one.name == keptName || [...one.amounts, ...?one.before].any(_isMoney)) one,
    ];
  }

  /// The cash flow of a business: every part of how its cash changed, in groups that say who it was
  /// from. Together they are the whole change.
  List<({String name, String sum, List<ChangePart> parts})> get cashParts {
    ChangePart part(String name, Decimal Function(CashChange) of) => cashPart(name, of);
    List<ChangePart> there(List<ChangePart> parts) => [
      for (final one in parts)
        if ([...one.amounts, ?one.totalBefore].any(_isMoney)) one,
    ];
    final owner = there([
      part('Put in by owner', (change) => change.putIn),
      part('Paid to owner', (change) => change.paidOut),
      part('Loan from owner', (change) => change.lent),
    ]);
    final others = there([
      part('Cards and other loans', (change) => change.borrowed),
      part('Investments and things', (change) => change.invested),
      part('Exchange rates', (change) => change.rates),
      for (final why in OtherChange.values)
        part(nameOfOther(why), (change) => change.others[why] ?? Decimal.zero),
      part('Not explained', (change) => change.isClosed ? Decimal.zero : change.rest),
    ]);
    return [
      (
        name: 'The business',
        sum: 'From the business',
        parts: [
          part('Income', (change) => change.cameIn),
          part('Costs', (change) => -change.wentOut),
        ],
      ),
      if (owner.isNotEmpty) (name: 'The owner', sum: 'From the owner', parts: owner),
      if (others.isNotEmpty) (name: 'Everything else', sum: 'From everything else', parts: others),
    ];
  }

  /// One number of each month's cash, and of all of them.
  ChangePart cashPart(String name, Decimal Function(CashChange) of) => (
    name: name,
    amounts: cashChanges!.map(of).toList(),
    total: of(cashIn(null)),
    before: cashChangesBefore?.map(of).toList(),
    totalBefore: cashChangesBefore == null ? null : of(cashBefore(null)),
  );

  /// What the lines of a group in [cashParts] come to.
  ChangePart cashSumOf(({String name, String sum, List<ChangePart> parts}) group) {
    Decimal sum(Iterable<Decimal> all) => all.fold(Decimal.zero, (sum, one) => sum + one);
    return (
      name: group.sum,
      amounts: [
        for (var i = 0; i < months.length; i++) sum(group.parts.map((part) => part.amounts[i])),
      ],
      total: sum(group.parts.map((part) => part.total)),
      before: null,
      totalBefore: canCompare ? sum(group.parts.map((part) => part.totalBefore!)) : null,
    );
  }

  static String nameOfOther(OtherChange why) => switch (why) {
    OtherChange.notCounted => 'Accounts not counted',
    OtherChange.openTrades => 'Trades not sorted yet',
    OtherChange.setBalance => 'Balances set by hand',
    OtherChange.owner => 'Owner’s money',
    OtherChange.betweenPeople => 'Between people',
  };

  /// What the chart of [ReportKind.assets] shows as one: all that isn't kept, the CPF or prices.
  Decimal otherIn(WorthChange change) => _otherOf(change);
}
