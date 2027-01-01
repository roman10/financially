/// Writes old Excel files for tests, as small as they can be, and damaged if a test wants that.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// A number with the code or the number of its format.
class Shown {
  const Shown(this.value, this.format);
  final num value;
  final Object format;
}

/// Any number in the short form that has four bytes. Several side by side share a record.
class Short {
  const Short(this.bits);
  final int bits;
}

/// What a formula came to: a number, text, true or false, an [ExcelError], or null for empty text.
class Formula {
  const Formula(this.result);
  final Object? result;
}

class ExcelError {
  const ExcelError(this.code);
  final int code;
}

/// Text with fonts and a pronunciation after it.
class Rich {
  const Rich(this.text);
  final String text;
}

/// Text in the cell itself instead of the list that cells share.
class Plain {
  const Plain(this.text);
  final String text;
}

/// An Excel file with [rows] in its only sheet. A [DateTime] is a day.
Uint8List xls(List<List<Object?>> rows, {bool from1904 = false, int longest = 8224}) => container({
  'Workbook': workbook({'Sheet1': rows}, from1904: from1904, longest: longest),
});

/// What is in the container. No record is longer than [longest]. The records in [global] come
/// first, and those in [inSheets] at the end of each sheet.
Uint8List workbook(
  Map<String, List<List<Object?>>> sheets, {
  bool from1904 = false,
  int longest = 8224,
  List<int> global = const [],
  List<int> inSheets = const [],
}) {
  final shared = <Object>[], formats = <Object>[0];
  int style(Object format) {
    if (!formats.contains(format)) formats.add(format);
    return formats.indexOf(format);
  }

  int text(Object text) {
    shared.add(text);
    return shared.length - 1;
  }

  final parts = [
    for (final rows in sheets.values)
      [
        ...record(0x809, [..._u16(0x600), ..._u16(0x10), ...List.filled(12, 0)]),
        for (final (r, row) in rows.indexed) ..._row(r, row, style, text, from1904: from1904),
        ...inSheets,
        ...record(0x0a, []),
      ],
  ];
  final before = [
    ...record(0x809, [..._u16(0x600), ..._u16(5), ...List.filled(12, 0)]),
    ...global,
    ...record(0x22, _u16(from1904 ? 1 : 0)),
    for (final (i, format) in formats.indexed)
      if (format is String) ...record(0x41e, [..._u16(164 + i), ..._text(format)]),
    for (final (i, format) in formats.indexed)
      ...record(0xe0, [
        ..._u16(0),
        ..._u16(format is int ? format : 164 + i),
        ...List.filled(16, 0),
      ]),
  ];
  final after = [..._sharedTexts(shared, longest), ...record(0x0a, [])];
  final names = [for (final name in sheets.keys) _text(name, isShort: true)];
  var start = [
    before,
    after,
    for (final name in names) List.filled(10 + name.length, 0),
  ].fold(0, (sum, part) => sum + part.length);
  final all = BytesBuilder()..add(before);
  for (final (i, part) in parts.indexed) {
    all.add(record(0x85, [..._u32(start), 0, 0, ...names[i]]));
    start += part.length;
  }
  all.add(after);
  parts.forEach(all.add);
  return all.takeBytes();
}

List<int> record(int type, List<int> data) => [..._u16(type), ..._u16(data.length), ...data];

Iterable<int> _row(
  int r,
  List<Object?> row,
  int Function(Object format) style,
  int Function(Object text) text, {
  required bool from1904,
}) sync* {
  for (var c = 0; c < row.length; c++) {
    List<int> cell([Object format = 0]) => [..._u16(r), ..._u16(c), ..._u16(style(format))];
    switch (row[c]) {
      case null:
        yield* record(0x201, cell());
      case final String it:
        yield* record(0xfd, [...cell(), ..._u32(text(it))]);
      case final Rich it:
        yield* record(0xfd, [...cell(), ..._u32(text(it))]);
      case Plain(text: final it):
        yield* record(0x204, [...cell(), ..._text(it)]);
      case final num it:
        yield* record(0x203, [...cell(), ..._f64(it)]);
      case Shown(:final value, :final format):
        yield* record(0x203, [...cell(format), ..._f64(value)]);
      case final DateTime day:
        final from = from1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30);
        yield* record(0x203, [...cell('d mmm yyyy'), ..._f64(day.difference(from).inDays)]);
      case final bool it:
        yield* record(0x205, [...cell(), it ? 1 : 0, 0]);
      case ExcelError(:final code):
        yield* record(0x205, [...cell(), code, 1]);
      case Short(:final bits):
        final run = row.skip(c).takeWhile((next) => next is Short).cast<Short>().toList();
        if (run.length == 1) {
          yield* record(0x27e, [...cell(), ..._u32(bits)]);
          continue;
        }
        yield* record(0xbd, [
          ..._u16(r),
          ..._u16(c),
          for (final Short(:bits) in run) ...[..._u16(0), ..._u32(bits)],
          ..._u16(c += run.length - 1),
        ]);
      case Formula(:final result):
        List<int> special(int kind, [int value = 0]) => [kind, 0, value, 0, 0, 0, 0xff, 0xff];
        yield* record(0x06, [
          ...cell(),
          ...switch (result) {
            final num it => _f64(it),
            String() => special(0),
            final bool it => special(1, it ? 1 : 0),
            ExcelError(:final code) => special(2, code),
            _ => special(3),
          },
          ...List.filled(8, 0),
        ]);
        if (result is String) yield* record(0x207, _text(result));
      case final other:
        throw ArgumentError.value(other);
    }
  }
}

