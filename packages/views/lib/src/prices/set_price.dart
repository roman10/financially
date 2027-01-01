import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/typed.dart';
import 'prices.dart';

/// Says what one unit of something was worth on a day. It counts for that day, whatever else says
/// something about it, and until a newer price is known.
class SetPrice extends LedgerChange<Message> {
  const SetPrice(
    this.code, {
    required this.amount,
    required this.day,
    required this.currency,
    required this.today,
  });
  final String code;

  /// As the person writes them. See [amountFrom] and [dayFrom].
  final String amount, day;
  final String currency;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final number = amountFrom(amount), on = dayFrom(day);
    // It can be worth nothing any more.
    if (number.isNegative) throw const FormatException('Type an amount that isn’t below zero.');
    if (on.compareTo(today) > 0) throw FormatException('${on.full} hasn’t come yet.');
    final name = now.prices.assets[code].name ?? code, price = Money(number, currency);
    // Saying it again for the same day puts it right.
    final before = now.ledger.entries
        .whereType<Price>()
        .where((entry) => entry.currency == code && entry.quote == currency && entry.day == on)
        .where((entry) => now.ledger.fileOfPrice(entry.id!) == null)
        .lastOrNull;
    final batch = now.ledger.save('Priced $name at ${price.text}', [
      Price(before?.head ?? Head(on), code, number, currency),
    ]);
    return Message('$name is worth ${pricedOn(price, on, today)}', undo: batch?.id);
  }
}

/// Says which flat of the HDB something is, so that it can be compared with what others were sold
/// for. [flat] is an `HdbFlat` as the ledger keeps it.
class SetFlat extends LedgerChange<Message> {
  const SetFlat(this.code, this.flat, {required this.today});
  final String code, flat;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final assets = now.prices.assets, name = assets[code].name ?? code;
    final batch = now.ledger.save('Said which flat $name is', [
      assets.entryWith(code, {Asset.homeKey: flat}, day: today),
    ]);
    return Message('$name is saved as this flat', undo: batch?.id);
  }
}
