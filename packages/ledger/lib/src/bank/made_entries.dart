import '../changes/json.dart';
import '../model.dart';
import 'app_accounts.dart';
import 'conversions.dart';
import 'transfers.dart' show isTransferLink;

// Entries that the app makes from bank files are saved like any other, with some fields besides the
// entry's own:
//
// - `made`: true. The app keeps the entry in line with the files.
// - `edit.<field>`: `[value]` if a person chose the value of that field, `[]` if they cleared it.
//   So a person's choice can be put back when another device imports the same file later and its
//   value wins. The app only writes these for what it finds in a Beancount file, or to move them.
// - `match`: which entries the app found to be about the same money, and `alone`, the entry's own
//   fields as they are without that. So they can come back when the match goes away.
// - `imported`: true. The entry came with a Beancount file that another ledger may have exported.
//   When a bank file here shows it too, what differs is taken for a person's choice.
// - `interest`: true. The entry is the interest that explains two balances of a loan. It goes when
//   they do, and what a person chose stays saved for when they come back.
//
// A transaction that a person wrote here, or gave other accounts, has `here`: true. The app then
// opens the accounts it uses. In a Beancount file, one that was never opened can be a mistake.

const _made = 'made', _imported = 'imported', _edit = 'edit.', _deleted = 'deleted';
const _match = 'match', _here = 'here', _interest = 'interest';

bool _isOwn(String field) =>
    field != _made &&
    field != _imported &&
    field != _match &&
    field != _here &&
    field != _interest &&
    field != _deleted &&
    !field.startsWith(_edit);

Fields _own(Fields fields) => {
  for (final MapEntry(:key, :value) in fields.entries)
    if (_isOwn(key)) key: value,
};

/// Marks an entry that a Beancount file brings with an id that isn't known here.
const importedMark = <String, Object?>{_imported: true};

/// Marks an entry as the app's, also if it came with a Beancount file.
const asMade = <String, Object?>{_made: true, _imported: null};

/// Marks a transaction with accounts that a person chose here.
const hereMark = <String, Object?>{_here: true};

/// Marks an entry as the interest on a loan that the app worked out.
const interestMark = <String, Object?>{_interest: true};
bool isInterest(Fields fields) => fields[_interest] == true;

/// Whether the app opens the accounts that an entry uses.
bool opensAccounts(Fields fields) => fields[_made] == true || fields[_here] == true;

/// Whether the app made an entry and no person has changed it.
bool isAsWorkedOut(Fields fields) =>
    fields[_made] == true && !fields.keys.any((field) => field.startsWith(_edit));

/// Clears the fields that an entry saved as [before] has and [fields] doesn't, and sets the rest.
/// Notes the choices of a person who changes an entry that the app made. The link of a transfer
/// isn't among them, unless it [isFromFile]: then the app may not know of the transfer yet.
Fields replaceFields(Fields before, Fields fields, {bool isFromFile = false}) {
  final now = isFromFile && isMade(before) ? _asSorted(fields, before) : fields;
  return {
    for (final field in before.keys)
      if (_isOwn(field) && !now.containsKey(field)) field: null,
    _deleted: null,
    ...now,
    if (isMade(before))
      ...isFromFile
          ? _editsBetween(before, now)
          : _editsBetween(_withOwnLinks(before), _withOwnLinks(now)),
  };
}

Fields _withOwnLinks(Fields fields) => _hasTransferLink(fields['links'])
    ? ({...fields, 'links': _ownLinks(fields['links']! as List)}
        ..removeWhere((_, value) => value == null))
    : fields;

List<String>? _ownLinks(List<Object?> links) {
  final own = [...links.cast<String>().where((link) => !isTransferLink(link))];
  return own.isEmpty ? null : own;
}

/// Deletes an entry saved as [before].
Fields deleteFields(Fields before) => {
  _deleted: true,
  if (isMade(before) || before[_imported] == true) editOf(_deleted): const [true],
};

Fields _editsBetween(Fields before, Fields after) => {
  for (final field in {...before.keys, ...after.keys})
    if ((field == _deleted || _isOwn(field)) && !sameJson(before[field], after[field]))
      editOf(field): after[field] == null ? const <Object?>[] : [after[field]],
};

bool isMade(Fields fields) => fields[_made] == true;
bool isDeleted(Fields fields) => fields[_deleted] == true;
bool isImported(Fields fields) => fields[_imported] == true;

/// The field that says what a person chose for [field].
String editOf(String field) => '$_edit$field';

/// What a person chose for an entry that the app made.
Fields editsIn(Fields fields) => {
  for (final MapEntry(:key, :value) in fields.entries)
    if (key.startsWith(_edit)) key: value,
};

