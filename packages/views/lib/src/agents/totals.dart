import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../investments/investments.dart';
import '../overview/accounts.dart';
import '../overview/held.dart';
import '../overview/spending.dart' show lastDayOf;
import '../reports/report.dart' show cpfLine, lineIn, withoutFile;
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import '../transactions/sides.dart' show isToReview;
import 'arguments.dart';
import 'given.dart';
import 'refused.dart';
import 'sight.dart';

/// Why numbers can be less than those on screen.
String? _onlySome(Sight sight) => sight.hasAllAccounts
    ? null
    : 'Only the accounts that you may see are in this, so it isn’t all that the person has.';

// ---- What there is

Given netWorth(Sight sight, Arguments asked) {
  final Sight(:now, :newest, :today) = sight;
  final month = switch (asked.month('month')) {
    null => newest,
    final asked => sight.checked(asked),
  };
  if (month.compareTo(sight.oldest) < 0) {
    throw Refused('There is nothing from before ${sight.oldest}.');
  }
  // Until the newest, because what the first file of an account starts with counts before it too.
  final wealth = Wealth(now, monthsFrom(month + -1, newest)).within(sight.belongings);
  final accounts = Accounts(now, wealth, 1, first: 1, count: 1, today: today);
  final piles = wealth.at(1), main = now.mainCurrency, worth = wealth.totalAt(1).amount;
  final notDue = {for (final debt in now.paysFor.notDue) debt: now.paysFor.thingOf(debt)};
  final rows = [
    for (final group in accounts.groups)
      for (final row in group.rows)
        {
          'account': row.name,
          'kind': group.name,
          'worth': row.worth == null ? null : digits(row.worth!),
          if ([
                for (final Pile(:account, :amount) in piles)
                  if (account == row.account || notDue[account] == row.account) amount,
              ]
              case final held when held.any((amount) => amount.currency != main) || held.length > 1)
            'holds': [
              for (final Money(:amount, :currency) in held) amountJson(now, amount, currency),
            ],
          if (now.paysFor.isNotDue(row.account)) 'is_not_due_yet': true,
          if (_problemOf(sight, row, month) case final problem when problem.isNotEmpty)
            'problem': problem,
        },
  ];
  final estimate = wealth.guessedAt(1);
  final hasBefore = month.compareTo(sight.oldest) > 0 && sight.hasDay((month + -1).last);
  return Given({
    'month': month,
    'on': lastDayOf(month, sight.booked, today: today).iso,
    'currency': main,
    'net_worth': centsOf(worth, main),
    if (hasBefore) 'more_than_a_month_before': centsOf(worth - wealth.totalAt(0).amount, main),
    'accounts': rows,
    if ([
          for (final Pile(:amount, :worth, :isUnits) in piles)
            if (worth == null)
              {
                ...amountJson(now, amount.amount, amount.currency),
                'why': isUnits ? 'no price' : 'no rate',
              },
        ]
        case final apart when apart.isNotEmpty)
      'not_counted': apart,
    'notes': [
      'Everything is in $main. What is owed is below zero.',
      ?_onlySome(sight),
      if (estimate != null)
        'It is an estimate, because ${listed([for (final account in estimate.accounts) 'the files of ${sight.names.of(account)} start later', for (final unit in estimate.units) 'the first price of ${now.names.amount(Decimal.one, unit).called ?? unit} is from later'])}.',
      if (rows.any((row) => row.containsKey('problem')))
        'Some accounts have a problem, so the total may be wrong.',
    ],
  }, 'Balances of ${counted(rows.length, 'account')} in ${month.full}');
}

/// As the app says it, but for what is from before the days that the agent can see.
String _problemOf(Sight sight, AccountRow row, Month month) {
  final covers = sight.covers.where((cover) => cover.state.name == row.account);
  final isLastEarlier = covers.any(
    (cover) => cover.last != null && !sight.hasDay(cover.last!.last),
  );
  final isGapEarlier = covers.any(
    (cover) => cover.missingBy(month).any((mismatch) => !_isSeen(sight, mismatch)),
  );
  return [
    if (row.trouble.isNotEmpty)
      isLastEarlier ? 'no file from the months that you can see' : row.trouble,
    if (row.missing.isNotEmpty) isGapEarlier ? _earlierGap : row.missing,
  ].join(', ');
}

