import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../ledger/ledger_model.dart';
import '../ledger/ledgers.dart';
import '../ledger/sorting.dart';
import '../shell/toasts.dart' show logDetails;
import 'take_files.dart';

/// The other ledgers of this device, for files that belong to one of them.
abstract interface class LedgersBeside {
  /// Whether there are any.
  bool get isMany;

  /// All of them, with [current].
  List<NamedLedger> get ledgers;

  /// The one that is open.
  NamedLedger? get current;

  /// Asks a [ledger] that isn't open. Null if nothing can be put into it now.
  Future<T?> askBeside<T>(NamedLedger ledger, LedgerQuery<T> query);

  /// Makes [change] in [ledger], which isn't open: files that were read, or accounts that were said.
  Future<SavedBeside> save(NamedLedger ledger, LedgerChange<ImportReport> change);
}

/// What was saved in a ledger that isn't open.
class SavedBeside {
  const SavedBeside(this.ledger, this.report, {this.accounts = const []});
  final NamedLedger ledger;
  final ImportReport report;

  /// Those in the files, where that is shown without opening the ledger.
  final List<AccountInFiles> accounts;
}

/// What a person has just said more about: some of [ImportReport.asked], of [ImportReport.locked], or of
/// [ImportReport.tables].
class AnsweredFiles {
  const AnsweredFiles({this.asked = const [], this.locked = const [], this.tables = const []});
  final List<AccountAsked> asked;
  final List<LockedFile> locked;

  /// Those that were read with a new format, or tried with it.
  final List<TableFile> tables;

  /// Whether [layout] is one of them. One answer is for all of its files.
  bool has(LayoutAsked layout) => layout.tables.any(tables.contains);

  /// [report] with what [next] did, and with what is still to be asked in both: every device goes by
  /// this.
  ImportReport left(ImportReport report, ImportReport? next) {
    final rest = report.asking(
      asked: [...report.asked.where((of) => !asked.contains(of))],
      locked: [...report.locked.where((of) => !locked.contains(of))],
      layouts: [...report.layouts.where((of) => !has(of))],
      left: [...report.left.where((of) => !tables.contains(of.table))],
    );
    if (next == null) return rest;
    return rest
        .and(next)
        .asking(
          asked: [...rest.asked, ...next.asked],
          locked: [...rest.locked, ...next.locked],
          layouts: [...rest.layouts, ...next.layouts],
        );
  }
}

/// What came of an import that is over.
class ImportEnded {
  const ImportEnded({
    this.report,
    this.saved = const [],
    this.troubles = const [],
    this.isRefused = false,
    this.hasFailed = false,
  }) : isCancelled = false;

  /// The person stopped it before anything was saved.
  const ImportEnded.cancelled()
    : report = null,
      saved = const [],
      troubles = const [],
      isRefused = true,
      hasFailed = false,
      isCancelled = true;

  /// Whether what the person answered needs no other answer. If nothing could be saved, it does, and
  /// also if they cancelled that.
  bool get isSettled =>
      !isCancelled && isRefused || !hasFailed && (report != null || saved.isNotEmpty);

  /// Of the open ledger. Null if nothing was for it, or if it [hasFailed].
  final ImportReport? report;

  /// Whether it couldn't be read, or saved in the open ledger. Why was said already.
  final bool hasFailed;

  /// What was saved in other ledgers.
  final List<SavedBeside> saved;

  /// Why nothing was added to others, in plain sentences.
  final List<String> troubles;

  /// Whether the person said that none of it is to be imported.
  final bool isRefused;

  /// Whether they stopped it while it was read, so that all is as it was before. It [isRefused] too.
  final bool isCancelled;

  /// This one with what [next] did after it, once a person had said which accounts some files are of.
  ImportEnded and(ImportEnded next) => ImportEnded(
    report: switch ((report, next.report)) {
      (final report?, final next?) => report.and(next),
      (final report, final next) => report ?? next,
    },
    saved: [
      for (final SavedBeside(:ledger, :report, :accounts) in saved)
        switch (next.saved.where((of) => of.ledger.id == ledger.id).firstOrNull) {
          null => SavedBeside(ledger, report, accounts: accounts),
          final next => SavedBeside(
            ledger,
            report.and(next.report),
            accounts: [
              for (final account in accounts)
                if (next.accounts.every((of) => of.title != account.title)) account,
              ...next.accounts,
            ],
          ),
        },
      ...next.saved.where((of) => saved.every((before) => before.ledger.id != of.ledger.id)),
    ],
    troubles: [...troubles, ...next.troubles],
  );

