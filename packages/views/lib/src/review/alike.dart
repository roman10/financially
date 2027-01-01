import 'package:ledger/ledger.dart';

import '../agents/suggestions.dart';
import '../ledger/now.dart';
import '../shared/days.dart';
import '../shared/words.dart';
import '../transactions/payee.dart';
import 'guess.dart';

/// What rows have in common that a person most likely gives one answer for: they are of one account
/// and currency, the money went the same way, and it was the same payee, as [Payees] tells by
/// [words].
typedef AlikeKey = ({String account, String currency, bool isOut, String words});

/// Rows that are alike, and that the same is proposed for.
class Alike {
  Alike(this.key, this.proposed, {required this.isSure, required this.isFee, this.by});
  final AlikeKey key;

  /// The account that is proposed. Null if nothing is.
  final String? proposed;

  /// The AI app that suggested it. Null if the app itself proposes it.
  final String? by;

  /// Whether that can be accepted without looking at each.
  final bool isSure;

  /// Whether it is only about what didn't arrive of a transfer.
  final bool isFee;

  /// Newest first.
  final questions = <WhatFor>[];

  /// Whether one answer is most likely right for all of them, however far apart they are, and for those
  /// like them in other accounts. It isn't for a person or a service that takes payments for many shops,
  /// who can be paid for something else each time, nor if the bank named nobody.
  bool get isOnePurpose {
    final read = readOf(questions.first.about.entry);
    if (read.fee != null) return true;
    return read.isNamed && read.service == null && (read.isPlain || read.isShop);
  }
}

/// What there is to ask about one month.
class MonthToAsk {
  final which = <WhichEntry>[];

  /// The largest first, and then those with the newest rows.
  final alike = <Alike>[];

  /// What can be accepted in one go: what is sure, and what is only a guess, from the text or from
  /// little that was filed before. Nothing if it would be only one question anyway.
  late final List<Alike> sure = _several((group) => group.isSure);
  late final List<Alike> guessed = _several(
    (group) => group.proposed != null && !group.isSure && group.by == null,
  );

  /// What each AI app suggested, by its name. Also if it is only one, because all of an app's can be
  /// ignored together.
  late final Map<String, List<Alike>> suggested = {
    for (final name in {for (final group in alike) ?group.by})
      name: [...alike.where((group) => group.by == name)],
  };

  /// The rest, to be asked one by one.
  late final List<Alike> single = [
    for (final group in alike)
      if (group.by == null && !sure.contains(group) && !guessed.contains(group)) group,
  ];

  /// How many questions that makes on screen.
  int get count =>
      which.length +
      single.length +
      suggested.length +
      (sure.isEmpty ? 0 : 1) +
      (guessed.isEmpty ? 0 : 1);

  List<Alike> _several(bool Function(Alike) test) {
    final some = alike.where(test).toList();
    return some.length > 1 ? some : const [];
  }
}

final _asked = Expando<Map<Month, MonthToAsk>>();
final _byKey = Expando<Map<AlikeKey, List<WhatFor>>>();

/// Everything there is to ask, newest month first. It is worked out once after each change.
Map<Month, MonthToAsk> monthsToAsk(LedgerNow now) => _asked[now] ??= _sort(now);

/// The questions in all months about rows that are alike.
List<WhatFor> allAlike(LedgerNow now, AlikeKey key) {
  monthsToAsk(now);
  return _byKey[now]![key] ?? const [];
}

