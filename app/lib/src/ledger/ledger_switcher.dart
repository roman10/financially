import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../devices/desktop_host.dart';
import '../devices/sharing.dart';
import '../files/import_flow.dart';
import '../files/imports.dart';
import '../shell/toasts.dart';
import 'ledgers.dart';

/// Which of the person's ledgers is open, and what can be done with them. Get it with
/// `App.of(context).switcher`.
///
/// It only says which one is wanted. `Start` closes one and opens the other, because no two are ever
/// open at once.
class LedgerSwitcher extends ChangeNotifier implements LedgersBeside {
  LedgerSwitcher(this._ledgers, this._list, {required this.today, this.host})
    : _current = _list.current {
    unawaited(_tellHost());
  }
  final Ledgers _ledgers;

  /// Shares them with phones, whichever is open. Null if this version of the app doesn't.
  final DesktopHost? host;
  final Day Function() today;
  LedgerList _list;
  NamedLedger _current;

  /// The messages of the window, and the import that runs in it. `Start` sets both for each ledger.
  Toasts? toasts;
  Imports? get imports => _imports;
  Imports? _imports;
  set imports(Imports? imports) {
    _imports?.removeListener(_onImport);
    _imports = imports?..addListener(_onImport);
  }

  @override
  List<NamedLedger> get ledgers => _list.ledgers;
  List<NamedLedger> get removed => _list.removed;

  /// Whether there is anything to switch between. If not, nothing on screen speaks of others.
  @override
  bool get isMany => ledgers.length > 1;

  /// The one that is open, or is being opened.
  @override
  NamedLedger get current => _current;

  /// Whether [current] was made just now, so that nothing can be in it.
  bool get isNew => _made == _current.id;
  String? _made;

  /// The one that opens when the import is done.
  NamedLedger? get next => _next;
  NamedLedger? _next;

  bool get isImporting => _imports?.progress != null;

  /// Whether something lies over the window, so that nothing behind it can be used.
  bool get isSheetOpen => _sheets > 0;
  int _sheets = 0;

  bool _isClosed = false;

  Future<T> whileSheet<T>(Future<T> sheet) async {
    _sheets++;
    _tell();
    try {
      return await sheet;
    } finally {
      _sheets--;
      _tell();
    }
  }

  /// What the person has to know about a new ledger, by its id. It is said once that is open, because
  /// what came of an import would take its place before.
  (String id, String text)? _warning;

  /// Opens [ledger] now, or as soon as the import that runs is done.
  void open(NamedLedger ledger) => _open(ledger);

  /// With what is to be [said] there.
  void _open(NamedLedger ledger, {String? said}) {
    if (isImporting) {
      _next = ledger.id == _current.id ? null : ledger;
      return _tell();
    }
    _next = null;
    if (ledger.id != _current.id) {
      _current = ledger;
      // If this fails, only another one is opened the next time.
      unawaited(_ledgers.setCurrent(ledger.id).then(_know).onError<Object>(_log));
    }
    // This replaces [toasts], so what is said after it is still there once the ledger is open.
    _tell();
    if (_warning case (final id, final text)? when id == ledger.id) {
      _warning = null;
      toasts?.trouble(LedgerTrouble([?said, text].join('. ')));
    } else if (said != null) {
      toasts?.show(said);
    }
  }

  void _onImport() {
    final next = _next, ended = _imports?.ended;
    if (next == null || isImporting) return;
    _next = null;
    _tell();
    // Why it couldn't be done is on screen already.
    if (ended == null || ended.hasFailed) return;
    final ImportEnded(:report, :elsewhere) = ended;
    // It can still ask something from before what was answered last.
    if ((_imports!.report?.isAsking ?? false) || (report?.left.isNotEmpty ?? false)) {
      toasts?.show('${next.title} isn’t open yet, because this import needs you first', [
        ('Open ${next.title}', () => open(next)),
      ]);
      return;
    }
    final said = [if (report != null) '${_current.title}: ${report.text}', ...elsewhere];
    // After everybody else has heard of the import too.
    scheduleMicrotask(() {
      if (_isClosed || isImporting) return;
      _open(next, said: said.isEmpty ? 'Nothing was added' : said.join('. '));
    });
  }

