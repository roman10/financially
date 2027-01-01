import 'dart:convert';

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'held.dart';

/// What a file says in one of its rows.
class RereadRow {
  const RereadRow({required this.day, required this.text, required this.money, required this.line});
  final Day day;

  /// As the bank wrote it.
  final String text;

  /// Below zero if it went out. Null if the file doesn't say.
  final Money? money;

  /// Where it starts in the file.
  final int line;
}

/// A row that is read in another way now. It is new without a [before], and gone without a [now].
typedef RowReread = ({RereadRow? before, RereadRow? now});

/// A file that was read again, with what is different in it.
class FileReread {
  const FileReread({
    required this.id,
    required this.title,
    required this.name,
    required this.isThere,
    required this.rows,
    required this.others,
    required this.addsUpNow,
  });
  final String id;

  /// As in the list of files, or [name] if it isn't there any more.
  final String title;

  /// What the file was called.
  final String name;
  final bool isThere;

  /// In the order of the file.
  final List<RowReread> rows;

  /// How many other rows only differ in what isn't shown of them, such as their reference.
  final int others;

  /// Whether its rows lead to the bank's balance, which they didn't before.
  final bool addsUpNow;
}

/// Files that the app read again by itself. It stays until a person has seen it or took it back.
class Reread {
  const Reread(this.batchId, this.files);

  /// What `TakeBack` takes back.
  final String batchId;
  final List<FileReread> files;

  String get text =>
      '${counted(files.length, 'file')} read again, because the app reads '
      '${files.length == 1 ? 'it' : 'them'} better now';
}

/// The newest [Reread] that nobody has seen yet. Null if there is none.
class RereadQuery extends LedgerQuery<Reread?> {
  const RereadQuery();

  @override
  Reread? answer(LedgerNow now) {
    final found = _toSee(now.ledger);
    if (found == null) return null;
    final (batchId, fields) = found;
    final held = HeldFiles.of(now).byId;
    return Reread(batchId, [
      for (final file in fields['files'] as List<Object?>)
        if (file case {
          'id': final String id,
          'name': final String name,
          'rows': final List<Object?> rows,
          'others': final int others,
          'addsUpNow': final bool addsUpNow,
        })
          FileReread(
            id: id,
            title: held[id]?.title ?? name,
            name: name,
            isThere: held.containsKey(id),
            rows: [
              for (final row in rows)
                if (row case [final before, final after])
                  (before: _shown(now, before), now: _shown(now, after)),
            ],
            others: others,
            addsUpNow: addsUpNow,
          ),
    ]);
  }

  static RereadRow? _shown(LedgerNow now, Object? saved) => switch (saved) {
    {'day': final String day, 'text': final String text, 'line': final int line} => RereadRow(
      day: Day.parse(day),
      text: onOneLine(text),
      money: switch (saved) {
        {'amount': final String amount, 'unit': final String unit} => now.names.amount(
          Decimal.parse(amount),
          unit,
        ),
        _ => null,
      },
      line: line,
    ),
    _ => null,
  };
}

/// Whether there is a [Reread] to see, for the sidebar.
class HasRereadQuery extends LedgerQuery<bool> {
  const HasRereadQuery();

  @override
  bool get isQuick => true;

  @override
  bool answer(LedgerNow now) => _toSee(now.ledger) != null;
}

/// A person has seen what was read again, and leaves it so.
class DismissReread extends LedgerChange<void> {
  const DismissReread(this.batchId);
  final String batchId;

  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.local.put(_kind, {batchId: null});
}

/// Only for this device, because each reads its files by itself.
const _kind = 'reread';

(String batchId, Map<String, Object?>)? _toSee(Ledger ledger) {
  final all = ledger.local.all(_kind);
  if (all.isEmpty) return null;
  // Nearly always one of the first, and the whole log can be long. An undo can itself be undone.
  for (var limit = 16; ; limit *= 16) {
    final undone = <String>{}, batches = ledger.changes.log(limit: limit, withChanges: false);
    for (final Batch(:id, :undoes) in batches) {
      if (undone.contains(id)) continue;
      if (undoes != null) undone.add(undoes);
      if (all[id] case final fields?) return (id, fields);
    }
    if (batches.length < limit) return null;
  }
}

