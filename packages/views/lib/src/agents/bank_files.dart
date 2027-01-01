import 'package:ledger/ledger.dart';

import '../files/files.dart' show FilesQuery;
import '../files/held.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'arguments.dart';
import 'given.dart';
import 'refused.dart';
import 'seen.dart';
import 'sight.dart';

/// A bank file as far as an agent can see it.
class _File {
  _File(this._sight, this.file)
    : parts = [
        for (final part in file.parts)
          if (_sight.hasAccount(part.account) && _isSince(_sight, part)) part,
      ];
  final Sight _sight;
  final HeldFile file;
  final List<HeldPart> parts;

  static bool _isSince(Sight sight, HeldPart part) =>
      sight.first == null || [part.last, part.lastStated].nonNulls.any(sight.hasDay);

  /// Whether there is nothing in it that the agent can't see. Only then it hears what the file is called,
  /// which can have the number of an account or a day in it, and where in it a row is, which says how many
  /// others there are.
  late final bool isWhole =
      _sight.isAll ||
      parts.length == file.parts.length &&
          (file.parts.isNotEmpty || _sight.hasAllAccounts) &&
          _all.every(_isSeen) &&
          (file.days == null || _sight.hasDay(file.days!.$1));

  String? get _name => isWhole && !_sight.namesHidden(file.fileName) ? file.fileName : null;

  /// What the account of a [part] is called, with the currency if it has several.
  String _titleOf(HeldPart part) {
    final name = _sight.names.of(part.account);
    final states = _sight.ledger.bankAccounts.where((state) => state.name == part.account);
    return states.length > 1 ? '$name ${part.currency}' : name;
  }

  /// A Beancount file can be about any account, so only an agent that sees all of them has one.
  bool get isThere =>
      parts.isNotEmpty ||
      _sight.hasAllAccounts && file.parts.isEmpty && (_sight.first == null || rows.isNotEmpty);

  HeldFiles get _held => HeldFiles.of(_sight.app);
  List<HeldRow> get _all => _held.rows[file.id] ?? const [];
  late final List<HeldRow> rows = [
    for (final row in _all)
      if (_isSeen(row)) row,
  ];

  bool _isSeen(HeldRow row) => switch (row.record?.fields) {
    {'day': final String day, 'statement': final String statement} =>
      _sight.hasDay(Day.parse(day)) && parts.any((part) => part.id == statement),
    null when _sight.hasAllAccounts => switch (_entryOf(row)) {
      final entry? => _sight.hasDay(entry.day),
      null => _sight.isAll,
    },
    _ => false,
  };

  Transaction? _entryOf(HeldRow row) => _held.entries[entryIn(row.evidence.fields)];

  String get _state {
    final state = isWhole
        ? file.state
        : parts.fold(FileState.proven, (state, part) => state.or(part.state));
    return switch (state) {
      FileState.proven when parts.isNotEmpty => 'adds up to the bank’s balance',
      FileState.proven || FileState.unproven => 'has no balance to check it with',
      FileState.unread => '${counted(file.unreadLines, 'line')} couldn’t be read',
      FileState.missing => 'doesn’t add up to the bank’s balance, so rows may be missing',
    };
  }

  Map<String, Object?> toJson() {
    final days = [
      for (final part in parts) ...[?part.first, ?part.last],
    ]..sort();
    final isCut = days.isNotEmpty && !_sight.hasDay(days.first);
    return {
      'id': file.id,
      'name': ?_name,
      'kind': file.kind,
      'accounts': [for (final part in parts) _titleOf(part)],
      if (days.isNotEmpty) ...{
        'from': isCut ? _sight.first!.iso : days.first.iso,
        'to': days.last.iso,
      },
      if (isCut) 'starts_before_what_you_can_see': true,
      'rows': rows.length,
      'state': _state,
    };
  }

