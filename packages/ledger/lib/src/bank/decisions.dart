import '../change_store.dart';
import '../ids.dart';
import '../model.dart';
import 'bank_row.dart';

/// What people said about two entries: that they are the same, or that they are not.
///
/// Each is an item of its own whose id is made from the two entries, so for one pair the last word
/// counts. What the app finds by itself is never saved here.
class Decisions {
  static const kind = 'match';

  /// [moved] has the new ids of transactions whose files are now read in another way.
  Decisions(ChangeStore store, {Map<String, String> moved = const {}}) {
    for (final Item(:id, :fields) in store.all(kind)) {
      if (fields case {
        'entries': [final String a, final String b],
        'same': final bool same,
        'said': final String said,
      }) {
        final x = moved[a] ?? a, y = moved[b] ?? b, isMoved = (x, y) != (a, b);
        if (isMoved) changes.add(Change(kind, id, const {'deleted': true}));
        // There can be one about the new ids already.
        if (_all[_key(x, y)] case (_, final other) when other.compareTo(said) > 0) continue;
        _all[_key(x, y)] = (same, said);
        if (isMoved) changes.add(saying(x, y, same: same, said: said));
      }
    }
  }

  final _all = <(String, String), (bool same, String said)>{};

  /// What has to be saved.
  final changes = <Change>[];

  /// The pairs that are the same, the newest first, with the id that tells when somebody said so.
  late final List<(String, String, String said)> same = _those(same: true);

  /// The pairs that aren't.
  late final List<(String, String, String said)> apart = _those(same: false);

  List<(String, String, String)> _those({required bool same}) => [
    for (final MapEntry(key: (a, b), value: (isSame, said)) in _all.entries)
      if (isSame == same) (a, b, said),
  ]..sort((a, b) => b.$3.compareTo(a.$3));

  /// The id of what was said last. Null if nothing was.
  String? get last => _all.values
      .map((said) => said.$2)
      .fold(null, (last, said) => last == null || said.compareTo(last) > 0 ? said : last);

  /// When somebody said that these aren't the same. Null if that isn't the last word.
  String? apartSince(String a, String b) => switch (_all[_key(a, b)]) {
    (false, final said) => said,
    _ => null,
  };

  /// Adds what a person says now, as in [saying]. Call it before [same] and [apart].
  void add(String a, String b, {required bool same, required String said}) {
    _all[_key(a, b)] = (same, said);
    changes.add(saying(a, b, same: same, said: said));
  }

  /// The change that saves what a person says. [said] is a new id, which tells when that was.
  static Change saying(String a, String b, {required bool same, required String said}) {
    final entries = [a, b]..sort();
    return Change(kind, IdMaker.of([kind, ...entries]), {
      'entries': entries,
      'same': same,
      'said': said,
      'deleted': null,
    });
  }

  static (String, String) _key(String a, String b) => a.compareTo(b) < 0 ? (a, b) : (b, a);
}

/// A detail of an exported entry with the ids of those that it isn't the same as.
///
/// Without it, a ledger made from the export could match them again and count two payments once.
/// What a person said is the same needs nothing: a transfer has its link, and a row has what was
/// entered for it.
const _apartKey = 'fin-not-same-as';

Transaction withApart(Transaction entry, Iterable<String> ids) =>
    changed(entry, meta: {...entry.head.meta, _apartKey: TextValue(ids.join(' '))});

/// An entry from a file without that detail, and the ids in it.
(Entry, List<String>) takeApart(Entry entry) {
  if (entry is! Transaction) return (entry, const []);
  if (entry.head.meta[_apartKey] case TextValue(:final text)) {
    final ids = [...text.split(' ').where(IdMaker.isId)];
    return (changed(entry, meta: {...entry.head.meta}..remove(_apartKey)), ids);
  }
  return (entry, const []);
}
