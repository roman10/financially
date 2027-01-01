import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/typed.dart';
import 'needs.dart';

/// Gives what an account held at the start of a day, as the person writes it.
class SetBalance extends LedgerChange<Message> {
  const SetBalance(this.of, {required this.amount, required this.day});
  final WantedBalance of;

  /// Such as `1,234.50`. For a card it is what was owed, so above zero.
  final String amount;

  /// Such as `3 Dec 2029`, `2029-12-03` or `3/12/2029`.
  final String day;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final WantedBalance(:account, :name, :currency, :isOwed) = of;
    final day = dayFrom(this.day), given = amountFrom(amount);
    final batch = now.ledger.setBalance(
      account,
      StatedBalance(day, isOwed ? -given : given),
      currency,
    );
    return Message(
      '$name counts from ${Money(given, currency).text} on ${day.full}',
      undo: batch?.id,
    );
  }
}
