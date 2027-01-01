import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../files/import_flow.dart';
import '../files/take_files.dart';
import '../ledger/ledgers.dart';
import '../ledger/sorting.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import 'phone_ledgers.dart';
import 'phone_sync.dart';

/// Something about files that nobody but the person knows. They aren't added before it is said.
sealed class ToSay {
  const ToSay();

  /// Of the files.
  int get count;
}

/// Which account they are of.
class AccountToSay extends ToSay {
  const AccountToSay(this.asked, {this.ledger});
  final AccountAsked asked;

  /// The one that they are to go to. Null for the one on screen.
  final NamedLedger? ledger;

  @override
  int get count => asked.files.length;
}

/// What opens them.
class PasswordToSay extends ToSay {
  const PasswordToSay(this.files);
  final List<LockedFile> files;

  @override
  int get count => files.length;
}

/// Whether what the app makes of their layout is right.
class LayoutToSay extends ToSay {
  const LayoutToSay(this.asked);
  final LayoutAsked asked;

  @override
  int get count => asked.files.length;
}

/// The import that runs on a phone, and what came of the last one. `ImportPage` shows both, and asks one
/// thing at a time. Get it with [of].
///
/// Other files wait until that is over, because another app can hand them over at any moment.
class PhoneImports extends ImportFlow {
  PhoneImports(
    super.ledger,
    this._places,
    this._toasts, {
    required this.sync,
    required this.pickFiles,
    this.phones,
  }) : super(beside: phones) {
    _places.addListener(_follow);
  }
  final Places _places;
  final Toasts _toasts;
  final PhoneSync? sync;
  final PhoneLedgers? phones;

  /// Asks for files as the phone does it. Nothing if the person changed their mind.
  final Future<TakenFiles> Function() pickFiles;

  static PhoneImports of(BuildContext context) => App.of(context).imports as PhoneImports;

  /// What came of the last import while its page is open, with what was answered since.
  ImportEnded? get result => _result;
  ImportEnded? _result;

  /// How many files of that the phone couldn't get from the app that has them.
  int get failed => _failed;
  int _failed = 0;

  /// [result] and [failed] before the import that runs, for if it is cancelled.
  (ImportEnded?, int) _before = (null, 0);

  /// The next thing that the person has to say. See [filesToSort] for the one that comes before it.
  ToSay? get toSay => _toSay.firstOrNull;
  final _toSay = <ToSay>[];

  /// The next of the files that wait for the person to say which ledger they are for.
  FilesTogether? get filesToSort => question?.files
      .where((of) => of.ledger == null && !_sorted.containsKey(of.files))
      .firstOrNull
      ?.files;

  /// Null for those that aren't to be added.
  final _sorted = <FilesTogether, NamedLedger?>{};

  final _waiting = <TakenFiles>[];
  bool _isInstead = false, _isMore = false, _wasOpen = false, _isDisposed = false;

  bool get _isOpen => _places.trail.any((place) => place is FilesPlace && place.isImport);

  /// Lets the person choose files on this phone, and imports them. [isInstead] is whether nobody wants
  /// to come back to the page on screen.
  Future<void> choose({bool isInstead = false}) async {
    final from = _places.current;
    try {
      final files = await pickFiles();
      if (_isDisposed) return files.deleteCopies();
      _isInstead = isInstead && _places.current == from;
      await take(files);
    } catch (e, stack) {
      logDetails(LedgerTrouble.from(e, stack));
      if (!_isDisposed) _toasts.trouble(const LedgerTrouble(_notChosen));
    }
  }

  static const _notChosen =
      'Your phone couldn’t get these files. Try them one at a time, or save them on the phone first.';

  @override
  Future<void> take(TakenFiles files) async {
    if (files.paths.isEmpty) {
      if (files.failed > 0) _toasts.trouble(const LedgerTrouble(_notChosen));
      return;
    }
    if (progress == null && _toSay.isEmpty) {
      final import = super.take(files);
      _failed += files.failed;
      return import;
    }
    _isInstead = false;
    _waiting.add(files);
  }

