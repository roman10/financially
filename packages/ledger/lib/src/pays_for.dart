import 'model.dart';

// What is owed is often owed for something: a loan for a home or a car, or the stages of a home that is
// still being built. That is kept with the account that it is owed in, so it goes along when the ledger
// is exported, and nothing else has to know what kinds of things there are.

/// The metadata of the open of a debt that has the account of what it pays for, such as
/// `Assets:Property:Bedok-Flat`.
const paysForKey = 'pays-for';

/// The metadata of the open of a debt that isn't due yet: it was agreed on, and nobody can ask for it
/// until later. It becomes less when somebody pays for a part, such as a bank that lends money for it.
const notDueKey = 'not-due';

/// The account of what the debt in the account of [open] pays for. Null if nobody has said.
String? paysForIn(Open open) => switch (open.head.meta[paysForKey]) {
  AccountValue(:final account) => account,
  _ => null,
};

/// Whether what is owed in the account of [open] isn't due yet.
bool isNotDueIn(Open open) => switch (open.head.meta[notDueKey]) {
  BoolValue(:final value) => value,
  _ => false,
};
