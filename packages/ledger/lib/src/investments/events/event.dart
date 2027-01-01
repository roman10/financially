import '../../book.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'merger.dart';
import 'rights_used.dart';
import 'spin_off.dart';
import 'split.dart';
import 'units_expired.dart';
import 'units_moved.dart';

/// Something that happened to units of an investment and isn't a trade: what the units had cost goes
/// on in others, or is lost.
///
/// What a person says is saved as such a fact. The transaction for it names every lot, so the app
/// works that out, and does so again when an older file or a purchase before it comes.
///
/// A new one is a class of its own, and an entry in [_known].
abstract class InvestmentEvent {
  const InvestmentEvent();

  /// Saved with it and in the transaction, so it can never change.
  String get type;
  String get commodity;

  /// It happens at the start of the day or during it, as the event says.
  Day get day;

  /// For a list of transactions.
  String get narration;

  /// What it says about itself in the transaction, besides [eventDetail].
  Meta get details => const {};

  /// What it does to the lots held [before] it, in any account. Empty if it has nothing to do there.
  ///
  /// Throws a [CannotHappen] if those don't allow it.
  ///
  /// Its [money] is in transit there. What arrives is a transaction of its own, so that it can be the
  /// row of a bank.
  List<Posting> postings(List<Holding> before);

  /// The money that came or was paid with it. Null if there was none.
  EventMoney? get money => null;

  Fields toFields(AccountCodec accounts);
}

/// Money that an account of the person's own got because of an [InvestmentEvent], or paid if [number]
/// is negative.
class EventMoney {
  const EventMoney(this.account, this.number, this.currency, this.narration);

  /// A name.
  final String account;
  final Decimal number;
  final String currency, narration;
}

/// Why an [InvestmentEvent] doesn't fit what the ledger holds, for a person to read.
class CannotHappen implements Exception {
  const CannotHappen(this.message);
  final String message;
  @override
  String toString() => message;
}

/// How each is read from what was saved, by [InvestmentEvent.type].
const _known = <String, InvestmentEvent Function(Fields, AccountCodec)>{
  Split.kind: Split.fromFields,
  UnitsMoved.kind: UnitsMoved.fromFields,
  Merger.kind: Merger.fromFields,
  SpinOff.kind: SpinOff.fromFields,
  RightsUsed.kind: RightsUsed.fromFields,
  UnitsExpired.kind: UnitsExpired.fromFields,
};

/// Whether this version knows that [type] of event.
bool isKnownEvent(Object? type) => _known.containsKey(type);

/// Null while only a part of it has arrived from another device, and if it makes no sense any more, such
/// as a move between two accounts that devices gave the same name.
InvestmentEvent? eventFrom(Fields fields, AccountCodec accounts) {
  try {
    return _known[fields['type']]?.call(fields, accounts);
  } on TypeError {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// The detail of a transaction that says which [InvestmentEvent.type] it is.
const eventDetail = 'investment';

/// The [InvestmentEvent.type] of what a transaction was made for. Null if it is of another kind.
String? eventIn(Entry entry) => switch (entry.head.meta[eventDetail]) {
  // A Beancount file can have a detail of that name for something else.
  TextValue(:final text) when isKnownEvent(text) => text,
  _ => null,
};