/// An entry as the app would leave it if no person had changed or deleted it.
Fields withoutEdits(Fields fields) => {
  for (final MapEntry(:key, :value) in fields.entries)
    if (!key.startsWith(_edit) && key != _deleted) key: value,
};

/// The fields for an entry that is saved as [now] and that nothing supports any more. What a person
/// chose comes back with it.
Fields asGone(Fields now) => {...now, _deleted: true};

/// The fields for an entry that is saved as [now] and that the app has [worked] out. What a person
/// chose stays. One that no file supports any more is deleted, unless a person changed it.
///
/// [renamed] gives the accounts in an entry from a Beancount file the ids they have here.
Fields mergeMade(Fields now, Entry? worked, Fields Function(Fields own) renamed) {
  final own = _own(now);
  final edits = editsIn(now), isInFile = isImported(now) && !isDeleted(now);
  if (worked == null) {
    // Beancount complains about a pad that adds nothing, whoever wrote it.
    if (own['type'] == 'pad' || isDeleted(now) || edits.isEmpty && !isInFile) return asGone(now);
    return _withEdits(own, edits)..addAll({if (isInFile) ...importedMark});
  }
  final fields = {'type': worked.kind, ...worked.toFields(const PlainAccounts())};
  // An edit can arrive from another device before the entry it is about.
  final isWhole = own.containsKey('type');
  if (isInFile && isWhole) {
    final here = _asSorted(renamed(own), fields), chosen = _editsBetween(fields, here);
    own
      ..clear()
      ..addAll(here);
    edits.addAll({...chosen, ...edits});
  }
  // The app decides when an account starts, but a person can say that it was earlier.
  if (worked is Open || worked is Pad) {
    if (edits['${_edit}day'] case [final String day] when day.compareTo(worked.day.iso) > 0) {
      edits.remove('${_edit}day');
    }
  }
  // A Beancount file from before there were investments in an account doesn't say how they are sold.
  if (worked is Open) {
    if (edits[editOf('booking')] case []) edits.remove(editOf('booking'));
  }
  // Once a person has changed a transaction, the bank's text in it stays as they saw it.
  final keepsText = isWhole && edits.isNotEmpty && worked is Transaction;
  return _withEdits({...fields, if (keepsText) 'narration': ?own['narration']}, edits);
}

/// The fields [own] of an entry in a Beancount file, but with the accounts that the app has [worked]
/// out where the file has something to review. An older version left more of that to a person, so
/// nobody chose it.
Fields _asSorted(Fields own, Fields worked) {
  if ((own['postings'], worked['postings'])
      case (final List<Object?> before, final List<Object?> now)
      when before.length == now.length && !sameJson(before, now)) {
    bool isSorted(Fields a, Fields b) =>
        sameJson(a, b) ||
        (a['account'] == expensesToReview || a['account'] == incomeToReview) &&
            const {
              capitalGains,
              tradeFees,
              vestedShares,
              dividendIncome,
              elsewhere,
            }.contains(b['account']) &&
            sameJson({...a, 'account': null}, {...b, 'account': null});
    if (before.indexed.every((p) => isSorted(p.$2 as Fields, now[p.$1] as Fields))) {
      return {...own, 'postings': now, 'flag': ?worked['flag']};
    }
  }
  return own;
}

Fields _withEdits(Fields fields, Fields edits) => {
  ...fields,
  _made: true,
  ...edits,
  for (final MapEntry(:key, :value) in edits.entries)
    key.substring(_edit.length): (value! as List<Object?>).firstOrNull,
};

// ---- Matches

/// The entry of a person that an entry stands for, and the other side of the transfer it is in.
String? typedIn(Fields fields) => _matchIn(fields)?['typed'] as String?;
String? partnerIn(Fields fields) => _matchIn(fields)?['partner'] as String?;
Fields? _matchIn(Fields fields) => fields[_match] as Fields?;

/// An entry as it would be if it wasn't matched, with what a person chose.
Fields withoutMatch(Fields fields) => switch (_matchIn(fields)) {
  {'alone': final Fields alone} => {
    for (final MapEntry(:key, :value) in fields.entries)
      if (!_isOwn(key) && key != _match) key: value,
    ...alone,
    for (final MapEntry(:key, :value) in editsIn(fields).entries)
      key.substring(_edit.length): (value! as List<Object?>).firstOrNull,
  },
  _ => fields,
};