  /// The phones that are paired with this Mac. None if they can't be known now.
  Future<List<PairedDevice>> phones() async {
    try {
      return await host?.devices() ?? const [];
    } catch (e, stack) {
      _log(e, stack);
      return const [];
    }
  }

  /// Makes another one and opens it. Throws a [LedgerTrouble] if it can't have this name.
  ///
  /// The [phones] with these ids get it too, as soon as there is something in it. If that can't be
  /// noted, the ledger is there all the same, so it is only said.
  Future<void> create(
    String name,
    LedgerKind kind, {
    Map<String, String> also = const {},
    Set<String> phones = const {},
  }) async {
    final made = await _ledgers.add(name, kind, also: also);
    if (phones.isNotEmpty) {
      try {
        await host!.promise(made.id, phones);
      } catch (e, stack) {
        _log(e, stack);
        _warning = (
          made.id,
          '${made.title} is made, but it won’t go to your phone by itself. Once there is something '
              'in it, choose it for the phone in Devices.',
        );
      }
    }
    _know(await _ledgers.read());
    _made = made.id;
    final isWaiting = isImporting;
    open(made);
    if (isWaiting) toasts?.show('${made.title} opens when this import is done');
  }

  Future<void> edit(Map<String, (String name, LedgerKind kind)> edited) async =>
      _know(await _ledgers.edit(edited));

  /// It can be put back for a while. If it is open, another one is opened.
  Future<void> remove(NamedLedger ledger) async {
    if (isImporting) {
      throw const LedgerTrouble('Files are still being imported. Remove the ledger after that.');
    }
    final list = await _ledgers.remove(ledger.id, today());
    _know(list);
    if (ledger.id == _current.id) open(ledgers.first);
    final goes = list.removed.firstWhere((other) => other.id == ledger.id).goes!;
    toasts?.show('${ledger.title} is removed. You can put it back until ${goes.near(today())}', [
      ('Undo', () => unawaited(putBack(ledger))),
    ]);
  }

  Future<void> putBack(NamedLedger ledger) async {
    try {
      _know(await _ledgers.putBack(ledger.id));
      toasts?.show(
        ledgers.any((other) => other.id == ledger.id)
            ? '${ledger.title} is back'
            : '${ledger.title} isn’t here any more',
      );
    } on LedgerTrouble catch (trouble) {
      toasts?.trouble(trouble);
    }
  }

  /// All of [ledger] as text. It is opened for that if it isn't open.
  Future<String> export(NamedLedger ledger) =>
      _beside(ledger, (link) => link.ask(const ExportQuery()));

  // ---- Files for other ledgers

  final _busy = <String, Future<void>>{};

  /// Until nothing is done any more in the ledger with this [id] beside the open one.
  Future<void> settled(String id) => _busy[id] ?? Future.value();
  Future<void> get allSettled => Future.wait(_busy.values.toList());

  /// Opens [ledger] for a moment, whichever one is on screen. Reading or drawing a PDF there
  /// would hold up the one on screen, see [LedgerWorker].
  Future<T> _beside<T>(NamedLedger ledger, Future<T> Function(LedgerLink link) use) {
    final done = settled(ledger.id).then((_) async {
      final link = await (await _ledgers.openerOf(ledger.id)).open();
      if (link == null) {
        throw LedgerTrouble('${ledger.title} needs its recovery key first, so open it.');
      }
      try {
        return await use(link);
      } finally {
        await link.close();
      }
    });
    final over = done.then((_) {}, onError: (_) {});
    _busy[ledger.id] = over;
    unawaited(
      over.whenComplete(() {
        if (_busy[ledger.id] == over) _busy.remove(ledger.id);
      }),
    );
    return done;
  }

  /// The same for something that changes [ledger]. Phones that have it get that at once.
  Future<T> _besideShared<T>(NamedLedger ledger, Future<T> Function(LedgerLink link) use) async {
    final shared = await host?.sharedOf(ledger.id), place = await _ledgers.placeOf(ledger.id);
    if (shared == null || shared.ledgerId == null || place == null) return _beside(ledger, use);
    await host!.prepare(place);
    return _beside(ledger, (link) async {
      Future<void> sync() async {
        try {
          await host!.sync(link, place, await host!.sharedOf(ledger.id) ?? shared);
        } catch (e, stack) {
          // It is said when the ledger is opened, if it is still so.
          logDetails(LedgerTrouble.from(e, stack));
        }
      }

      // The first time because of a ledger that was put back from a backup, see [SyncShared].
      await sync();
      final result = await use(link);
      await sync();
      return result;
    });
  }