  /// This one with more [files] that nothing was taken from.
  ImportEnded leaving(List<FileLeft> files) => switch (report) {
    null => this,
    final report => ImportEnded(
      report: report.asking(
        asked: report.asked,
        locked: report.locked,
        layouts: const [],
        left: [...report.left, ...files],
      ),
      saved: saved,
      troubles: troubles,
    ),
  };

  /// In a few words for each of the other ledgers.
  List<String> get elsewhere => [
    for (final SavedBeside(:ledger, :report) in saved) '${ledger.title}: ${report.text}',
    ...troubles,
  ];
}

/// Reads files, asks which ledger they are for if it can't tell, and saves them there. The same for
/// every device. Each decides itself where it shows that, in the methods that begin with `on`.
abstract class ImportFlow extends ChangeNotifier {
  ImportFlow(this.ledger, {this.beside});

  /// The one that is open.
  final LedgerModel ledger;

  /// Null where there is only one ledger.
  final LedgersBeside? beside;

  /// Of the import that runs. Null if none does.
  ImportProgress? get progress => _progress;
  ImportProgress? _progress;

  /// Whether [cancel] still stops the import that runs. Not once all is read, because after that the
  /// person is asked, or it is saved, which is never left half done.
  bool get canCancel => _cancellation != null && !_cancellation!.isCancelled;

  /// Null if it is too late.
  Cancellation? _cancellation;

  /// Stops the import that runs after the file that is being read. Nothing of it is saved. Does nothing
  /// if it is too late.
  void cancel() {
    if (!canCancel) return;
    _cancellation!.cancel();
    notifyListeners();
  }

  /// What the person has to say or confirm before the import goes on. Nothing is saved yet.
  Sorting? get question => _question;
  Sorting? _question;
  Completer<Map<FilesTogether, NamedLedger>?>? _answered;

  /// What came of the last import, for whoever waited for it.
  ImportEnded? get ended => _ended;
  ImportEnded? _ended;
  bool _isDisposed = false, _isFinishing = false;

  /// Until the import that runs is over.
  Completer<void>? _running;

  /// Whether the person is still asked for the password of [files], and hasn't left them out meanwhile.
  @protected
  bool isAskedAbout(List<LockedFile> files);

  /// What a person had to say about files of an import before, if that is what runs now.
  @protected
  AnsweredFiles? get answering => _answering;
  AnsweredFiles? _answering;

  /// Waits for the import that runs, because its files can be gone afterwards. Call it before the ledger
  /// is closed. Whatever the person would still have to say isn't imported.
  Future<void> finish() async {
    _isFinishing = true;
    sortInto(null);
    // One can begin at the end of another.
    while (_running != null) {
      await _running!.future;
    }
    _isFinishing = false;
  }

  /// Whether the person confirms it if files go to another ledger that has their account already.
  @protected
  bool get confirmsOthers => true;

  /// Does [save], which puts files into the open ledger.
  @protected
  Future<T> whileSaving<T>(Future<T> Function() save) => save();

  /// An import begins. Listeners hear of it after this.
  @protected
  void onBegun();

  /// The person has to say something first, see [question]. Listeners hear of it after this.
  @protected
  void onAsked() {}

  /// Something is to be imported while another import still runs, and isn't.
  @protected
  void onBusy();

  /// The import is over. Listeners hear of it after this.
  @protected
  void onEnded(ImportEnded ended);

  /// The import is over, and listeners have heard of it.
  @protected
  void onAllTold(ImportEnded ended) {}

  /// Something went wrong before anything was saved.
  @protected
  void onTrouble(LedgerTrouble trouble);

  /// Imports [files], and deletes the copies among them as soon as they were read.
  Future<void> take(TakenFiles files) async {
    try {
      if (files.paths.isEmpty) return;
      await _import(
        ReadFiles(files.paths, areApart: files.areApart),
        onRead: (read) {
          // A Beancount file is read again when it is saved.
          if (read.together.every((of) => of.beancount == null)) files.deleteCopies();
        },
      );
    } finally {
      files.deleteCopies();
    }
  }

