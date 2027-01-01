import 'dart:async';

import 'package:views/views.dart';

import '../ledger/ledger_model.dart';
import '../shell/toasts.dart';

/// Reads the files that the ledger holds once more after the app has learnt to read some of them
/// better. If that changed anything, Files says so, see [RereadQuery]. Nobody asked for it, so there
/// is no message.
///
/// It asks about one file at a time, so that nothing else has to wait for it, and what is left waits
/// for the next start if the ledger is closed before that. It begins a little after the start, so that
/// the screens come first.
class ReadingAgain {
  ReadingAgain(this._ledger);
  final LedgerModel _ledger;
  Timer? _timer;
  bool _isStopped = false;

  static const pause = Duration(seconds: 5);

  void start() => _timer = Timer(pause, () => unawaited(_check()));

  Future<void> _check() async {
    try {
      final (:fileIds, :reading) = await _ledger.ask(const FilesToCheckQuery());
      if (fileIds.isEmpty) return;
      final better = <String>[];
      for (final id in fileIds) {
        if (_isStopped) return;
        try {
          if (await _ledger.ask(IsReadBetterQuery(id))) better.add(id);
        } on LedgerTrouble catch (trouble) {
          // It stays as it was, and doesn't keep the others from being read.
          logDetails(trouble);
        }
      }
      if (_isStopped) return;
      await _ledger.make(ReadAgain(better, reading: reading));
    } on LedgerTrouble catch (trouble) {
      // Everything still shows what it did before. The next start tries again.
      logDetails(trouble);
    }
  }

  void stop() {
    _isStopped = true;
    _timer?.cancel();
  }
}
