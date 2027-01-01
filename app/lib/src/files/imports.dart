import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../ledger/ledger_switcher.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import 'import_flow.dart';

/// The import that runs in the window of the Mac, and what came of the last one. The Files screen
/// shows both. Get it with [of].
class Imports extends ImportFlow {
  Imports(super.ledger, this._places, this._toasts, {this.switcher}) : super(beside: switcher);
  final Places _places;
  final Toasts _toasts;

  /// Those of the window that [context] is in.
  static Imports of(BuildContext context) => App.of(context).imports as Imports;

  /// For files that belong to other ledgers. Null where there is only one.
  final LedgerSwitcher? switcher;

  /// Until the next import, or until the app is closed.
  ImportReport? get report => _report;
  ImportReport? _report;

  /// Whether the Files screen shows [report] while no file is chosen there.
  bool get isReportOpen => _isReportOpen && _report != null;
  bool _isReportOpen = false;

  /// Whether the last import left nothing to see here.
  bool _isNothingLeft = false;

  @override
  bool isAskedAbout(List<LockedFile> files) =>
      files.every(_report?.locked.contains ?? (_) => false);

  /// Keeps what a person said about the columns of [file], and imports it, and any others of [report] that
  /// have the same ones.
  Future<void> keepLabels(TableFile file, Labels labels) {
    final waiting = [...?_report?.tables], isAsked = waiting.remove(file);
    return keepFormat(file, labels, others: isAsked ? waiting : const [], isAsked: isAsked);
  }

  /// Shows [report], of files that were saved here while another ledger was open.
  void showReport(ImportReport report) {
    _report = report;
    _isReportOpen = true;
    _places.open(const FilesPlace());
    notifyListeners();
  }

  void openReport() {
    _isReportOpen = true;
    notifyListeners();
  }

  void closeReport() {
    _isReportOpen = false;
    notifyListeners();
  }

  bool _isTakingBack = false;

  /// Takes everything of [report] out of the ledger again.
  Future<void> takeBack(ImportReport report) async {
    if (_isTakingBack) return;
    _isTakingBack = true;
    try {
      final isDone = await ledger.takeBackAll(report.batches);
      // Nobody has to add the others to it any more.
      if (isDone && report.notIn.isNotEmpty) await ledger.change(ForgetNotIn(report.notIn));
    } finally {
      _isTakingBack = false;
    }
  }

  @override
  void onBegun() {
    // What was said before can be about another ledger than these files.
    if ((switcher?.isMany ?? false) && !(_toasts.shown?.stays ?? false)) _toasts.dismiss();
    // An answer is given there already.
    const page = FilesPlace();
    // Whoever cancels it wants their labels back.
    final isLabelling = switch (_places.current) {
      FilesPlace(toLabel: _?) => true,
      _ => false,
    };
    answering == null || isLabelling ? _places.open(page) : _places.replace(page);
  }

  @override
  void onBusy() =>
      _toasts.show('The files before are still being read. Drop these again after that');

  @override
  void onTrouble(LedgerTrouble trouble) => _toasts.trouble(trouble);

  @override
  void onEnded(ImportEnded ended) {
    final answered = answering, before = _report;
    var report = ended.report;
    _isNothingLeft = report == null && !ended.hasFailed;
    if (answered != null && before != null) {
      _isNothingLeft = false;
      // Why is said, and the question stays.
      if (!ended.isSettled) return;
      report = answered.left(before, report);
      if (report.isEmpty && !report.isAsking && ended.report == null) {
        _isNothingLeft = true;
        _report = report = null;
      }
    }
    if (report == null) return;
    _report = report;
    // One file that was read is there to look at. More of them, or trouble, need a few words.
    final isSettled = report.left.isEmpty && !report.isAsking && !report.isFirst;
    final only = isSettled ? report.taken.singleOrNull : null;
    _isReportOpen = only?.id == null || only!.notes.isNotEmpty;
    if (_places.current case FilesPlace(fileId: null)) {
      // The report says it all, and can be taken back itself.
      _isReportOpen ? _toasts.dismiss() : _places.replace(FilesPlace(fileId: only!.id));
    }
  }

  @override
  void onAllTold(ImportEnded ended) {
    final ImportEnded(:saved, :troubles, :elsewhere, :hasFailed) = ended;
    if (_isNothingLeft) _goBack();
    if (ended.isRefused) return _toasts.show('Nothing was added');
    if (troubles.isNotEmpty) {
      return _toasts.trouble(
        LedgerTrouble([...troubles, ...elsewhere.take(saved.length)].join(' ')),
      );
    }
    // Why it failed here has to be seen first.
    if (saved.isEmpty || hasFailed) return;
    _toasts.show(elsewhere.join('. '), [
      if (saved.any((of) => of.report.batches.isNotEmpty))
        ('Undo', () => unawaited(switcher!.takeBack(saved))),
      if (saved case [SavedBeside(:final ledger)])
        ('Open ${ledger.title}', () => switcher!.open(ledger)),
    ]);
  }

  /// To where the person was before there was an import, if there is nothing of it to see.
  void _goBack() {
    if (_places.current case FilesPlace(fileId: null, toLabel: null)) _places.back();
  }
}
