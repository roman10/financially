import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';
import '../shared/words.dart';
import 'history.dart';

/// Why nothing of a file is in the ledger, although it looks like a statement.
enum WhyNotIn {
  /// No format fits it, and nobody can label its columns, as in a PDF.
  unread,

  /// Nobody has said yet what its columns are.
  columns,

  /// Nobody has said yet whether what the app makes of its columns is right.
  layout,

  /// Nobody has given its password yet.
  locked,

  /// Nobody has said yet which account it is of.
  account,
}

/// A file with a bank's rows that somebody gave the app, and that nothing was taken from.
class FileNotIn {
  const FileNotIn({
    required this.id,
    required this.name,
    required this.why,
    this.bank,
    this.history,
  });

  /// The one that it would have in the ledger, which is made from what is in it.
  final String id;

  /// With its place in the folder that was imported.
  final String name;
  final WhyNotIn why;

  /// Null if nothing says it.
  final String? bank;

  /// Null unless it is a list of payments that the bank has better files for.
  final History? history;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

/// Files of one bank that aren't in the ledger for the same reason.
class NotIn {
  const NotIn({
    required this.bank,
    required this.files,
    required this.why,
    required this.readsTables,
  });

  /// Null if nothing says it.
  final String? bank;
  final List<FileNotIn> files;

  final WhyNotIn why;

  /// Whether the app reads other files of this bank than PDFs.
  final bool readsTables;

  /// What to get in place of [files], if they are lists of payments. Null if they are something else.
  StatementsToGet? get instead => why == WhyNotIn.unread && readsTables
      ? StatementsToGet.of(bank, [for (final of in files) ?of.history])
      : null;

  /// Whether the person can add something that the app reads.
  bool get canAdd => why != WhyNotIn.unread || readsTables;

  /// The files of this bank that the app reads: `CSV`, or `CSV or Excel`.
  String get tables => _where.containsKey(bank) ? 'CSV' : 'CSV or Excel';

  /// What they can do about it, in plain sentences. [canLabelHere] is as in `FileLeft.why`.
  String how({required bool canLabelHere}) {
    final isOne = files.length == 1, it = isOne ? 'it' : 'them';
    final these = isOne ? 'this PDF' : 'these PDFs';
    if (instead case final instead?) return instead.why(isOne: isOne);
    return switch (why) {
      WhyNotIn.columns when canLabelHere => 'Add $it again, and say what the columns are.',
      WhyNotIn.columns => 'Add $it on your computer, where you can say what the columns are.',
      WhyNotIn.layout => 'Add $it again, and say whether Pursefolk understands $it.',
      WhyNotIn.locked => 'Add $it again, and type the password.',
      WhyNotIn.account =>
        'Add $it again, and say which account ${isOne ? 'it is' : 'they are'} of.',
      WhyNotIn.unread when readsTables => [
        'Pursefolk reads $bank’s $tables files, but not $these.',
        _where[bank] ?? 'Get the same months from $bank as $tables, and add those.',
      ].join(' '),
      WhyNotIn.unread =>
        'Pursefolk can’t read $these${bank == null ? '' : ' from $bank'} yet, so this money isn’t '
            'counted. If ${bank ?? 'your bank'} also offers CSV or Excel, try that instead.',
    };
  }

  /// This one without the files in [ids]. Null if there are no others.
  NotIn? without(Set<String> ids) {
    final left = [...files.where((file) => !ids.contains(file.id))];
    return left.isEmpty ? null : NotIn(bank: bank, files: left, why: why, readsTables: readsTables);
  }

  /// `2 files from Wise`
  String get said => [counted(files.length, 'file'), if (bank != null) 'from $bank'].join(' ');

  /// `Wise, 2 files`
  String get title => [?bank, counted(files.length, 'file')].join(', ');
  List<String> get names => [for (final file in files) file.name.split('/').last];
}

/// What isn't in the ledger yet of what this device was given, by bank.
///
/// It is kept on this device only, because no other one can add the files. It goes once a file is in, or
/// once as many files of that bank came after it, such as the CSV files in place of PDFs. A list of
/// payments goes once they are in, see [History.isIn]. What is left a person can leave out, see [LeaveOut].
class NotInQuery extends LedgerQuery<List<NotIn>> {
  const NotInQuery();

  @override
  List<NotIn> answer(LedgerNow now) => notIn(now);
}

/// How many files there are in all of [some].
int countOfFiles(List<NotIn> some) => some.fold(0, (sum, of) => sum + of.files.length);

const _kind = 'not-in', _leftOut = 'leftOut';

List<NotIn> notIn(LedgerNow now) => _notIn(now, leftOut: false);

/// The files that a person left out, which they can still take back.
class LeftOutQuery extends LedgerQuery<List<NotIn>> {
  const LeftOutQuery();