  /// As the bank wrote it. A transfer with an account that the agent can't see has nothing of who
  /// that is.
  Map<String, Object?> rowJson(HeldRow row, {bool withAccount = false}) {
    final place = row.evidence.fields['place'] as Map<String, Object?>;
    final page = switch (place['inPdf']) {
      [{'page': final int page}, ...] => page,
      _ => null,
    };
    final entry = _entryOf(row), now = _sight.now;
    final where = {
      if (isWhole) ...{'line': place['line'], 'page': ?page},
    };
    final record = row.record?.fields;
    if (record == null) {
      if (entry == null) return where;
      final own = _held.booked[entry.id]
          ?.where((posting) => !isCategory(posting.account))
          .firstOrNull;
      return {
        ...where,
        'day': entry.day.iso,
        'text': textOf(entry),
        if (own != null) ...amountJson(now, own.number, own.currency),
      };
    }
    final part = parts.firstWhere((part) => part.id == record['statement']);
    final seen = entry == null ? null : _sight[entry.id!], text = '${record['text']}';
    final isHidden = seen != null && seen.isCut && !_sight.hasAllAccounts;
    return {
      ...where,
      if (withAccount) 'account': _titleOf(part),
      'day': record['day'],
      if (record['purchased'] case final String bought when bought != record['day'])
        if (_sight.hasDay(Day.parse(bought))) 'bought_on': bought,
      'text': isHidden || _sight.namesHidden(text) ? anotherAccount : text,
      if (record['amount'] case final String amount)
        ...amountJson(now, Decimal.parse(amount), part.currency),
      if (record['foreign'] case {'number': final Object number, 'currency': final String currency})
        if (!isHidden) 'in_another_currency': amountJson(now, Decimal.parse('$number'), currency),
      if (record['trade'] case {
        'commodity': final String commodity,
        'quantity': final String quantity,
      })
        'units': amountJson(now, Decimal.parse(quantity), commodity)['units'],
      if (record['trade'] case {'commodity': final String commodity})
        'of': now.names.amount(Decimal.one, commodity).called ?? commodity,
    };
  }
}

/// More than that at once is of no use to anybody.
const _mostFiles = 500;

Given listFiles(Sight sight) {
  final held = HeldFiles.of(sight.app);
  final files = [
    // The newest first, as on screen.
    for (final one in const FilesQuery().answer(sight.app))
      if (_File(sight, held.byId[one.id]!) case final file when file.isThere) file,
  ];
  return Given({
    'count': files.length,
    'files': [for (final file in files.take(_mostFiles)) file.toJson()],
    if (files.length > _mostFiles) 'notes': ['Only the newest $_mostFiles are here.'],
    if (sight.first case final first?) 'since': first.iso,
  }, '${counted(files.length, 'file')}: names, accounts and days');
}

Given readFile(Sight sight, Arguments asked) {
  final held = switch (HeldFiles.of(sight.app).byId[asked.text('id')]) {
    null => null,
    final held => _File(sight, held),
  };
  if (held == null || !held.isThere) {
    throw const Refused(
      'There is no file with that id that it can see.',
      tell: 'There is no file with that id that you can see. list_files has the ids.',
    );
  }
  final offset = asked.number('offset'), rows = held.rows;
  final page = rows.skip(offset).take(asked.number('limit')).toList(), next = offset + page.length;
  final accounts = {for (final part in held.parts) held._titleOf(part)};
  return Given(
    {
      ...held.toJson(),
      if (offset > 0) 'rows_from': offset + 1,
      'rows': [for (final row in page) held.rowJson(row, withAccount: accounts.length > 1)],
      'count': rows.length,
      if (next < rows.length) 'next': 'There are more. Ask the same with offset $next.',
      if (held.isWhole && held.file.unreadLines > 0)
        'notes': ['${counted(held.file.unreadLines, 'line')} couldn’t be read, and aren’t here.'],
    },
    '${counted(page.length, 'row')} of a bank file about ${accounts.isEmpty ? 'several accounts' : listed([...accounts])}',
    entryIds: {
      for (final row in page)
        if (held._entryOf(row) case final entry?) entry.id!,
    }.toList(),
  );
}

/// The rows of files that show [seen], as far as the agent can see those files.
List<Map<String, Object?>> sourcesOf(Sight sight, Seen seen) {
  final files = HeldFiles.of(sight.app);
  return [
    for (final fileId in {
      for (final id in seen.ids)
        for (final evidence in sight.ledger.evidenceFor(id)) evidence.fileId,
    })
      if (files.byId[fileId] case final held?)
        if (_File(sight, held) case final file when file.isThere)
          for (final row in file.rows)
            if (seen.ids.contains(entryIn(row.evidence.fields)))
              {'file': fileId, 'name': ?file._name, ...file.rowJson(row, withAccount: true)},
  ];
}