  /// Imports the files of [ImportReport.asked], now that a person has said which accounts they are of.
  /// They go into the open ledger, or into [other].
  Future<void> answer(List<(AccountAsked, String)> answers, {NamedLedger? other}) async {
    if (!_begin(AnsweredFiles(asked: [for (final (asked, _) in answers) asked]))) return;
    final change = SaveAnswered(answers);
    if (other == null) return _save(change);
    final saved = <SavedBeside>[], troubles = <String>[];
    await _saveBeside(other, change, saved, troubles);
    if (!_isDisposed) _end(ImportEnded(saved: saved, troubles: troubles));
  }

  /// Imports those of [ImportReport.locked] in [files] that [password] opens. False if it opens none.
  Future<bool> unlock(List<LockedFile> files, String password) async {
    final List<bool> opens;
    try {
      opens = await ledger.ask(OpensWithQuery(files, password));
    } on LedgerTrouble catch (trouble) {
      if (!_isDisposed) onTrouble(trouble);
      return true;
    }
    if (_isDisposed || !isAskedAbout(files)) return true;
    final opened = [
      for (final (i, file) in files.indexed)
        if (opens[i]) file,
    ];
    if (opened.isEmpty) return false;
    unawaited(
      _import(ReadFiles.unlocking(opened, password), answering: AnsweredFiles(locked: opened)),
    );
    return true;
  }

  /// Keeps the format that a person made by labelling the columns of [file], and imports it with that,
  /// and those of [others] with the same layout. [isAsked] is whether they are of the last import, whose
  /// other files then stay as they are.
  Future<void> keepFormat(
    TableFile file,
    Labels labels, {
    List<TableFile> others = const [],
    bool isAsked = false,
  }) => _import(
    ReadFiles.keeping(KeepFormat(file, labels, others: others)),
    answering: isAsked ? AnsweredFiles(tables: [file, ...others]) : null,
  );

  /// Imports the files of one of [ImportReport.layouts], now that a person has said what is right for
  /// them.
  Future<void> keepLayout(LayoutAsked asked, Labels labels) {
    final others = [...asked.tables], file = others.removeAt(asked.from);
    return keepFormat(file, labels, others: others, isAsked: true);
  }

  /// Says which ledger the files of [question] go to. Null if none of them is to be imported.
  void sortInto(Map<FilesTogether, NamedLedger>? ledgers) {
    if (!(_answered?.isCompleted ?? true)) _answered!.complete(ledgers);
  }

  Future<void> _import(
    ReadFiles change, {
    void Function(FilesRead read)? onRead,
    AnsweredFiles? answering,
  }) async {
    final cancellation = Cancellation();
    if (!_begin(answering, cancellation)) return;
    final beside = (this.beside?.isMany ?? false) ? this.beside : null;
    var read = await ledger.change(change, onTold: _onTold, cancellation: cancellation);
    final kept = read?.kept;
    if (read != null) onRead?.call(read);
    if (_isDisposed) return;
    if (read != null && beside != null && read.unread.isNotEmpty && !cancellation.isCancelled) {
      read = await _readAgain(read, beside, cancellation);
      if (_isDisposed) return;
    }
    Sorting? sorting;
    if (read != null && beside != null && !cancellation.isCancelled) {
      sorting = await _sort(read, beside, cancellation);
      if (_isDisposed) return;
    }
    if (cancellation.isCancelled) return _endCancelled(kept);
    if (read == null || beside != null && sorting == null) {
      return _end(const ImportEnded(hasFailed: true));
    }
    // Nothing is waited for between looking whether it is cancelled and this.
    _cancellation = null;
    notifyListeners();
    await (sorting == null ? _save(SaveFiles(read)) : _saveSorted(read, sorting));
  }

  /// [kept] is the format that was kept for it, if there is one.
  Future<void> _endCancelled(String? kept) async {
    if (kept != null) {
      try {
        await ledger.make(ForgetFormat(kept));
      } on LedgerTrouble catch (trouble) {
        logDetails(trouble);
      }
      if (_isDisposed) return;
    }
    _end(const ImportEnded.cancelled());
  }

  /// With the passwords and formats of the other ledgers, because the files can belong to one of them.
  /// Null if that failed, or was cancelled.
  Future<FilesRead?> _readAgain(
    FilesRead read,
    LedgersBeside beside,
    Cancellation cancellation,
  ) async {
    final others = <KnownFromFiles>[];
    for (final other in beside.ledgers) {
      if (other.id == beside.current?.id) continue;
      try {
        if (await beside.askBeside(other, const KnownFromFilesQuery()) case final known?) {
          others.add(known);
        }
      } catch (e, stack) {
        // Then the person is asked.
        logDetails(LedgerTrouble.from(e, stack));
      }
      if (_isDisposed || cancellation.isCancelled) return null;
    }
    return others.every((of) => of.formats.isEmpty && of.passwords.isEmpty)
        ? read
        : await ledger.change(
            ReadFiles.again(read, others),
            onTold: _onTold,
            cancellation: cancellation,
          );
  }

