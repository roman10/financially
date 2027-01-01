import 'dart:math';

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/typed.dart';
import '../shared/words.dart';
import 'choices.dart';
import 'sides.dart';

/// The categories that the money of one transaction is split between, or can be.
class MoneySplit {
  const MoneySplit({
    required this.entryId,
    required this.total,
    required this.parts,
    required this.categories,
  });
  final String entryId;

  /// Above zero, whichever way it went.
  final Money total;

  /// With amounts above zero. One if it isn't split yet. The category of what nobody has sorted is null.
  final List<(Category?, Decimal)> parts;

  /// What a part can be for, the likeliest first.
  final List<Category> categories;

  bool get isDone => parts.length > 1;
}

/// How [entry] is split, or null if it can't be.
MoneySplit? splitOf(LedgerNow now, Transaction entry) {
  final LedgerNow(:ledger, :names) = now;
  final id = entry.id!, parts = ledger.partsOf(id), about = ledger.movementOf(id);
  if (parts == null || about == null || ledger.isLoanInterest(id)) return null;
  final usual = categoriesFor(now, isIncome: !about.amount.isNegative, withRefunds: true);
  final known = {for (final category in usual) category.account};
  Category named(String account) => (account: account, name: names.of(account));
  return MoneySplit(
    entryId: id,
    total: Money(about.amount.abs(), about.currency),
    parts: [
      for (final MapEntry(key: account, value: part) in parts.entries)
        (isToReview(account) ? null : named(account), part),
    ],
    categories: [
      ...usual,
      // A file can have split it in a way that isn't usual.
      for (final account in parts.keys)
        if (!isToReview(account) && !known.contains(account)) named(account),
    ],
  );
}

/// What a person has typed of a split so far. The first part always has what the others leave, so that
/// nobody has to work that out.
class SplitDraft {
  const SplitDraft._({this.rest, this.problem, this.parts = const []});

  factory SplitDraft(MoneySplit split, Category? first, List<(Category?, String amount)> others) {
    final MoneySplit(:total) = split;
    final typed = [
      for (final (category, text) in others)
        if (category != null || text.trim().isNotEmpty) (category, text.trim()),
    ];
    // What people pay has cents, or as many digits as the bank gave it.
    final digits = max(hasCents(total.currency) ? 2 : 0, total.amount.trimmed.scale);
    final parts = <(Category?, Decimal)>[];
    var rest = total.amount;
    String? missing;
    for (final (category, text) in typed) {
      if (text.isEmpty) {
        missing ??= 'Type how much was for ${category!.name}.';
        continue;
      }
      final Decimal amount;
      try {
        amount = amountFrom(text);
      } on FormatException catch (e) {
        return SplitDraft._(problem: e.message);
      }
      if (amount.sign <= 0) {
        return const SplitDraft._(problem: 'Each part has to be more than zero.');
      }
      if (amount.trimmed.scale > digits) {
        return const SplitDraft._(problem: 'An amount has too many digits after the point.');
      }
      rest -= amount;
      parts.add((category, amount));
    }
    if (rest.sign < 0) return SplitDraft._(problem: 'The parts are more than $total.');
    final used = <String>{};
    final twice = [
      for (final category in [first, for (final (category, _) in typed) category].nonNulls)
        if (!used.add(category.account)) category.name,
    ].firstOrNull;
    final problem = switch (rest) {
      _ when rest.isZero => 'Nothing is left for the first part.',
      _ when typed.isEmpty && !split.isDone => 'Say what else it was for, and how much.',
      _ when twice != null => '$twice is there twice.',
      _ when missing != null => missing,
      _ when first == null || parts.any((part) => part.$1 == null) =>
        'Choose a category for each part.',
      _ => null,
    };
    return SplitDraft._(
      rest: rest,
      problem: problem,
      parts: [
        if (problem == null) (first!, rest),
        if (problem == null)
          for (final (category, amount) in parts) (category!, amount),
      ],
    );
  }

  /// What is left for the first part. Null if an amount can't be right.
  final Decimal? rest;

  /// What is still missing or wrong, in a sentence. Null if it can be saved.
  final String? problem;

  /// Empty while there is a [problem].
  final List<(Category, Decimal)> parts;
}

/// Says how much of a transaction's money was for each of several categories. With only one, it isn't
/// split any more.
class SplitInto extends LedgerChange<Message> {
  const SplitInto(this.entryId, this.parts);
  final String entryId;

  /// The amounts are above zero, and come to all of the money.
  final List<(Category, Decimal)> parts;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger) = now;
    final entry = ledger.entry(entryId);
    if (entry is! Transaction) throw ArgumentError('This isn’t in the ledger any more.');
    final title = now.titleOf(entry), what = title.isEmpty ? 'a transaction' : title;
    final into = listed([for (final (category, _) in parts) category.name]);
    final isOne = parts.length == 1;
    final batch = ledger.split(entryId, {
      for (final (category, amount) in parts) category.account: amount,
    }, label: isOne ? 'Filed $what under $into' : 'Split $what between $into');
    return Message(isOne ? 'Filed under $into' : 'Split between $into', undo: batch?.id);
  }
}