  @override
  List<NotIn> answer(LedgerNow now) => _notIn(now, leftOut: true);
}

List<NotIn> _notIn(LedgerNow now, {required bool leftOut}) {
  final kept = now.ledger.local.all(_kind);
  if (kept.isEmpty) return const [];
  final held = {for (final file in now.ledger.changes.all('file')) file.id};
  final waiting = <String?, List<(FileNotIn, int before)>>{};
  for (final MapEntry(key: id, value: fields) in kept.entries) {
    final why = WhyNotIn.values.asNameMap()[fields['why']];
    if (why == null || held.contains(id) || (fields[_leftOut] == true) != leftOut) continue;
    final bank = fields['bank'] as String?;
    (waiting[bank] ??= []).add((
      FileNotIn(
        id: id,
        name: fields['name'] as String? ?? 'A file',
        why: why,
        bank: bank,
        history: History.fromFields(fields['history']),
      ),
      fields['before'] as int? ?? 0,
    ));
  }
  final filesOf = _filesOfBanks(now);
  final periods = _periodsOfBanks(now);
  final formats = waiting.isEmpty ? const <Format>[] : now.formats();
  final groups = <(String?, WhyNotIn, bool), List<FileNotIn>>{};
  for (final MapEntry(key: bank, value: files) in waiting.entries) {
    final before = [for (final (_, before) in files) before].reduce((a, b) => a > b ? a : b);
    final came = (filesOf[bank] ?? 0) - before, isSettled = bank != null && came >= files.length;
    for (final (file, _) in files) {
      // One download can have several files of the same months, so a count says nothing of the others.
      final isIn = switch (file.history) {
        null => isSettled,
        final history => history.isIn(periods[bank] ?? const []),
      };
      if (!isIn) (groups[(bank, file.why, file.history != null)] ??= []).add(file);
    }
  }
  return [
    for (final MapEntry(key: (bank, why, _), value: files) in groups.entries)
      NotIn(
        bank: bank,
        files: files..sort((a, b) => a.name.compareTo(b.name)),
        why: why,
        readsTables: formats.any((of) => of.bank == bank && of.pdfEnd == null),
      ),
  ]..sort((a, b) {
    // What can be put right first, and then as the names are.
    if (a.canAdd != b.canAdd) return a.canAdd ? -1 : 1;
    return (a.bank ?? '\uffff').toLowerCase().compareTo((b.bank ?? '\uffff').toLowerCase());
  });
}

/// How many files of each bank the ledger has.
Map<String, int> _filesOfBanks(LedgerNow now) {
  final files = <String, Set<Object?>>{};
  for (final statement in now.ledger.changes.all('statement')) {
    if (statement.fields case {'bank': final String bank, 'file': final Object file}) {
      (files[bank] ??= {}).add(file);
    }
  }
  return {for (final MapEntry(:key, :value) in files.entries) key: value.length};
}

typedef _Period = ({String currency, Day first, Day last});

/// The first and the last day of the rows in each statement of each bank.
Map<String, List<_Period>> _periodsOfBanks(LedgerNow now) {
  final periods = <String, List<_Period>>{};
  for (final statement in now.ledger.changes.all('statement')) {
    if (statement.fields case {
      'bank': final String bank,
      'currency': final String currency,
      'first': final String first,
      'last': final String last,
    }) {
      (periods[bank] ??= []).add((
        currency: currency,
        first: Day.parse(first),
        last: Day.parse(last),
      ));
    }
  }
  return periods;
}

/// Where a bank has the CSV files that the app reads, if that is known.
const _where = {
  'Wise':
      'In Wise, open Statements and reports, make a statement for each currency, and choose CSV.',
};

/// Remembers [files], which weren't imported, and forgets those that were [taken].
void keepNotIn(LedgerNow now, List<FileNotIn> files, {required List<String> taken}) {
  final before = now.ledger.local.all(_kind);
  final done = taken.where(before.containsKey);
  if (files.isEmpty && done.isEmpty) return;
  final filesOf = _filesOfBanks(now);
  now.ledger.local.put(_kind, {
    for (final id in done) id: null,
    for (final FileNotIn(:id, :name, :why, :bank, :history) in files)
      id: {
        'name': name,
        'why': why.name,
        'bank': ?bank,
        'before': filesOf[bank] ?? 0,
        'history': ?history?.toFields(),
      },
  });
}

/// The person doesn't need these files in the ledger. They stay known, so that it can be taken back.
class LeaveOut extends LedgerChange<Message> {
  const LeaveOut(this.of);
  final NotIn of;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    _mark(now, of, isLeftOut: true);
    return Message('Left out ${of.said}', also: ('Undo', PutBack(of)));
  }
}

/// The person needs files after all that they left out.
class PutBack extends LedgerChange<Message> {
  const PutBack(this.of);
  final NotIn of;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    _mark(now, of, isLeftOut: false);
    return Message('${of.said} ${of.files.length == 1 ? 'isn’t' : 'aren’t'} in yet');
  }
}

/// A file that came in meanwhile stays forgotten.
void _mark(LedgerNow now, NotIn of, {required bool isLeftOut}) {
  final kept = now.ledger.local.all(_kind);
  now.ledger.local.put(_kind, {
    for (final FileNotIn(:id) in of.files)
      if (kept[id] case final fields?)
        id: isLeftOut ? {...fields, _leftOut: true} : ({...fields}..remove(_leftOut)),
  });
}

/// Nobody has to add these files any more, by their [FileNotIn.id], because their import was taken back.
class ForgetNotIn extends LedgerChange<void> {
  const ForgetNotIn(this.ids);
  final List<String> ids;

  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.local.put(_kind, {for (final id in ids) id: null});
}

/// Banks whose files the app can't read yet. Only for saying which they are from.
const _others = {'Aspire', 'Maybank', 'PayPal', 'Revolut', 'Standard Chartered'};

/// Every bank that the app knows by name.
Set<String> banksKnown(Iterable<Format> formats) => {
  for (final format in formats) format.bank,
  ..._others,
};

/// The bank that a file is from, by its [name] with its folders or else by its first lines, in [top].
/// Null if they don't say.
String? bankOfFile(String name, List<String> top, Iterable<Format> formats) {
  final banks = banksKnown(formats);
  // The name of the file says more than those of the folders it is in.
  return bankNamedIn([...name.split(RegExp(r'[/\\]')).reversed, ...top], banks);
}
