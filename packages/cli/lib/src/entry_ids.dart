import 'package:ledger/ledger.dart';

import 'command.dart';

/// Lets people name a transaction by the end of its id, because the whole of it is 26 characters.
class EntryIds {
  /// Also covers entries that a bank's row stands for.
  EntryIds(Ledger ledger)
    : this._({
        for (final entry in ledger.entries.whereType<Transaction>()) entry.id!,
        for (final match in ledger.typedMatches) match.typed,
      });

  EntryIds._(Set<String> ids) {
    final fromTheEnd = [for (final id in ids) _backwards(id)]..sort();
    for (final (i, id) in fromTheEnd.indexed) {
      var length = _shortest;
      for (final other in [if (i > 0) fromTheEnd[i - 1], ...fromTheEnd.skip(i + 1).take(1)]) {
        while (length < id.length && other.startsWith(id.substring(0, length))) {
          length++;
        }
      }
      _endings[_backwards(id)] = _backwards(id.substring(0, length));
    }
  }

  /// Even if fewer would do, so that an ending mostly stays the only one when more entries come.
  static const _shortest = 4;
  static String _backwards(String id) => String.fromCharCodes(id.codeUnits.reversed);

  final _endings = <String, String>{};

  /// The shortest that no other id ends in.
  String ending(String id) => _endings[id] ?? id;

  Iterable<String> endingIn(String text) {
    final end = text.toLowerCase();
    return _endings.keys.where((id) => id.endsWith(end));
  }

  String find(String text) {
    final found = text.isEmpty ? const <String>[] : endingIn(text).toList();
    return switch (found) {
      [final id] => id,
      [] => throw Stop('No entry has an id that ends in “$text”. To see the ids: fin review'),
      _ => throw Stop(
        '${found.length} entries have an id that ends in “$text”, so give more of it: '
        '${[for (final id in found.take(5)) ending(id)].join(', ')}'
        '${found.length > 5 ? ' and so on' : ''}.',
      ),
    };
  }

  /// Without repeats.
  List<String> findAll(Iterable<String> texts) => {for (final text in texts) find(text)}.toList();
}