const _earlierGap = 'the bank’s balance and the rows differ since before the days that you can see';

/// Whether all of the time that something is missing in is there for the agent.
bool _isSeen(Sight sight, Mismatch mismatch) =>
    sight.first == null || mismatch.gap.from != null && sight.hasDay(mismatch.gap.from!);

// ---- What came in and went out

/// As many at once as anybody reads.
const _mostMonths = 120;

Given cashFlow(Sight sight, Arguments asked) {
  final Sight(:now, :newest, :first, :flows) = sight;
  final main = now.mainCurrency;
  final from = asked.month('from'), to = asked.month('to');
  if (from != null && to != null && from.compareTo(to) > 0) {
    throw const Refused('“from” has to be before “to”.');
  }
  final last = to == null || to.compareTo(newest) > 0 ? newest : to;
  if (from != null && from.compareTo(newest) > 0) sight.checked(from);
  if (!sight.hasDay(last.last)) throw sight.tooEarly;
  var start = from ?? last;
  if (!sight.hasDay(start.last)) start = first!.month;
  if (start.compareTo(sight.oldest) < 0) start = sight.oldest;
  final wanted = start;
  if (monthsFrom(start, last).length > _mostMonths) start = last + -(_mostMonths - 1);
  final months = monthsFrom(start, last);
  if (months.isEmpty) throw Refused('There is nothing from before ${sight.oldest}.');

  final sums = <ReportLine, Map<Month, Decimal>>{}, proposed = <ReportLine, Decimal>{};
  void add(Map<Month, Decimal> to, Month month, Decimal amount) =>
      to[month] = (to[month] ?? Decimal.zero) + amount;
  final cameIn = <Month, Decimal>{}, wentOut = <Month, Decimal>{};
  for (final month in months) {
    for (final flow in flows.inMonth(month)) {
      if (!sight.hasDay(flow.booked.day)) continue;
      final category = flow.isCpf
          ? null
          : sight.proposedFor(flow.booked.entry as Transaction, flow.category);
      final line = lineIn(flow, category);
      if (line == null) continue;
      final amount = flow.isIncome ? flow.amount : -flow.amount;
      add(sums[line] ??= {}, month, amount);
      if (category != null) proposed[line] = (proposed[line] ?? Decimal.zero) + amount;
      if (line.kind == ReportLineKind.cameIn) add(cameIn, month, amount);
      if (line.kind == ReportLineKind.wentOut) add(wentOut, month, amount);
    }
  }
  Decimal all(Map<Month, Decimal>? of) =>
      (of ?? const {}).values.fold(Decimal.zero, (sum, amount) => sum + amount);
  Map<String, Object?> amounts(Map<Month, Decimal>? of) => {
    'total': centsOf(all(of), main),
    if (months.length > 1)
      'by_month': {
        for (final month in months)
          if (of?[month] case final amount? when !amount.isZero) month: centsOf(amount, main),
      },
  };
  List<Map<String, Object?>> rows(ReportLineKind kind) {
    final lines =
        [
          for (final MapEntry(key: line, value: of) in sums.entries)
            if (line.kind == kind && of.values.any((amount) => !amount.isZero)) line,
        ]..sort((a, b) {
          final byAmount = all(sums[b]).compareTo(all(sums[a]));
          return byAmount != 0 ? byAmount : a.key.compareTo(b.key);
        });
    return [
      for (final line in lines)
        {
          'category': sight.names.of(line.key),
          ...amounts(sums[line]),
          if (proposed[line] case final amount? when !amount.isZero)
            'of_that_only_proposed': centsOf(amount, main),
        },
    ];
  }

  final income = rows(ReportLineKind.cameIn), spending = rows(ReportLineKind.wentOut);
  final isUnsorted = sums.keys.any((line) => isToReview(line.key) && !all(sums[line]).isZero);
  return Given(
    {
      'months': {'from': start, 'to': last},
      'currency': main,
      'came_in': amounts(cameIn),
      'went_out': amounts(wentOut),
      'income': income,
      'spending': spending,
      if (!all(sums[cpfLine]).isZero) 'cpf_contributions': amounts(sums[cpfLine]),
      'notes': [
        'Everything is in $main. Moving money between own accounts is in neither.',
        ?_onlySome(sight),
        if (first != null && first.compareTo(start.first) > 0)
          'You can only see days since ${first.iso}, so $start isn’t whole.',
        if (wanted != start)
          'Only $_mostMonths months are here. For earlier ones, ask with from $wanted and to ${start + -1}.',
        if (to != null && to.compareTo(newest) > 0)
          'The newest month with files is $newest, so later ones aren’t in it.',
        if (isUnsorted) 'Nobody has said yet what the amounts under “Not sorted yet” were for.',
        if (proposed.values.any((amount) => !amount.isZero)) 'What is only proposed is the same as was filed before, and the person hasn’t accepted it yet.',
        ..._incomplete(sight, months),
      ],
    },
    '${counted(income.length + spending.length, 'category', 'categories')} '
    '${start == last ? 'in ${start.full}' : 'from ${start.full} to ${last.full}'}: what came in and went out',
  );
}