  /// Goes on with files that came meanwhile, all of them together. What comes of them is added to
  /// [result].
  void _goOn() {
    if (_isDisposed || _waiting.isEmpty || progress != null || _toSay.isNotEmpty) return;
    final next = TakenFiles.copied([
      for (final files in _waiting) ...files.paths,
    ], failed: _waiting.fold(0, (sum, of) => sum + of.failed));
    _waiting.clear();
    _isMore = true;
    unawaited(take(next));
  }

  // ---- What the person says

  /// Sorts [filesToSort] into [ledger], or leaves them out if that is null.
  void sayLedger(NamedLedger? ledger) {
    final files = filesToSort, sorting = question;
    if (files == null || sorting == null) return;
    _sorted[files] = ledger;
    if (filesToSort != null) return notifyListeners();
    final into = {
      for (final FilesFor(:files, :ledger) in sorting.files) files: ?(ledger ?? _sorted[files]),
    };
    sortInto(into.isEmpty ? null : into);
  }

  /// Says that [said], if that is still what is asked, is [account]: the label of a known one, or the
  /// name of another.
  Future<void> sayAccount(AccountToSay said, String account) async {
    if (said != toSay || progress != null) return;
    await answer([(said.asked, account)], other: said.ledger);
  }

  /// Opens the files of [said], if that is still what is asked. False if [password] opens none. Those
  /// that need another are asked about again.
  Future<bool> sayPassword(PasswordToSay said, String password) async =>
      said != toSay || progress != null || await unlock(said.files, password);

  /// Imports the files of [said], if that is still what is asked, now that the person has said that
  /// [labels] are right for them.
  Future<void> sayLayout(LayoutToSay said, Labels labels) async {
    if (said != toSay || progress != null) return;
    await keepLayout(said.asked, labels);
  }

  /// Leaves the files of [said] out, if that is still what is asked.
  void leaveOut(ToSay said) {
    if (said != toSay || progress != null) return;
    _toSay.remove(said);
    // Those can still be read on a computer, and the result says so.
    if (said case LayoutToSay(:final asked)) _result = _result?.leaving(asked.files);
    // There is nothing to show if that was all.
    if (_toSay.isEmpty && !_hasSomething) {
      _toasts.show('Nothing was added');
      return done();
    }
    notifyListeners();
    _goOn();
  }

  /// Takes what [answered] is about off the list. Files that need another password stay.
  void _settle(AnsweredFiles answered) {
    final left = [
      for (final toSay in _toSay)
        switch (toSay) {
          AccountToSay(:final asked) => answered.asked.contains(asked) ? null : toSay,
          LayoutToSay(:final asked) => answered.has(asked) ? null : toSay,
          PasswordToSay(:final files) => switch ([
            ...files.where((file) => !answered.locked.contains(file)),
          ]) {
            [] => null,
            final left => left.length == files.length ? toSay : PasswordToSay(left),
          },
        },
    ];
    _toSay
      ..clear()
      ..addAll(left.nonNulls);
  }

  @override
  bool isAskedAbout(List<LockedFile> files) => switch (toSay) {
    PasswordToSay(files: final asked) => files.every(asked.contains),
    _ => false,
  };

  bool get _hasSomething => switch (_result) {
    ImportEnded(:final report, :final saved, :final troubles) =>
      troubles.isNotEmpty ||
          (report != null && (report.taken.isNotEmpty || report.left.isNotEmpty)) ||
          saved.any((of) => of.report.taken.isNotEmpty),
    null => false,
  };

  bool _isTakingBack = false;

  /// Takes everything of [result] out again, and closes its page.
  Future<void> takeBack() async {
    final result = _result;
    if (result == null || _isTakingBack) return;
    _isTakingBack = true;
    try {
      final isDone = await ledger.takeBackAll(
        result.report?.batches ?? const [],
        others: [
          for (final SavedBeside(:ledger, :report) in result.saved)
            if (report.batches.isNotEmpty) () => phones!.takeBack(ledger.id, report.batches),
        ],
      );
      final notIn = result.report?.notIn ?? const [];
      if (isDone && notIn.isNotEmpty) await ledger.change(ForgetNotIn(notIn));
      if (isDone && _result == result) done();
    } finally {
      _isTakingBack = false;
    }
  }

