import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'day.dart';

/// Creates ids that sort in the order they were made, on one device and roughly across devices.
///
/// 26 characters of Crockford base 32: 10 for the millisecond, 16 random. Ids made in the same
/// millisecond count up from the previous one, so order is never left to chance.
class IdMaker {
  IdMaker({int Function()? now, Random? random})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
      _random = random ?? Random.secure();

  final int Function() _now;
  final Random _random;
  int _lastTime = -1;
  final _tail = List<int>.filled(16, 0);

  static const _alphabet = '0123456789abcdefghjkmnpqrstvwxyz';

  /// With [after], another id of [next], the new one sorts after that too, also if the clock that
  /// made it was ahead.
  String next({String? after}) {
    if (after != null && (_lastTime < 0 || after.compareTo(_written(_lastTime, _tail)) > 0)) {
      _lastTime = _timeOf(after);
      _tail.setAll(0, after.substring(10).split('').map(_alphabet.indexOf));
    }
    final now = max(0, _now());
    if (now > _lastTime) {
      _lastTime = now;
      // The top digit starts low, leaving room to count up without overflowing.
      for (var i = 0; i < _tail.length; i++) {
        _tail[i] = _random.nextInt(i == 0 ? 16 : 32);
      }
    } else {
      for (var i = _tail.length - 1; i >= 0; i--) {
        if (++_tail[i] < 32) break;
        _tail[i] = 0;
      }
    }
    return _written(_lastTime, _tail);
  }

  /// The same id for the same JSON [contents] on every device. It sorts among other ids as if it
  /// was made at the start of [day], or [later] milliseconds after that.
  static String of(Object contents, {Day? day, int later = 0}) {
    final time = day == null ? 0 : max(0, day.start.millisecondsSinceEpoch) + later;
    final hash = sha256.convert(utf8.encode(jsonEncode(contents))).bytes;
    return _written(time, hash.take(16).map((byte) => byte & 31));
  }

  static String _written(int time, Iterable<int> tail) => [
    for (var shift = 45; shift >= 0; shift -= 5) (time >> shift) & 31,
    ...tail,
  ].map((digit) => _alphabet[digit]).join();

  /// Whether [of] made this id, and not [next]: then its time is the start of a day.
  static bool isOfContents(String id) => _timeOf(id) % Duration.millisecondsPerDay == 0;

  static int _timeOf(String id) =>
      id.substring(0, 10).split('').fold(0, (sum, c) => sum * 32 + _alphabet.indexOf(c));

  static final _pattern = RegExp(r'^[0-9abcdefghjkmnpqrstvwxyz]{26}$');
  static bool isId(String text) => _pattern.hasMatch(text);
}
