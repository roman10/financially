import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../shared/names.dart';
import '../transactions/sides.dart' show isToReview;
import 'alike.dart';

/// What is proposed for entries that nobody has sorted yet, for screens that show amounts by
/// category.
///
/// What is sure counts under what it is proposed for there, marked as such. A guess never does.
class Proposed {
  Proposed._(LedgerNow now) {
    for (final Alike(:proposed, :isSure, :questions) in proposedIn(now)) {
      for (final WhatFor(:about) in questions) {
        final id = about.entry.id!;
        _ids.add(id);
        if (isSure) _sure[id] = proposed!;
      }
    }
  }

  static final _known = Expando<Proposed>();
  factory Proposed.of(LedgerNow now) => _known[now] ??= Proposed._(now);

  final _sure = <String, String>{}, _ids = <String>{};

  /// Whether anything at all counts under what is proposed for it.
  bool get isAnySure => _sure.isNotEmpty;

  /// Whether there is a proposal for an entry, sure or not.
  bool isFor(Entry entry) => _ids.contains(entry.id);

  /// The category that an amount of [entry] counts under, if it isn't sorted and what is proposed is
  /// sure. Null if it counts under [account] itself.
  ///
  /// What went out stays spending, and what came in stays income. So this moves an amount from one
  /// line to another, and changes no total. Money back for something, or a payment for a loan, waits
  /// until a person accepts it.
  String? categoryFor(Entry entry, String account) {
    if (!isToReview(account)) return null;
    final category = _sure[entry.id];
    return category != null && _topOf(category) == _topOf(account) ? category : null;
  }

  /// The category that a person can file [entry] under with one press. Null if none is sure.
  Category? sureFor(Entry entry, Names names) => switch (_sure[entry.id]) {
    final account? when isCategory(account) => (account: account, name: names.of(account)),
    _ => null,
  };

  static String _topOf(String account) => account.split(':').first;
}