  /// Syncs the ledger with this [id], which isn't open. What went wrong is said when it is opened.
  Future<void> sync(String id) async {
    // The open one syncs by itself, and must not be open twice.
    if (id == _current.id) return;
    final ledger = ledgers.where((ledger) => ledger.id == id).firstOrNull;
    if (ledger != null) await _besideShared(ledger, (_) async {});
  }

  /// Begins to share the ledger with this [id], which isn't open, so that a phone can be given it.
  Future<void> share(String id) async {
    final host = this.host, ledger = ledgers.where((ledger) => ledger.id == id).firstOrNull;
    if (host == null || ledger == null) return;
    if (await host.sharedOf(id) case final shared? when shared.ledgerId != null) return;
    final place = await _ledgers.placeOf(id);
    if (place == null) return;
    try {
      await _beside(ledger, (link) async {
        // Something in it is what tells it from others.
        if ((await link.ask(const ShellQuery())).isEmpty) {
          throw LedgerTrouble(
            '${ledger.title} is still empty, so import or add something there first.',
          );
        }
        final shared = await host.begin(link, place);
        await link.change(SyncShared(place.files, shared));
      });
    } on LedgerTrouble catch (trouble) {
      if (trouble.message.contains(ledger.title)) rethrow;
      throw LedgerTrouble('${ledger.title} can’t go on a phone now. ${trouble.message}');
    }
  }

  Future<void> _telling = Future.value();

  /// One after the other, so that the newest list is told last.
  Future<void> _tellHost() => _telling = _telling.then((_) => _tellHostNow());

  Future<void> _tellHostNow() async {
    final host = this.host;
    if (host == null) return;
    try {
      await host.know([
        for (final ledger in ledgers)
          if (await _ledgers.placeOf(ledger.id) case final place?)
            (place: place, name: ledger.name, kind: ledger.kind.name),
      ]);
    } catch (e, stack) {
      _log(e, stack);
    }
  }

  @override
  Future<T?> askBeside<T>(NamedLedger ledger, LedgerQuery<T> query) async =>
      // Whatever is put into it now would be mixed with what the phone has.
      await _ledgers.isAwaiting(ledger.id) ? null : _beside(ledger, (link) => link.ask(query));

  /// What came of files that were saved in ledgers that aren't open, for when they are.
  final _reports = <String, ImportReport>{};
  ImportReport? takeReport(String id) => _reports.remove(id);

  @override
  Future<SavedBeside> save(NamedLedger ledger, LedgerChange<ImportReport> change) async {
    final report = await _besideShared(ledger, (link) => link.change(change));
    // Those with something to do there.
    if (report.isFirst || report.asked.isNotEmpty || report.left.isNotEmpty) {
      _reports[ledger.id] = report;
    }
    return SavedBeside(ledger, report);
  }

  /// Takes back what [save] did.
  Future<void> takeBack(List<SavedBeside> saved) async {
    try {
      for (final SavedBeside(:ledger, :report) in saved) {
        await _besideShared(ledger, (link) async {
          for (final batchId in report.batches.reversed) {
            await link.change(TakeBack(batchId));
          }
        });
        if (_reports[ledger.id] == report) _reports.remove(ledger.id);
      }
      toasts?.show(
        'Taken back from ${listed([for (final SavedBeside(:ledger) in saved) ledger.title])}',
      );
    } catch (e, stack) {
      toasts?.trouble(LedgerTrouble.from(e, stack));
    }
  }

  /// Deletes those that were removed long ago.
  Future<void> deleteOld() => _ledgers.deleteOld(today()).then(_know).onError<Object>(_log);

  void _know(LedgerList list) {
    _list = list;
    _current = list.ledgers.where((ledger) => ledger.id == _current.id).firstOrNull ?? _current;
    unawaited(_tellHost());
    _tell();
  }

  static void _log(Object error, StackTrace stack) => logDetails(LedgerTrouble.from(error, stack));

  void _tell() {
    if (!_isClosed) notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    imports = null;
    super.dispose();
  }
}