  /// Closes the page of the import.
  void done() {
    if (_places.current case FilesPlace(isImport: true)) _places.back();
  }

  /// Leaving that page is an answer too.
  void _follow() {
    final wasOpen = _wasOpen;
    _wasOpen = _isOpen;
    if (!wasOpen || _wasOpen) return;
    _result = null;
    _before = (null, 0);
    // What was just answered is being added.
    if (answering case final answered?) _settle(answered);
    final left = _toSay.fold(0, (sum, of) => sum + of.count);
    // Without its page nobody could answer the rest, and other files would wait for that.
    _toSay.clear();
    if (left > 0) _sayLeft(left);
    if (question != null) return sortInto(null);
    // Not while the page before is only just coming back.
    scheduleMicrotask(_goOn);
  }

  void _sayLeft(int files) =>
      _toasts.show('${counted(files, 'file wasn’t', 'files weren’t')} added');

  // ---- The import

  /// Sharing a file from another app says nothing about ledgers, so the one that has its account gets
  /// it. The result says which.
  @override
  bool get confirmsOthers => false;

  @override
  Future<T> whileSaving<T>(Future<T> Function() save) => sync?.addingFiles(save) ?? save();

  @override
  void onBegun() {
    _sorted.clear();
    if (answering != null) return;
    _before = (_result, _failed);
    if (!_isMore) {
      _result = null;
      _failed = 0;
    }
    if (!(_toasts.shown?.stays ?? false)) _toasts.dismiss();
    _show();
  }

  void _show() {
    final isInstead = _isInstead;
    _isInstead = false;
    if (_isOpen) return;
    const page = FilesPlace.import();
    isInstead ? _places.replace(page) : _places.open(page);
  }

  /// It may have been closed while the files were read.
  @override
  void onAsked() => _show();

  /// See [take].
  @override
  void onBusy() {}

  @override
  void onTrouble(LedgerTrouble trouble) => _toasts.trouble(trouble);

  @override
  void onEnded(ImportEnded ended) {
    final answered = answering;
    final before = answered != null || _isMore ? _result : null;
    _isMore = false;
    if (answered != null) {
      if (!ended.isSettled) {
        // Why is said, and the question stays.
        if (ended.troubles.isNotEmpty) _toasts.trouble(LedgerTrouble(ended.troubles.join(' ')));
        return;
      }
      _settle(answered);
    }
    if (ended.isCancelled) {
      final (result, failed) = _before;
      _result = result;
      _failed = failed;
    }
    if (ended.isRefused) return;
    _result = before == null ? ended : before.and(ended);
    _toSay.addAll([
      if (ended.report case ImportReport(:final locked) when locked.isNotEmpty)
        PasswordToSay(locked),
      for (final asked in ended.report?.asked ?? const <AccountAsked>[]) AccountToSay(asked),
      for (final SavedBeside(:ledger, :report) in ended.saved)
        for (final asked in report.asked) AccountToSay(asked, ledger: ledger),
      for (final asked in ended.report?.layouts ?? const <LayoutAsked>[]) LayoutToSay(asked),
    ]);
    if (!_isOpen) {
      // Only a message is enough for what went well.
      final isWell =
          ended.report != null &&
          ended.report!.left.isEmpty &&
          ended.saved.isEmpty &&
          ended.troubles.isEmpty &&
          _failed == 0;
      if (_toSay.isEmpty && (isWell || ended.hasFailed && !_hasSomething)) return;
      _show();
    }
    // The page says it.
    if (!ended.hasFailed) _toasts.dismiss();
  }

  @override
  void onAllTold(ImportEnded ended) {
    if (ended.isCancelled) {
      // What was there before stays on its page.
      if (_toSay.isEmpty && _result == null) done();
      _toasts.show('Nothing was added');
    } else if (ended.isRefused && _toSay.isEmpty && !_hasSomething) {
      done();
      _toasts.show('Nothing was added');
    }
    _goOn();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _places.removeListener(_follow);
    if (_waiting.isNotEmpty) _sayLeft(_waiting.fold(0, (sum, of) => sum + of.paths.length));
    for (final files in _waiting) {
      files.deleteCopies();
    }
    super.dispose();
  }
}
