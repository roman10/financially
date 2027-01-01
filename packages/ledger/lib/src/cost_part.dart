import 'model.dart';

/// The metadata of a posting that says which part of what something cost it is, such as “Stamp duty”.
///
/// What a home cost is more than its price. The entry that says when it was bought has all of that as
/// its cost, and what was owed or paid for it in a line for each part. So the parts can't add up to
/// something else, and they go along when the ledger is exported.
const costPartKey = 'cost-part';

/// Which part of a cost [posting] is. Null if nobody has said.
String? costPartIn(Posting posting) => switch (posting.meta[costPartKey]) {
  TextValue(:final text) when text.trim().isNotEmpty => text.trim(),
  _ => null,
};
