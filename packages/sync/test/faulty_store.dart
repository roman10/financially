import 'dart:math';
import 'dart:typed_data';

import 'package:sync/sync.dart';

import 'memory_store.dart';

/// One device's view of a shared [MemoryStore], in which everything that may go wrong does.
class FaultyStore implements FileStore {
  FaultyStore(this.shared, this._random);
  final MemoryStore shared;
  final Random _random;

  /// Set to false to let everything through from then on.
  bool isFaulty = true;
  List<Stored> _last = [];
  final faults = <String, int>{};

  bool _happens(String fault, double chance) {
    if (!isFaulty || _random.nextDouble() >= chance) return false;
    faults[fault] = (faults[fault] ?? 0) + 1;
    return true;
  }

  @override
  Future<List<Stored>> list() async {
    if (_happens('listing failed', .05)) throw const StoreException('No connection.');
    // As it was at some earlier time, also with files that have been deleted since.
    if (_happens('old listing', .2)) return [..._last]..shuffle(_random);
    final now = await shared.list();
    // Each new file shows up at its own time, so a later one can come first.
    final known = {for (final file in _last) file.id};
    _last = [
      for (final file in now)
        if (known.contains(file.id) || !_happens('file not listed yet', .3)) file,
    ];
    return isFaulty ? ([..._last]..shuffle(_random)) : _last;
  }

  @override
  Future<Uint8List> get(String id) async {
    if (_happens('download failed', .1)) throw const StoreException('No connection.');
    final bytes = await shared.get(id);
    return _happens('download cut short', .05)
        ? bytes.sublist(0, _random.nextInt(bytes.length + 1))
        : bytes;
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    if (_happens('upload failed', .1)) throw const StoreException('No connection.');
    if (_happens('upload cut short', .1)) {
      await shared.put(name, bytes.sublist(0, _random.nextInt(bytes.length + 1)));
      throw const StoreException('The connection was lost.');
    }
    await shared.put(name, bytes);
    if (_happens('upload done twice', .1)) await shared.put(name, bytes);
    if (_happens('upload done but reported as failed', .1)) {
      throw const StoreException('No answer came.');
    }
  }

  @override
  Future<void> delete(String id) async {
    if (_happens('deletion failed', .1)) throw const StoreException('No connection.');
    await shared.delete(id);
  }
}
