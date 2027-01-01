import 'model.dart';

/// The metadata of an account's open that holds the names of the people it belongs to, with commas
/// between them.
const ownersKey = 'owners';

/// The names that [open] has for its owners, as they are written there.
List<String> ownersIn(Open open) => [
  if (open.head.meta[ownersKey] case TextValue(:final text))
    for (final part in text.split(','))
      if (part.trim().replaceAll(_gap, ' ') case final name when name.isNotEmpty) name,
];
final _gap = RegExp(r'\s+');