/// The fields for an entry that is [alone] without a match and has the fields [own] with it.
///
/// What a person chose is only in `edit.<field>`, so that it doesn't stay in `alone` after an undo.
/// If the entry [isInFile], what belongs there otherwise is known.
Fields asMatched(
  Fields alone,
  Fields own, {
  required bool isInFile,
  String? typed,
  String? partner,
}) {
  final chosen = isInFile ? chosenIn(alone) : const <String>{};
  return {
    for (final MapEntry(:key, :value) in alone.entries)
      if (!_isOwn(key)) key: value,
    ...own,
    _match: {
      'typed': ?typed,
      'partner': ?partner,
      'alone': {
        for (final MapEntry(:key, :value) in _own(alone).entries)
          if (!chosen.contains(key)) key: value,
      },
    },
  };
}

/// The fields that a person chose.
Set<String> chosenIn(Fields fields) => {
  for (final field in fields.keys)
    if (field.startsWith(_edit)) field.substring(_edit.length),
};

/// An entry without what it has from a transfer that a Beancount file tells of, and the links that
/// say so. The app works out the rest again, if it is still true.
///
/// What a match of another device left behind goes too, but a link among that says nothing.
(Fields, Set<String> links) withoutTransfer(Fields now) {
  final isLeft = isMade(now) && !now.containsKey(editOf('postings')) && _hasInTransit(now);
  if (!isLeft &&
      !_hasTransferLink(now['links']) &&
      !_hasTransferLink((now[editOf('links')] as List?)?.firstOrNull)) {
    return (now, const {});
  }
  final links = <String>{}, edits = editsIn(now);
  final chosen = {
    for (final MapEntry(:key, :value) in edits.entries)
      key.substring(_edit.length): (value! as List<Object?>).firstOrNull,
  };
  final cleaned = _hasTransferLink(chosen['links']) ? _settledBack(chosen, links) : chosen;
  for (final field in ['flag', 'links', 'postings']) {
    if (sameJson(chosen[field], cleaned[field])) continue;
    final value = cleaned[field];
    // Then a person chose nothing there.
    final isUsual = field == 'flag' || field == 'postings' && (value! as List).length == 2;
    value == null || isUsual ? edits.remove(editOf(field)) : edits[editOf(field)] = [value];
  }
  final own = isLeft || _hasTransferLink(now['links'])
      ? _settledBack(_own(now), now[_imported] == true ? links : {})
      : _own(now);
  return (
    {
      for (final MapEntry(:key, :value) in now.entries)
        if (!key.startsWith(_edit) && !_isOwn(key)) key: value,
      ...own,
      ...edits,
    }..removeWhere((_, value) => value == null),
    links,
  );
}

bool _hasTransferLink(Object? links) =>
    links is List && links.any((link) => isTransferLink(link as String));

bool _hasInTransit(Fields fields) =>
    ((fields['postings'] ?? const []) as List).any((p) => (p as Fields)['account'] == inTransit);

/// [fields] with what is in transit back where it was, and with their transfer links in [found].
Fields _settledBack(Fields fields, Set<String> found) {
  final links = ((fields['links'] ?? const []) as List).cast<String>();
  found.addAll(links.where(isTransferLink));
  return {
    ...fields,
    'links': _ownLinks(links),
    if (_hasInTransit(fields)) ...{
      if (fields['flag'] == '*') 'flag': '!',
      'postings': [
        for (final p in (fields['postings']! as List).cast<Fields>())
          p['account'] == inTransit ? _outOfTransit(p) : p,
      ],
    },
  };
}

Fields _outOfTransit(Fields posting) => outOfTransit(
  Posting.fromJson(posting, const PlainAccounts()),
  (number) => number?.isNegative ?? false ? incomeToReview : expensesToReview,
).toJson(const PlainAccounts());

/// The [patch] of a person for an entry that stays a side of a transfer. What is in transit is there
/// because of the transfer and not because they chose that, so without it nobody has settled it.
Fields withoutTransit(Fields patch) {
  if (!_hasInTransit(patch)) return patch;
  final {'postings': postings, 'flag': flag} = _settledBack(patch, {});
  return {
    ...patch,
    'postings': postings,
    'flag': flag,
    editOf('postings'): [postings],
    // It is only settled as long as the transfer is there.
    if (flag != patch['flag']) editOf('flag'): null,
  };
}

/// Notes in an entry that only the link [transferLink] tells of its transfer.
Fields withLink(Fields fields, String link) => {
  ...fields,
  '${_edit}links': [
    [...?(fields['links'] as List?), link],
  ],
};

/// What has to change for an item saved with the fields [now] to have those [wanted]. Null if
/// nothing has to.
Fields? changesBetween(Fields now, Fields wanted) {
  final patch = {
    for (final field in {...now.keys, ...wanted.keys})
      if (!sameJson(now[field], wanted[field])) field: wanted[field],
  };
  return patch.isEmpty ? null : patch;
}
