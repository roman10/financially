import 'package:agents/agents.dart' show AgentAccess;
import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show Prices, isOwned;

import '../ledger/now.dart';
import '../overview/overview.dart' show newestMonth, transactionsIn;
import '../reports/flows.dart';
import '../review/proposed.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/names.dart';
import '../shared/pays_for.dart';
import '../shared/whose.dart';
import '../shared/words.dart' as words;
import '../transactions/payee.dart';
import '../transactions/sides.dart';
import 'arguments.dart';
import 'connections.dart';
import 'other_names.dart';
import 'refused.dart';
import 'seen.dart';

/// The ledger as far as one agent can see it.
///
/// **Everything that agents get is worked out from this**, and not from the ledger itself. What is in
/// another account or before the first day isn't there for an agent: no name, no amount, no count, and
/// no other answer than for something that never was.
class Sight {
  Sight._(this.app, this.agent, this.today) : first = agent.firstDay(today);

  static final _known = Expando<Map<(String?, Day?, Day, bool, bool), Sight>>();

  /// The same one for as long as neither the ledger nor the agent changes.
  factory Sight.of(LedgerNow now, Agent agent, Day today) =>
      (_known[now] ??= {})[(
        (agent.accounts?.toList()?..sort())?.join('\n'),
        agent.firstDay(today),
        today,
        _seesSorted(agent),
        _seesAccounts(agent),
      )] ??= Sight._(
        now,
        agent,
        today,
      );

  /// As the app has it, for what only it needs to know.
  final LedgerNow app;

  /// The same with nothing in its names, its main currency and its prices that comes from what the agent
  /// can't see.
  late final LedgerNow now = isAll ? app : _OnlyWhatIsSeen(this);
  final Agent agent;
  final Day today;

  /// Null is all days.
  final Day? first;

  Ledger get ledger => app.ledger;
  Names get names => now.names;
  bool get isAll => agent.isUnlimited;
  bool get hasAllAccounts => agent.accounts == null;

  /// Whether it can see transactions that are filed already. Without that, they aren't there for it, and
  /// neither is what follows from them. Only totals have them in them, if it may see those.
  late final bool seesSorted = _seesSorted(agent);
  static bool _seesSorted(Agent agent) => agent.access.contains(AgentAccess.transactions);

  /// Whether it can see what all of the accounts are called, and not only those of what it finds.
  late final bool seesAccounts = _seesAccounts(agent);
  static bool _seesAccounts(Agent agent) => const {
    AgentAccess.totals,
    AgentAccess.transactions,
    AgentAccess.files,
    AgentAccess.entries,
  }.any(agent.access.contains);

  bool hasDay(Day day) => first == null || day.compareTo(first!) >= 0;
  bool hasAccount(String account) => agent.accounts?.contains(account) ?? true;

  late final Belongings belongings = hasAllAccounts
      ? app.of(const Everyone())
      : Belongings.inAccounts(agent.accounts!);
  late final Flows flows = hasAllAccounts
      ? Flows.of(app, const Everyone())
      : Flows.within(now, belongings);

  // ---- Transactions

  /// One side of what happened, if the agent can see it.
  bool _hasSide(Side side) =>
      hasDay(side.entry.day) && (hasAllAccounts || side.ownAccounts.any(hasAccount));

  /// Each side that it can see, the newest first, with what it is a side of.
  late final List<(Side, Seen)> sides = () {
    final seen = <Side, Seen>{};
    return [
      for (final side in Sides.of(app).all)
        if (_hasSide(side))
          (
            side,
            switch (side.partner) {
              final partner? when _hasSide(partner) =>
                seen[side] ??= seen[partner] = side.isFirst
                    ? Seen(this, side, partner)
                    : Seen(this, partner, side),
              _ => Seen(this, side, null),
            },
          ),
    ];
  }();

