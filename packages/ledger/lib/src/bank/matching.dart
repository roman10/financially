import 'dart:convert';
import 'dart:math';

import '../ids.dart';
import 'held.dart';
import 'versions.dart';

/// Finds which rows of different files are the same one, and sets [HeldRow.entryId]. Returns the
/// rows for each, the one from the file that says the most first.
///
/// Rows that share what identifies them, such as two payments of one amount on one day, are told
/// apart by their price and text as far as that goes, because banks list them in different orders.
/// Once a row has an id it keeps it, so that what a person did to it stays with it. [gone] are the
/// statements of files that were taken back, which can also have given a row its id.
List<List<HeldRow>> matchRows(List<HeldStatement> held, List<HeldStatement> gone) {
  final groups = <String, Map<String, List<HeldRow>>>{}, before = <String, List<HeldRow>>{};
  for (final HeldStatement(:fileId, :rows) in held) {
    for (final row in rows) {
      ((groups[row.group] ??= {})[fileId] ??= []).add(row);
    }
  }
  for (final row in gone.expand((statement) => statement.rows)) {
    (before[row.group] ??= []).add(row);
  }
  return [
    for (final MapEntry(key: group, value: files) in groups.entries)
      ..._matchGroup([
        // In an order that doesn't depend on which came first.
        for (final file in files.keys.toList()..sort()) files[file]!,
      ], before[group] ?? const []),
  ];
}

List<List<HeldRow>> _matchGroup(List<List<HeldRow>> files, List<HeldRow> gone) {
  // The file with the most copies has them all.
  final fullest = files.reduce(_fuller);
  final places = [
    for (final row in fullest) [row],
  ];
  for (final rows in files) {
    if (identical(rows, fullest)) continue;
    for (final (i, place) in _pair(rows, places)) {
      places[place].add(rows[i]);
    }
  }

  final ids = _savedIds(places), used = {...ids.nonNulls};
  final free = [
    for (final (place, id) in ids.indexed)
      if (id == null) place,
  ];
  final left = {
    for (final row in gone)
      if (row.savedAs case final id? when !used.contains(id)) id: row,
  }.entries.toList();
  final kept = _pair(
    [for (final MapEntry(value: row) in left) row],
    [for (final place in free) places[place]],
  );
  for (final (i, j) in kept) {
    used.add(ids[free[j]] = left[i].key);
  }
  var copy = 0;
  for (final place in free) {
    while (ids[place] == null) {
      final next = _newId(fullest[place], ++copy);
      if (used.add(next)) ids[place] = next;
    }
  }
  for (final (place, rows) in places.indexed) {
    for (final row in rows) {
      row.entryId = ids[place]!;
    }
  }
  return places;
}

String _newId(HeldRow held, int copy) {
  // On one day, sales come last, so there is something to sell. That includes purchases that people
  // add much later, whose ids are from that time.
  final sells = held.trade?.quantity.isNegative ?? false;
  return IdMaker.of(
    ['row', held.group, copy],
    day: held.row.day,
    later: sells ? _thousandYears : 0,
  );
}

/// In milliseconds.
const _thousandYears = 365250 * 24 * 60 * 60 * 1000;

/// The id that most of the rows in each place were saved with, using each id once.
List<String?> _savedIds(List<List<HeldRow>> places) {
  final counts = <(int place, String id), int>{};
  for (final (place, rows) in places.indexed) {
    for (final HeldRow(:savedAs) in rows) {
      if (savedAs != null) counts[(place, savedAs)] = (counts[(place, savedAs)] ?? 0) + 1;
    }
  }
  final ids = List<String?>.filled(places.length, null);
  final best = counts.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      if (byCount != 0) return byCount;
      final byPlace = a.key.$1.compareTo(b.key.$1);
      return byPlace != 0 ? byPlace : a.key.$2.compareTo(b.key.$2);
    });
  for (final MapEntry(key: (place, id)) in best) {
    if (ids[place] == null && !ids.contains(id)) ids[place] = id;
  }
  return ids;
}

/// Which of two files to take the rows of a group from: the one with more copies, then the one that
/// says more.
List<HeldRow> _fuller(List<HeldRow> a, List<HeldRow> b) {
  if (a.length != b.length) return a.length > b.length ? a : b;
  String said(List<HeldRow> rows) => jsonEncode([for (final row in rows) rowFields(row.row)]);
  final x = said(a), y = said(b);
  if (x.length != y.length) return x.length > y.length ? a : b;
  return x.compareTo(y) <= 0 ? a : b;
}

/// Finds the place of each of [rows] among [places], which have the rows that are the same one in
/// other files. Those with the same price, text and reference as one there come first, and then
/// those with the most words in common, if they can have the same price. Rows that are as good as
/// each other keep their order.
List<(int, int)> _pair(List<HeldRow> rows, List<List<HeldRow>> places) {
  // The amounts are the same, except for trades.
  String said(HeldRow held) => [
    held.row.text,
    ?held.row.amount?.trimmed,
    ?held.trade?.price?.trimmed,
    ?held.row.reference,
  ].join(' ').trim();
  final pairs = <(int, int)>[], left = <int>[], free = [for (final (j, _) in places.indexed) j];
  final texts = [for (final place in places) place.map(said).toSet()];
  for (final (i, row) in rows.indexed) {
    final text = said(row), j = free.indexWhere((j) => texts[j].contains(text));
    j < 0 ? left.add(i) : pairs.add((i, free.removeAt(j)));
  }
  if (left.isEmpty || free.isEmpty) return pairs;

  Set<String> words(String text) => text.toLowerCase().split(' ').toSet();
  final theirs = {for (final j in free) j: texts[j].map(words).toList()};
  final near = <(bool, double, int, int)>[];
  for (final i in left) {
    final ours = words(said(rows[i]));
    double shared(Set<String> other) =>
        2 * ours.where(other.contains).length / (ours.length + other.length);
    for (final j in free) {
      final fits = places[j].any((other) => agree(rows[i], other));
      near.add((fits, theirs[j]!.map(shared).reduce(max), i, j));
    }
  }
  near.sort((a, b) {
    if (a.$1 != b.$1) return a.$1 ? -1 : 1;
    final byWords = b.$2.compareTo(a.$2);
    if (byWords != 0) return byWords;
    return a.$3 != b.$3 ? a.$3.compareTo(b.$3) : a.$4.compareTo(b.$4);
  });
  final doneHere = <int>{}, doneThere = <int>{};
  for (final (_, _, i, j) in near) {
    if (doneHere.contains(i) || doneThere.contains(j)) continue;
    doneHere.add(i);
    doneThere.add(j);
    pairs.add((i, j));
  }
  return pairs;
}