  /// Finds the ledger that each file belongs to. Null if that failed.
  Future<Sorting?> _sort(FilesRead read, LedgersBeside beside, Cancellation cancellation) async {
    try {
      return await Sorting.among(
        read.together,
        open: ledger,
        current: beside.current!,
        ledgers: beside.ledgers,
        ask: beside.askBeside,
      );
    } on LedgerTrouble catch (trouble) {
      if (!_isDisposed && !cancellation.isCancelled) onTrouble(trouble);
      return null;
    }
  }

  /// Each file goes to the ledger it belongs to, once the person has said what only they know.
  Future<void> _saveSorted(FilesRead read, Sorting sorting) async {
    var into = {
      for (final FilesFor(:files, :ledger) in sorting.files) files: ledger ?? sorting.current,
    };
    if (confirmsOthers ? sorting.isAsked : sorting.isUnsure) {
      if (_isFinishing) return _end(const ImportEnded(isRefused: true));
      _question = sorting;
      final answered = _answered = Completer();
      onAsked();
      notifyListeners();
      final said = await answered.future;
      if (_isDisposed) return;
      _question = null;
      if (said == null) return _end(const ImportEnded(isRefused: true));
      into = said;
      notifyListeners();
    }

    final saved = <SavedBeside>[], troubles = <String>[], here = <FilesTogether>[];
    for (final ledger in sorting.ledgers) {
      final its = [
        for (final files in read.together)
          if (into[files]?.id == ledger.id) files,
      ];
      if (ledger.id == sorting.current.id) {
        here.addAll(its);
      } else if (its.isNotEmpty) {
        await _saveBeside(ledger, SaveFiles(read.only(its)), saved, troubles);
        if (_isDisposed) return;
      }
    }
    if (here.isEmpty && read.isAllRead && into.isNotEmpty) {
      return _end(ImportEnded(saved: saved, troubles: troubles));
    }
    await _save(
      SaveFiles(
        read.but(here),
        elsewhere: saved.fold(0, (sum, of) => sum + of.report.taken.length),
      ),
      saved: saved,
      troubles: troubles,
    );
  }

  /// Adds what came of it to [saved], or why it couldn't be done to [troubles].
  Future<void> _saveBeside(
    NamedLedger other,
    LedgerChange<ImportReport> change,
    List<SavedBeside> saved,
    List<String> troubles,
  ) async {
    try {
      saved.add(await beside!.save(other, change));
    } catch (e, stack) {
      final trouble = LedgerTrouble.from(e, stack);
      logDetails(trouble);
      troubles.add('Nothing was added to ${other.title}. ${trouble.message}');
    }
  }

  /// Saves what belongs to the open ledger, which is the last part of every import.
  Future<void> _save(
    LedgerChange<ImportReport> change, {
    List<SavedBeside> saved = const [],
    List<String> troubles = const [],
  }) async {
    final report = await whileSaving(() => ledger.change(change, onTold: _onTold));
    if (_isDisposed) return;
    _end(ImportEnded(report: report, saved: saved, troubles: troubles, hasFailed: report == null));
  }

  /// Without a [cancellation], it can't be cancelled.
  bool _begin(AnsweredFiles? answering, [Cancellation? cancellation]) {
    if (_progress != null) {
      onBusy();
      return false;
    }
    _progress = const ImportProgress(0, 0, '');
    _running = Completer();
    _answering = answering;
    _cancellation = cancellation;
    onBegun();
    notifyListeners();
    return true;
  }

  void _onTold(Object progress) {
    if (_isDisposed) return;
    _progress = progress as ImportProgress;
    notifyListeners();
  }

  void _end(ImportEnded ended) {
    _progress = null;
    _cancellation = null;
    _running?.complete();
    _running = null;
    _ended = ended;
    onEnded(ended);
    _answering = null;
    notifyListeners();
    if (!_isDisposed) onAllTold(ended);
  }

  @override
  void dispose() {
    _isDisposed = true;
    sortInto(null);
    _running?.complete();
    _running = null;
    super.dispose();
  }
}