  /// Those of [sides] that it can find.
  late final List<(Side, Seen)> found = seesSorted
      ? sides
      : [
          for (final one in sides)
            if (one.$2.isUnsorted) one,
        ];

  /// The same as [sides] with both sides of a transfer as one.
  late final List<Seen> all = [
    for (final (side, seen) in sides)
      if (side == seen.side) seen,
  ];
  late final Map<String, Seen> _byId = {
    for (final seen in all)
      for (final side in seen.sides) side.entry.id!: seen,
  };

  /// Null if there is none that it can see. What a person typed and the bank shows is that row.
  Seen? operator [](String id) => switch (_byId[id] ?? _byId[Sides.of(app)[id]?.entry.id]) {
    final seen? when seesSorted || seen.isUnsorted => seen,
    _ => null,
  };

  // ---- Names

  /// The accounts that money can be in.
  late final Set<String> accounts = {
    for (final account in ownAccounts(ledger))
      if (hasAccount(account)) account,
    // Also those that were closed since.
    for (final seen in all)
      for (final put in seen.own) put.account,
  };

  /// Those of [accounts] whose names it can know.
  late final Set<String> namedAccounts = seesAccounts
      ? accounts
      : {
          for (final (_, seen) in found)
            for (final put in seen.own) put.account,
        };

  /// Those that everybody has, and those that something it can see is filed under. Another one would
  /// say what there is where it can't look.
  List<Category> get categories => names.categories;

  /// Those with that name, however it is written. Throws a [Refused] that is the same for one that it
  /// can't see and one that isn't there.
  Set<String> accountsNamed(String name) => _named(name, namedAccounts, 'account');
  Set<String> categoriesNamed(String name) =>
      _named(name, [for (final (:account, name: _) in categories) account], 'category');

  Set<String> _named(String name, Iterable<String> among, String thing) {
    final wanted = name.toLowerCase();
    final found = {
      for (final account in among)
        if (plain(names.of(account)).toLowerCase() == wanted) account,
    };
    if (found.isNotEmpty) return found;
    throw Refused(
      'There is no $thing with that name that it can see.',
      tell:
          'There is no $thing with that name among those that you can see. '
          'list_categories has their names.',
    );
  }

  /// What a person sees it called. The names of investments that it can't see make no difference.
  String titleOf(Transaction entry) =>
      hasAllAccounts ? app.titleOf(entry) : words.titleOf(entry, codes: _codes);
  late final Set<String> _codes = {
    for (final seen in all)
      for (final side in seen.sides)
        for (final posting in side.entry.postings)
          if (posting.isUnits && hasAccount(posting.account)) ?posting.currency,
  };

  late final OtherNames? _others = hasAllAccounts
      ? null
      : OtherNames(app, {
          for (final account in _allOwn)
            if (!hasAccount(account)) account,
        }, accounts);
  Set<String> get _allOwn => {
    ...ownAccounts(ledger),
    // Those that were closed too, and those that only a transaction names.
    for (final open in ledger.entries.whereType<Open>())
      if (isOwned(open.account) && open.account != inTransit) open.account,
    for (final side in Sides.of(app).all) ...side.ownAccounts,
  };

  /// Whether what a bank or a person wrote may name an account that it can't see.
  bool namesHidden(String text) => _others?.areIn(text) ?? false;

  /// Whether an agent wrote that [payee] into the entry with this [id], whoever changed something else of
  /// it since. Such words tell an agent nothing, and if they were kept from it, that would tell which names
  /// there are.
  bool isPayeeByAgent(String id, String payee) => ledger.changes
      .history('entry', id)
      .any(
        (batch) =>
            batch.actor == Actor.agent &&
            batch.changes.any(
              (change) =>
                  change.kind == 'entry' && change.id == id && change.patch['payee'] == payee,
            ),
      );

  // ---- What the app proposes

