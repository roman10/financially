/// A short text that is the same for the same [texts], and almost surely another for others. It is only
/// for noticing a change, and keeps nothing safe.
String fingerprint(Iterable<String> texts) {
  // FNV-1a, with a mark after each text.
  var hash = 0xcbf29ce484222325;
  void add(int unit) => hash = (hash ^ unit) * 0x100000001b3;
  for (final text in texts) {
    text.codeUnits.forEach(add);
    add(0x10000);
  }
  return BigInt.from(hash).toUnsigned(64).toRadixString(16);
}