Map<Month, MonthToAsk> _sort(LedgerNow now) {
  final ledger = now.ledger;
  final months = <Month, MonthToAsk>{}, byKey = _byKey[now] = {};
  final groups = <(Month, AlikeKey, String?, bool, String?), Alike>{},
      suggested = Suggested.of(now);
  final sides = {
    for (final Transfer(:from, :to) in ledger.transfers) ...[from, to],
  };
  for (final question in ledger.questions) {
    final Movement(:entry) = question.about;
    final month = entry.day.month;
    final toAsk = months[month] ??= MonthToAsk();
    switch (question) {
      case WhichEntry():
        toAsk.which.add(question);
      case WhatFor(:final about, :final suggestion):
        final isFee = sides.contains(entry.id), key = _keyOf(now, about, isFee: isFee);
        // What the app is sure about it knows from the person, so no AI app takes the place of that.
        final byAgent = isFee || (suggestion?.isSure ?? false) ? null : suggested[entry.id];
        final proposed = isFee
            ? null
            : byAgent != null
            ? byAgent.account
            : suggestion?.account ??
                  switch (guessFor(
                    readOf(entry),
                    isOut: about.amount.isNegative,
                    mainCurrency: now.mainCurrency,
                    isCompany: now.names.isCompany,
                  )) {
                    final account when account != about.account => account,
                    _ => null,
                  };
        final isSure = suggestion?.isSure ?? false;
        final by = byAgent?.agentName;
        final group = groups[(month, key, proposed, isSure, by)] ??= () {
          final group = Alike(key, proposed, isSure: isSure, isFee: isFee, by: by);
          toAsk.alike.add(group);
          return group;
        }();
        group.questions.add(question);
        (byKey[key] ??= []).add(question);
    }
  }
  for (final toAsk in months.values) {
    _order(toAsk.alike);
  }
  return {
    for (final month in months.keys.toList()..sort((a, b) => b.compareTo(a))) month: months[month]!,
  };
}

/// Puts the largest first, and then those with the newest rows. Each has its newest row first.
void _order(List<Alike> groups) {
  for (final group in groups) {
    group.questions.sort((a, b) => b.about.entry.day.compareTo(a.about.entry.day));
  }
  groups.sort((a, b) {
    final bySize = b.questions.length.compareTo(a.questions.length);
    if (bySize != 0) return bySize;
    return b.questions.first.about.entry.day.compareTo(a.questions.first.about.entry.day);
  });
}

final _everywhere = Expando<MonthToAsk>();

/// What there is to ask in all months at once: a question for each payee, however many months and
/// accounts it is in. A shop is the same whichever card paid it. Then the account in [Alike.key] is that
/// of only some of the rows.
///
/// Money that came in stays apart from what was paid, because it is less often for the same. So does each
/// currency, because the amounts are added up.
///
/// Rows that may not all have been for the same, and that nothing is proposed for, still have one for
/// each month. See [Alike.isOnePurpose].
MonthToAsk askedEverywhere(LedgerNow now) => _everywhere[now] ??= () {
  final all = MonthToAsk(), groups = <Object, Alike>{};
  all.alike.addAll(proposedIn(now));
  for (final MapEntry(key: month, value: toAsk) in monthsToAsk(now).entries) {
    all.which.addAll(toAsk.which);
    for (final group in toAsk.alike) {
      if (group.proposed != null) continue;
      final Alike(:key, :isSure, :isFee, :questions, :isOnePurpose) = group;
      final (account: _, :currency, :isOut, :words) = key;
      final known = groups[isOnePurpose ? (currency, isOut, words) : (key, month)] ??= () {
        final known = Alike(key, null, isSure: isSure, isFee: isFee);
        all.alike.add(known);
        return known;
      }();
      known.questions.addAll(questions);
    }
  }
  _order(all.alike);
  return all;
}();

final _proposed = Expando<List<Alike>>();

/// Everything that something is proposed for, with the rows of all months that are alike together.
List<Alike> proposedIn(LedgerNow now) => _proposed[now] ??= () {
  final groups = <(AlikeKey, String, bool, String?), Alike>{};
  for (final toAsk in monthsToAsk(now).values) {
    for (final Alike(:key, :proposed, :isSure, :isFee, :by, :questions) in toAsk.alike) {
      if (proposed == null) continue;
      (groups[(key, proposed, isSure, by)] ??= Alike(
        key,
        proposed,
        isSure: isSure,
        isFee: isFee,
        by: by,
      )).questions.addAll(questions);
    }
  }
  final all = groups.values.toList();
  _order(all);
  return all;
}();

AlikeKey _keyOf(LedgerNow now, Movement about, {required bool isFee}) {
  final words = payeeIn(now, about.entry);
  return (
    account: about.account,
    currency: about.currency,
    isOut: about.amount.isNegative,
    // Nothing says that these are alike.
    words: words.isEmpty || isFee ? about.entry.id! : words,
  );
}