/// What files say before they are read again, so that [keep] can tell what is different after that.
class BeforeReread {
  BeforeReread(LedgerNow now) : _files = HeldFiles.of(now).byId, _rows = HeldFiles.of(now).rows;
  final Map<String, HeldFile> _files;
  final Map<String, List<HeldRow>> _rows;

  /// Keeps what [batch] changed in the files that it read again.
  void keep(Ledger ledger, Batch batch) {
    final after = HeldFiles.of(LedgerNow(ledger));
    final ids = {
      for (final Change(:kind, :patch) in batch.changes)
        if (kind == 'evidence' && patch.containsKey('statements')) patch['file'],
    };
    ledger.local.put(_kind, {
      batch.id: {
        'files': [
          for (final MapEntry(key: id, value: file) in after.byId.entries)
            if (ids.contains(id))
              {
                'id': id,
                'name': file.fileName,
                ..._differences(_said(_files[id], _rows[id]), _said(file, after.rows[id])),
                'addsUpNow':
                    file.state == FileState.proven && _files[id]?.state != FileState.proven,
              },
        ],
      },
    });
  }
}

/// A row as it is saved here, and everything else that the bank says about it.
typedef _Said = ({Map<String, Object?> shown, String rest});

List<_Said> _said(HeldFile? file, List<HeldRow>? rows) {
  final units = {for (final part in file?.parts ?? const <HeldPart>[]) part.id: part.currency};
  return [
    for (final (:evidence, :record) in rows ?? const <HeldRow>[])
      if (record case Item(:final fields))
        (
          shown: {
            'day': fields['day'],
            'text': fields['text'],
            ...switch (fields) {
              {'trade': {'commodity': final String unit, 'quantity': final String amount}} => {
                'amount': amount,
                'unit': unit,
              },
              {'amount': final String amount} => {
                'amount': amount,
                'unit': units[fields['statement']],
              },
              _ => const {},
            },
            'line': (evidence.fields['place'] as Map<String, Object?>)['line'],
          },
          rest: jsonEncode([
            for (final field in const [
              'purchased',
              'amount',
              'reference',
              'foreign',
              'trade',
              'isOwnMoney',
            ])
              fields[field],
          ]),
        ),
  ];
}

/// Rows that say the same are left out, wherever they are in the file. Of the others, those on the
/// same line are one row that is read in another way.
Map<String, Object?> _differences(List<_Said> before, List<_Said> after) {
  String keyOf(_Said row) => jsonEncode({...row.shown}..remove('line'));
  final same = <String, List<_Said>>{};
  for (final row in before) {
    (same[keyOf(row)] ??= []).add(row);
  }
  final now = <_Said>[];
  var others = 0;
  for (final row in after) {
    final equals = same[keyOf(row)];
    if (equals == null || equals.isEmpty) {
      now.add(row);
      continue;
    }
    final exact = equals.indexWhere((one) => one.rest == row.rest);
    if (exact < 0) others++;
    equals.removeAt(exact < 0 ? 0 : exact);
  }
  final left = {for (final rows in same.values) ...rows};
  final onLine = <Object?, List<_Said>>{};
  for (final row in before.where(left.contains)) {
    (onLine[row.shown['line']] ??= []).add(row);
  }
  final rows = <(int line, List<Object?>)>[
    for (final row in now)
      if (onLine[row.shown['line']] case final olds? when olds.isNotEmpty)
        (row.shown['line'] as int, [olds.removeAt(0).shown, row.shown])
      else
        (row.shown['line'] as int, [null, row.shown]),
    for (final olds in onLine.values)
      for (final old in olds) (old.shown['line'] as int, [old.shown, null]),
  ];
  // Those on one line stay as they were found.
  final inOrder = [...rows.indexed]
    ..sort((a, b) => a.$2.$1 != b.$2.$1 ? a.$2.$1.compareTo(b.$2.$1) : a.$1.compareTo(b.$1));
  return {
    'rows': [for (final (_, (_, row)) in inOrder) row],
    'others': others,
  };
}