/// What is missing in some months, as a report says it.
Iterable<String> _incomplete(Sight sight, List<Month> months) sync* {
  final Sight(:now, :newest, :names, :today, :flows) = sight;
  final wealth = Wealth(now, monthsFrom(months.first, newest)).within(sight.belongings);
  final without = <String, List<Month>>{};
  for (final month in months) {
    for (final name in {
      for (final cover in withoutFile(sight.covers, wealth, month)) names.of(cover.state.name),
    }) {
      (without[name] ??= []).add(month);
    }
  }
  for (final MapEntry(key: name, value: some) in without.entries) {
    yield '$name has no file for ${listedUpTo(6, some)}, so what came in or went out there isn’t here.';
  }
  final period = MonthRange(months.first, months.last);
  for (final cover in sight.covers) {
    final gaps = [
      for (final mismatch in cover.mismatches)
        if (!mismatch.isOneBalance && period.has(mismatch.gap.to.addDays(-1))) mismatch,
    ];
    if (gaps.isEmpty) continue;
    final name = names.of(cover.state.name);
    if (!gaps.every((gap) => _isSeen(sight, gap))) yield '$name: $_earlierGap.';
    for (final gap in gaps.where((gap) => _isSeen(sight, gap)).take(3)) {
      yield '$name: ${gap.describe(today)}.';
    }
  }
  final unrated = <String, Decimal>{};
  for (final (:day, :currency, :number) in flows.unrated) {
    if (!period.has(day) || !sight.hasDay(day)) continue;
    unrated[currency] = (unrated[currency] ?? Decimal.zero) + number.abs();
  }
  for (final MapEntry(key: unit, value: amount) in unrated.entries) {
    if (amount.isZero) continue;
    yield '${digits(Money(amount, unit))} $unit isn’t counted, because it has no rate.';
  }
}

// ---- Investments

Given investments(Sight sight) => sight.isAll ? _allInvestments(sight) : _heldBy(sight);

Given _allInvestments(Sight sight) {
  final Sight(:now, :today) = sight;
  final shown = InvestmentsQuery(today: today).answer(now);
  String? exact(Money? money) => money == null ? null : digits(money);
  Map<String, Object?> gain(GainShown gain) => {
    'gain_on_what_is_held': exact(gain.onHeld),
    'gain_on_what_was_sold': exact(gain.onSold),
    'dividends': exact(gain.dividends),
    'fees': exact(gain.fees),
    'gain_after_fees': exact(gain.afterFees),
  };
  Map<String, Object?> returned(ReturnShown? one) => {
    if (one != null) 'return': '${one.text} (${one.label.toLowerCase()})',
  };
  Map<String, Object?> one(InvestmentShown one) => {
    'name': one.name,
    if (one.name != one.code) 'code': one.code,
    'currency': one.cost.currency,
    if (one.isHeld) ...{
      'units': '${one.units.trimmed}',
      'worth': exact(one.worth),
      'cost': exact(one.cost),
      if (one.price != null) ...{'price': exact(one.price), 'price_day': one.priceDay?.iso},
      'accounts': [for (final (account: _, :name) in one.accounts) name],
    },
    ...gain(one.gain),
    ...returned(one.returned),
    if ([
          if (one.isHeld && one.worth == null) 'no price is known',
          if (one.isPaidPrice) 'the price is only what somebody paid',
          if (one.isOldPrice) 'the price is old',
          if (one.wasShort) 'more was sold than had come in, so the gain isn’t known',
          if (one.hasOldUnits) 'wrong, with units from before a share split',
        ]
        case final problems when problems.isNotEmpty)
      'problem': problems.join(', '),
  };

  return Given(
    {
      'on': today.iso,
      'held': shown.held.map(one).toList(),
      'sold': shown.sold.map(one).toList(),
      'totals': [
        for (final InvestmentTotal(:currency, gain: all, returned: its, :without) in shown.totals)
          {
            'currency': currency,
            ...gain(all),
            ...returned(its),
            if (without.isNotEmpty) 'without': without,
          },
      ],
      if (shown.withoutCost.isNotEmpty) 'cost_not_known': shown.withoutCost,
      if (shown.dividendsApart.isNotEmpty)
        'dividends_of_unknown_investments': [
          for (final Money(:amount, :currency) in shown.dividendsApart)
            amountJson(now, amount, currency),
        ],
      if (shown.leftOut.isNotEmpty)
        'not_counted': [
          for (final (id: _, :text, :why) in shown.leftOut) {'what': text, 'why': why},
        ],
      'notes': [
        'Gains are before tax. Currencies aren’t added up, because rates would look like gains.',
      ],
    },
    '${counted(shown.held.length + shown.sold.length, 'investment')}: what they are worth, cost and gained',
  );
}

