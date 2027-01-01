import 'package:views/views.dart';

import '../shell/toasts.dart' show logDetails;
import 'ledger_model.dart';
import 'ledgers.dart';

/// Files that are about the same accounts, and the ledger they go to.
class FilesFor {
  const FilesFor(this.files, {this.ledger, this.isKnown = false});
  final FilesTogether files;

  /// Null if only the person can say it.
  final NamedLedger? ledger;

  /// Whether [ledger] has the account already.
  final bool isKnown;
}

/// Where the files of one import go, if there are several ledgers.
class Sorting {
  const Sorting(this.files, {required this.current, required this.ledgers, this.unseen = const []});

  /// Those that the person has to say something about are first, and those of [current] last.
  final List<FilesFor> files;
  final NamedLedger current;

  /// Those that files can go to, with [current].
  final List<NamedLedger> ledgers;

  /// Those that can't be opened now, so that nobody knows which accounts they have.
  final List<NamedLedger> unseen;

  /// Whether the person has to say or confirm where they go. Never if all of them belong to the
  /// ledger that is open.
  bool get isAsked => files.any((of) => of.ledger?.id != current.id);

  /// Whether nobody but the person can say where some of them go.
  bool get isUnsure => files.any((of) => of.ledger == null);

  /// The other ledger that all of the files belong to. Null if there is no such one.
  NamedLedger? get owner {
    final owner = files.firstOrNull?.ledger;
    return owner != null &&
            owner.id != current.id &&
            files.every((of) => of.isKnown && of.ledger?.id == owner.id)
        ? owner
        : null;
  }

  int get count => files.fold(0, (sum, of) => sum + of.files.count);

  /// Finds the ledgers that [files] belong to. [open] is the one of [current], and [ask] asks another
  /// one, or gives null if nothing can be put into it now.
  static Future<Sorting> among(
    List<FilesTogether> files, {
    required LedgerModel open,
    required NamedLedger current,
    required List<NamedLedger> ledgers,
    required Future<Belonging?> Function(NamedLedger ledger, BelongingQuery query) ask,
  }) async {
    final query = BelongingQuery(files), here = await open.ask(query);
    // Mostly nothing else has to be opened.
    if (here.known.every((isKnown) => isKnown ?? false)) {
      return Sorting.of(files, current: current, here: here);
    }
    final others = <NamedLedger, Belonging>{}, unseen = <NamedLedger>{};
    await Future.wait([
      for (final ledger in ledgers)
        if (ledger.id != current.id)
          () async {
            try {
              if (await ask(ledger, query) case final there?) others[ledger] = there;
            } catch (e, stack) {
              logDetails(LedgerTrouble.from(e, stack));
              unseen.add(ledger);
            }
          }(),
    ]);
    return Sorting.of(
      files,
      current: current,
      here: here,
      // In the order of the menu, not in the one in which they answered.
      others: [
        for (final ledger in ledgers)
          if (others[ledger] case final there?) (ledger, there),
      ],
      unseen: ledgers.where(unseen.contains).toList(),
    );
  }

  /// Works it out from what [current] and the [others] say of the accounts in [files]. An account
  /// that nobody has is asked about, unless [current] is still empty.
  static Sorting of(
    List<FilesTogether> files, {
    required NamedLedger current,
    required Belonging here,
    List<(NamedLedger, Belonging)> others = const [],
    List<NamedLedger> unseen = const [],
  }) {
    FilesFor sorted(int i) {
      if (here.known[i] ?? false) return FilesFor(files[i], ledger: current, isKnown: true);
      final owners = [
        for (final (ledger, there) in others)
          if (there.known[i] ?? false) ledger,
      ];
      if (owners.length == 1) return FilesFor(files[i], ledger: owners.single, isKnown: true);
      // Without a number it can be of any ledger that has something like it.
      final isLikeOther = others.any((other) => other.$2.known[i] != false);
      final isLikeHere = here.known[i] == null;
      return !isLikeOther && (isLikeHere || here.isEmpty)
          ? FilesFor(files[i], ledger: current, isKnown: isLikeHere)
          : FilesFor(files[i]);
    }

    int place(FilesFor of) => switch (of.ledger?.id) {
      null => 0,
      final id => id == current.id ? 2 : 1,
    };
    final all = [for (var i = 0; i < files.length; i++) sorted(i)];
    return Sorting(
      [for (var at = 0; at < 3; at++) ...all.where((of) => place(of) == at)],
      current: current,
      ledgers: [current, for (final (ledger, _) in others) ledger],
      unseen: unseen,
    );
  }
}