  /// The category that the app is sure about for an amount that nobody has sorted. Null if there is none.
  ///
  /// What it is sure about it knows from what was filed before. That can be something that the agent
  /// can't see, and then it mustn't hear of it.
  String? proposedFor(Transaction entry, String account) {
    if (!seesSorted) return null;
    final category = Proposed.of(app).categoryFor(entry, account);
    if (category == null || isAll) return category;
    return _filed.contains((payeeIn(app, entry), category)) ? category : null;
  }

  late final Set<(String payee, String category)> _filed = {
    for (final seen in all)
      if (!seen.isTransfer && !seen.isTrade)
        for (final put in seen.purposes)
          if (isCategory(put.account)) (payeeIn(app, seen.entry), put.account),
  };

  // ---- Months

  /// The accounts of bank files, with what those say.
  late final List<AccountCover> covers = [
    for (final cover in app.cover.accounts)
      if (hasAccount(cover.state.name)) cover,
  ];

  late final List<BookedTransaction> booked = hasAllAccounts
      ? ledger.book.transactions
      : transactionsIn(ledger.book.transactions, hasAccount);

  /// The last month that most accounts have files for, as on the first screen. Throws a [Refused] if
  /// there is none that it can see.
  late final Month newest = () {
    final newest = newestMonth(app, today, among: hasAllAccounts ? null : hasAccount);
    if (newest != null && hasDay(newest.last)) return newest;
    throw const Refused(
      'There is nothing in the accounts and months that it can see.',
      tell: 'There is nothing in the accounts and months that you can see.',
    );
  }();

  /// The first month that there is something in. A day long before that is a mistake, and each month
  /// from there on would take its time.
  late final Month oldest = switch (booked.firstOrNull?.day.month) {
    null => newest,
    final month when month.compareTo(earliestDay.month) < 0 => earliestDay.month,
    final month => month,
  };

  /// [asked] if it is one that it can see.
  Month checked(Month asked) {
    if (!hasDay(asked.last)) throw tooEarly;
    if (asked.compareTo(newest) > 0) {
      throw Refused(
        'The newest month with files is $newest, so ask for that one or an earlier one.',
      );
    }
    return asked;
  }

  Refused get tooEarly => Refused(
    'It can only see days since ${first!.iso}.',
    tell:
        'You can only see days since ${first!.iso}. The person can let you see more months in Pursefolk.',
  );
}

/// Nobody has anything in their ledger from before.
final earliestDay = Day(1970, 1, 1);

/// The ledger with names, a main currency and prices as if nothing else were in it than what an agent
/// sees.
class _OnlyWhatIsSeen extends LedgerNow {
  _OnlyWhatIsSeen(this._sight) : super(_sight.ledger, folder: _sight.app.folder);
  final Sight _sight;
  LedgerNow get _app => _sight.app;

  @override
  Cover get cover => _app.cover;

  @override
  Names get names => _names;
  late final _names = Names.of(
    ledger,
    among: {
      ..._sight.accounts,
      for (final seen in _sight.all)
        for (final put in seen.purposes) put.account,
    },
  );

  @override
  PaysFor get paysFor => _paysFor;
  late final _paysFor = _sight.hasAllAccounts
      ? _app.paysFor
      : PaysFor.of(ledger.entries, among: _sight.hasAccount);

  @override
  String get mainCurrency => _mainCurrency;
  late final _mainCurrency = _sight.hasAllAccounts
      ? _app.mainCurrency
      : mostCommon([
              for (final state in ledger.bankAccounts)
                if (_sight.hasAccount(state.name)) state.currency,
            ]) ??
            mostCommon([
              for (final seen in _sight.all)
                for (final put in seen.own) put.currency,
            ]) ??
            'SGD';

  @override
  Prices get prices => _prices;
  late final _prices = _sight.hasAllAccounts
      ? _app.prices
      : Prices.of(
          ledger,
          among: (id) => Sides.of(_app)[id]?.ownAccounts.every(_sight.hasAccount) ?? false,
        );
}