/// What there is now in the accounts that the agent can see. What it cost and gained isn't there, as
/// that can come from another account or an earlier day.
Given _heldBy(Sight sight) {
  final Sight(:now, :today, :names) = sight;
  final assets = now.prices.assets;
  final held = <(String, String), Decimal>{};
  for (final Holding(:account, :currency, :number, :lot) in sight.ledger.book.holdings(on: today)) {
    if (!isOwned(account) || account == inTransit || !sight.hasAccount(account)) continue;
    if (!assets.isOwnedThing(currency, lot) || !assets[currency].kind.isTraded) continue;
    held[(currency, account)] = (held[(currency, account)] ?? Decimal.zero) + number;
  }
  held.removeWhere((_, units) => units.isZero);
  final main = now.mainCurrency;
  return Given({
    'on': today.iso,
    'held': [
      for (final MapEntry(key: (code, account), value: units) in held.entries)
        {
          'name': assets[code].name ?? code,
          if (assets[code].name != null) 'code': code,
          'account': names.of(account),
          'units': '${units.trimmed}',
          'worth': switch (now.prices.worthIn(main, units, code, on: today)) {
            final worth? => centsOf(worth, main),
            null => null,
          },
          'currency': main,
        },
    ],
    'notes': [
      'What they cost and gained isn’t here, because that can come from accounts or days that you '
          'can’t see. For that, the person has to let you see all accounts and all years in Pursefolk.',
      if (!sight.hasAllAccounts) 'Only the accounts that you may see are in this.',
      'A worth of null means that no price is known.',
    ],
  }, '${counted(held.length, 'investment')}: how many units, and what they are worth');
}

// ---- Names

Given namesOfAll(Sight sight) {
  final Sight(:names, :ledger) = sight;
  final accounts = [
    for (final account in sight.seesAccounts ? sight.accounts : const <String>{})
      {
        'name': names.of(account),
        'is_owed': account.startsWith('Liabilities:'),
        if ({
              for (final state in ledger.bankAccounts)
                if (state.name == account) state.currency,
            }
            case final currencies when currencies.isNotEmpty)
          'currencies': [...currencies],
        if (ledger.bankAccounts.any((state) => state.name == account && state.onlyTrades))
          'only_investments': true,
      },
  ];
  List<String> under(String top) => {
    for (final (:account, :name) in sight.categories)
      if (isWithin(account, top)) name,
  }.toList();
  final owners = [
    for (final (:account, :name) in sight.categories)
      if (isOwnersMoney(account)) name,
  ];
  return Given(
    {
      if (sight.seesAccounts) 'accounts': accounts,
      'categories': {
        'spending': under('Expenses'),
        'income': under('Income'),
        if (owners.isNotEmpty) 'owner': owners,
      },
      'notes': [
        'What nobody has filed yet is under “Not sorted yet”. Find it with unsorted.',
        if (!sight.isAll) 'A category that only something you can’t see is filed under isn’t here.',
      ],
    },
    'The names of ${sight.seesAccounts ? '${counted(accounts.length, 'account')} and ' : ''}'
    '${counted(sight.categories.length, 'category', 'categories')}',
  );
}
