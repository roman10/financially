import '../ledger/requests.dart';

/// What the app says for a few seconds after a change, such as “Lunch, S$12.50 added”. A sentence
/// that tells the person what is different now, without a full stop if it is only one.
///
/// A change that has more to give back can extend it.
class Message {
  const Message(this.text, {this.undo, this.also});
  final String text;

  /// The id of the batch that “Undo” takes back. Null if nothing changed.
  final String? undo;

  /// Something else that the person may want to do now, such as “Same for 3 others”.
  final (String label, LedgerChange<Message> change)? also;
}
