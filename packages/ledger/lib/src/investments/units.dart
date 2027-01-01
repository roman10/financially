import '../booking/booked.dart';
import '../model.dart';

// Units of an investment have a cost, in braces in Beancount, and money never has one. Everything
// that has to tell them apart asks here.

extension UnitsWritten on Posting {
  /// Whether it is about units of an investment that came with a cost, or go with one.
  bool get isUnits => cost != null;
}

extension TradeWritten on Transaction {
  /// Whether units of an investment came or went.
  bool get isTrade => postings.any((posting) => posting.isUnits);
}

extension UnitsBooked on BookedPosting {
  /// As [UnitsWritten.isUnits].
  bool get isUnits => lot != null;
}

extension TradeBooked on BookedTransaction {
  /// As [TradeWritten.isTrade].
  bool get isTrade => postings.any((posting) => posting.isUnits);
}
