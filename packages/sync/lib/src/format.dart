/// Refuses what a newer version of Pursefolk wrote, rather than reading it as if the fields this
/// version doesn't know weren't there.
///
/// Dart's map patterns match a map that holds more than they name, so without this a part, a key or
/// a welcome from a later version reads as one of this version with its new fields dropped. For a
/// part that is worse than losing them: its hash is over the whole line, so the chain still follows
/// and nothing notices. Two versions that disagree about what one file means can never be brought
/// back together, which is why [Batch.fromJson] has always refused a field it doesn't know.
///
/// [version] is what this app writes. The first version wrote no `v` at all, so its absence means 1.
/// A file of an older version is read as before; one of a newer version is refused with [ifNewer].
void checkFormat(
  Map<String, Object?> json, {
  required Set<String> keys,
  required int version,
  required String ifNewer,
}) {
  final said = json['v'] ?? 1;
  if (said is! int || said > version || !json.keys.every(keys.contains)) {
    throw FormatException(ifNewer);
  }
}
