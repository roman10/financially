import 'dart:math';

/// The key that a ledger is encrypted with, in the form in which a person can keep it:
/// `K7QF-2M9X-…`, 26 characters with 130 random bits, and 2 that catch mistakes in typing.
abstract final class LedgerKey {
  static const _letters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static final _random = Random.secure();

  static String random() {
    final own = [for (var i = 0; i < 26; i++) _letters[_random.nextInt(32)]].join();
    return _grouped('$own${_check(own)}');
  }

  /// Finds the key in what a person typed or pasted, such as all of the file that the app saved it
  /// in. Null if there is none, or if a character in it is wrong.
  static String? find(String text) {
    final upper = text.toUpperCase();
    // From every place, because words before the key can look like the start of one.
    for (var i = 0; i < upper.length; i++) {
      final match = _key.matchAsPrefix(upper, i);
      if (match == null) continue;
      final letters = match[0]!
          .replaceAll(RegExp(r'[\s-]'), '')
          .replaceAll('O', '0')
          .replaceAll(RegExp('[IL]'), '1');
      final own = letters.substring(0, 26);
      if (letters.substring(26) == _check(own)) return _grouped(letters);
    }
    return null;
  }

  static final _key = RegExp(r'(?<![0-9A-Z])[0-9A-TV-Z]{4}(?:[\s-]*[0-9A-TV-Z]{4}){6}(?![0-9A-Z])');

  /// Every character counts differently, so that two swapped ones are noticed too.
  static String _check(String own) {
    var sum = 0;
    for (final letter in own.split('')) {
      sum = (sum * 33 + _letters.indexOf(letter)) % 1021;
    }
    return _letters[sum ~/ 32] + _letters[sum % 32];
  }

  static String _grouped(String letters) =>
      [for (var i = 0; i < letters.length; i += 4) letters.substring(i, i + 4)].join('-');
}
