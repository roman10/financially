import 'package:ledger/ledger.dart';

import 'ledger/kind.dart';
import 'ledger/now.dart';
import 'ledger/requests.dart';
import 'prices/prices.dart';
import 'review/review.dart';
import 'shared/days.dart';
import 'shared/history.dart';

/// What the window around the screens needs before it can show anything.
class Shell {
  const Shell({required this.isEmpty, required this.lastChange, this.isCompany = false});

  /// Whether there is nothing in it, so that the app asks for the first files.
  final bool isEmpty;

  /// Whether the ledger is that of a business, which has other screens.
  final bool isCompany;

  /// What Undo in the menu takes back.
  final Past? lastChange;
}

/// The window shows nothing before the answer, so nothing may be worked out for it that takes longer
/// in a longer ledger.
class ShellQuery extends LedgerQuery<Shell> {
  const ShellQuery();

  @override
  Shell answer(LedgerNow now) => Shell(
    isEmpty: now.ledger.changes.hasNone('entry') && now.ledger.changes.hasNone('file'),
    isCompany: isOfCompany(now.ledger),
    lastChange: switch (lastChange(now.ledger)) {
      (:final batchId, :final label) => (
        batchId: batchId,
        label: labelInWords(label, () => now.names),
      ),
      null => null,
    },
  );
}

/// Whether there is anything to show about shares, funds and the like. Apart from [ShellQuery],
/// because every trade is looked at for it.
class HasInvestmentsQuery extends LedgerQuery<bool> {
  const HasInvestmentsQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  @override
  bool answer(LedgerNow now) {
    final ledger = now.ledger, assets = now.prices.assets;
    return ledger.eventsLeftOut.isNotEmpty ||
        Investments.of(ledger.book, on: today, names: assets.names).positions.isNotEmpty ||
        unitsHeld(now, on: today).keys.any((code) => assets[code].kind.isTraded);
  }
}

/// How many questions each month has, newest first, for the sidebar. Apart from [ShellQuery],
/// because everything has to be matched first, which takes a while in a long ledger.
class ToReviewQuery extends LedgerQuery<Map<Month, int>> {
  const ToReviewQuery();

  @override
  Map<Month, int> answer(LedgerNow now) => questionsByMonth(now);
}