/// All in one record, and those that carry it on. Text is cut wherever a record is full, and each
/// piece has narrow characters if it can.
List<int> _sharedTexts(List<Object> texts, int longest) {
  final records = [
    [..._u32(texts.length), ..._u32(texts.length)],
  ];
  int room() => longest - records.last.length;
  for (final it in texts) {
    final text = it is Rich ? it.text : it as String, units = text.codeUnits;
    final extra = it is Rich ? List.filled(18, 0x41) : const <int>[];
    // The start of a text is never cut.
    if (room() < 11) records.add([]);
    records.last.addAll(_u16(units.length));
    for (var at = 0, isFirst = true; isFirst || at < units.length; isFirst = false) {
      if (!isFirst) records.add([]);
      final head = isFirst && it is Rich ? [..._u16(2), ..._u32(10)] : const <int>[];
      final next = units.skip(at).take(room() - 1 - head.length);
      final isWide = next.any((unit) => unit > 0xff);
      final fits = isWide ? next.take(next.length ~/ 2 + (next.length < 2 ? 1 : 0)) : next;
      records.last
        ..add((isWide ? 1 : 0) | (head.isEmpty ? 0 : 12))
        ..addAll(head)
        ..addAll(isWide ? fits.expand(_u16) : fits);
      at += fits.length;
    }
    for (var at = 0; at < extra.length;) {
      if (room() == 0) records.add([]);
      final part = extra.skip(at).take(room()).toList();
      records.last.addAll(part);
      at += part.length;
    }
  }
  return [for (final (i, data) in records.indexed) ...record(i == 0 ? 0xfc : 0x3c, data)];
}

List<int> _text(String text, {bool isShort = false}) {
  final isWide = text.codeUnits.any((unit) => unit > 0xff);
  return [
    if (isShort) text.length else ..._u16(text.length),
    isWide ? 1 : 0,
    ...isWide ? text.codeUnits.expand(_u16) : text.codeUnits,
  ];
}

/// The end of a chain, and a sector that isn't used.
const end = 0xfffffffe, free = 0xffffffff;

/// An Office file with [streams] in it. Each is cut into sectors that are stored back to front.
Uint8List container(Map<String, Uint8List> streams) {
  final sectors = <List<int>>[], after = <int>[];
  int put(List<int> data, [int size = 512, List<List<int>>? into, List<int>? table]) {
    final all = into ?? sectors, next = table ?? after;
    final count = (data.length + size - 1) ~/ size;
    for (var i = count - 1; i >= 0; i--) {
      final part = data.sublist(i * size, min(data.length, (i + 1) * size));
      next.add(i == count - 1 ? end : all.length - 1);
      all.add([...part, ...List.filled(size - part.length, 0)]);
    }
    return count == 0 ? end : all.length - 1;
  }

  final small = <List<int>>[], afterSmall = <int>[];
  final starts = [
    for (final data in streams.values)
      data.length < 4096 ? put(data, 64, small, afterSmall) : put(data),
  ];
  final smallTable = [...afterSmall];
  while (smallTable.length % 128 != 0) {
    smallTable.add(free);
  }
  final root = put([for (final part in small) ...part]);
  final smallStart = put([for (final i in smallTable) ..._u32(i)]);
  List<int> entry(String name, int type, int start, int length, {int right = free}) => [
    ...utf8.encode(name).expand(_u16),
    ...List.filled(64 - 2 * name.length, 0),
    ..._u16(2 * name.length + 2),
    type,
    1,
    ..._u32(free),
    ..._u32(right),
    ..._u32(type == 5 ? 1 : free),
    ...List.filled(36, 0),
    ..._u32(start),
    ..._u32(length),
    ..._u32(0),
  ];
  final names = put([
    ...entry('Root Entry', 5, root, small.length * 64),
    for (final (i, MapEntry(key: name, value: data)) in streams.entries.indexed)
      ...entry(name, 2, starts[i], data.length, right: i + 1 < streams.length ? i + 2 : free),
  ]);
  // The table has to cover itself, and the list of its own sectors.
  var tables = 0, lists = 0;
  while (tables * 128 < sectors.length + tables + lists) {
    tables++;
    lists = (max(0, tables - 109) + 126) ~/ 127;
  }
  final firstTable = sectors.length, firstList = firstTable + tables;
  final table = [...after, ...List.filled(tables, 0xfffffffd), ...List.filled(lists, 0xfffffffc)];
  final places = [for (var i = 0; i < 109 + lists * 127; i++) i < tables ? firstTable + i : free];
  final file = BytesBuilder()
    ..add([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1, ...List.filled(16, 0)])
    ..add([..._u16(0x3e), ..._u16(3), ..._u16(0xfffe), ..._u16(9), ..._u16(6)])
    ..add([...List.filled(10, 0), ..._u32(tables), ..._u32(names), ..._u32(0), ..._u32(4096)])
    ..add([..._u32(smallStart), ..._u32(smallTable.length ~/ 128)])
    ..add([..._u32(lists == 0 ? end : firstList + lists - 1), ..._u32(lists)])
    ..add([for (final i in places.take(109)) ..._u32(i)]);
  sectors.forEach(file.add);
  for (var i = 0; i < tables * 128; i++) {
    file.add(_u32(i < table.length ? table[i] : free));
  }
  // The first of these is the last in the file.
  for (var i = lists - 1; i >= 0; i--) {
    file
      ..add([for (final place in places.skip(109 + i * 127).take(127)) ..._u32(place)])
      ..add(_u32(i + 1 < lists ? firstList + lists - 2 - i : end));
  }
  return file.takeBytes();
}

List<int> _u16(int n) => [n & 0xff, n >> 8 & 0xff];
List<int> _u32(int n) => [..._u16(n), ..._u16(n >> 16)];
List<int> _f64(num n) =>
    (ByteData(8)..setFloat64(0, n.toDouble(), Endian.little)).buffer.asUint8List();
