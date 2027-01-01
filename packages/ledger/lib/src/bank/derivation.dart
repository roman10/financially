import '../change_store.dart';
import '../model.dart';

/// The version of how entries are worked out from bank files.
///
/// Raise it by one in every release that would save anything else than the release before it for the
/// same files, entries and decisions, however small: another text, flag, day, amount or id, one entry
/// more or less, another match. That is about all that `Ledger.settle` saves, so about the rows that
/// are taken for the same one and the names of accounts too, and not only about `Workings`. It is not
/// about what is only shown, such as problems and questions, or about how a file is read, because
/// what was read is saved.
///
/// Without that, two devices with different releases would each put back their own entries at every
/// sync, for ever. `derived_test.dart` fails when it is forgotten.
const currentDerivation = 2;

/// How entries are worked out. Only tests need another than [thisDerivation], to act as another
/// release: with another [number], and with [rework], which changes what was worked out from the
/// files, by the id of the entry.
typedef Derivation = ({int number, void Function(Map<String, Entry> entries)? rework});

const Derivation thisDerivation = (number: currentDerivation, rework: null);

/// The versions that have worked on a ledger, as far as they are above 1.
///
/// Each is an item of its own, with the number as its id, and it counts even if it was deleted. So
/// neither an undo nor a change that arrives late can bring back an older version.
abstract final class Derivations {
  static const kind = 'derivation';

  /// The highest version that has ever saved what it worked out.
  static int highest(ChangeStore store) {
    var highest = 1;
    for (final Item(:id) in store.all(kind, evenDeleted: true)) {
      // Whatever else a device sends is no version, and must not keep the ledger from opening.
      final number = _number.hasMatch(id) ? int.tryParse(id) : null;
      if (number != null && number > highest) highest = number;
    }
    return highest;
  }

  static final _number = RegExp(r'^[1-9][0-9]*$');

  /// The same on every device, so that it makes no difference who was first.
  static Change saying(int number) => Change(kind, '$number', const {'used': true});
}

/// Nothing was saved because a newer version of the app has worked out the entries in this ledger, and
/// this one could only do it in its own, older way.
class OutdatedException extends FormatException {
  const OutdatedException()
    : super(
        'Nothing was saved because a newer version of Pursefolk has worked on this ledger, so update '
        'the app first.',
      );
}
