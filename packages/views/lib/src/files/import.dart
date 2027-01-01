import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;

import '../ledger/cancellation.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'accounts.dart';
import 'files_reader.dart';
import 'history.dart';
import 'labelling.dart';
import 'locked_file.dart';
import 'new_layout.dart';
import 'not_in.dart';
import 'table_file.dart';

/// How far an import is.
class ImportProgress {
  const ImportProgress(this.done, this.count, this.file);

  /// How many of the files have been read, of all that were found. Nothing is saved before the
  /// last one.
  final int done, count;

  /// What the last one that was read is about, or its name if it couldn't be read. Empty before the
  /// first.
  final String file;
}

/// A file that was read. All of its rows can have been there before.
class FileTaken {
  const FileTaken({
    required this.id,
    required this.name,
    required this.added,
    required this.alreadyThere,
    this.notes = const [],
  });

  /// Null for a Beancount file with nothing new in it.
  final String? id;
  final String name;
  final int added, alreadyThere;

  /// What a person should look at in a Beancount file. A bank's file has them in its `FileShown`.
  final List<String> notes;
}

/// A file that nothing was taken from.
class FileLeft {
  const FileLeft(
    this.name,
    this.reasons, {
    this.isUnknown = false,
    this.isLikeStatement = true,
    this.table,
    this.id,
    this.bank,
    this.history,
  });
  final String name;

  /// In plain sentences.
  final List<String> reasons;

  /// Whether the app only lacks a format for it.
  final bool isUnknown;

  /// Whether it could be a statement of a bank. If not, nobody has to do anything about it.
  final bool isLikeStatement;

  /// What is in it, if a person can label its columns.
  final TableFile? table;

  /// The one that it would have in the ledger. Null if nobody could open it.
  final String? id;

  /// The bank that it is from. Null if nothing says it.
  final String? bank;

  /// As in [FileNotIn].
  final History? history;

  /// Whether money may be missing because of it.
  bool get isMissed => isUnknown && isLikeStatement;

  /// Whether it is in a [NotIn] by itself, because nobody can do anything about it as it is.
  bool get isUnread => isMissed && table == null && id != null;

  /// Whether labelling its columns would help.
  bool get canLabel => isUnknown && isLikeStatement && table != null;

  /// Why nothing was taken from it, in plain sentences. [canLabelHere] is whether this device has the
  /// screen for that, which needs more room than a phone has.
  String why({required bool canLabelHere}) => switch (this) {
    FileLeft(isUnknown: false) => reasons.join(' '),
    FileLeft(isLikeStatement: false) => 'This doesn’t look like a statement, so it was left alone.',
    FileLeft(table: null) =>
      'This looks like a statement that Pursefolk can’t read yet. If your bank also offers CSV or '
          'Excel, try that instead.',
    _ when canLabelHere =>
      'Pursefolk doesn’t know this layout yet. Say what its columns are, and it can read this file '
          'and the next ones like it.',
    _ =>
      'Pursefolk doesn’t know this layout yet. Import the same file on your computer, where you '
          'can say what its columns are.',
  };
}

/// Files that only a person can tell the account of, because they give no number for it. One answer is
/// for all of them, see [SaveAnswered]. Nothing of them is saved yet.
class AccountAsked {
  const AccountAsked({
    required this.bank,
    required this.files,
    required this.first,
    required this.last,
    required this.known,
  });
  final String bank;

  /// As they were read, so that they can be saved without the files.
  final List<ReadFile> files;
  List<String> get names => [for (final file in files) file.name];

  /// The days of the first and the last row.
  final Day? first, last;

  /// The accounts they can be of, if it isn't another one.
  final List<({String label, String name})> known;

  /// Whether another account can be called what somebody [typed].
  static bool isName(String typed) => typed.contains(_letter);
  static final _letter = RegExp(r'[\p{L}\p{Nd}]', unicode: true);

  /// `3 Nov to 12 Dec`
  String period(Day today) => switch ((first, last)) {
    (final first?, final last?) when first != last => '${first.near(today)} to ${last.near(today)}',
    (final day?, _) => day.near(today),
    _ => '',
  };

  /// Why it is asked, in plain sentences.
  String why(Day today) {
    final period = this.period(today), it = files.length == 1 ? 'It doesn’t' : 'They don’t';
    return '$bank${period.isEmpty ? '' : ', $period'}. $it say which account this is, and '
        '${known.length == 1 ? 'the rows don’t go on from ${known.single.name}. Files in '
                  'between can be missing, or it is another account.' : 'it can be one of several.'}';
  }
}

/// What came of an import.
class ImportReport extends Message {
  const ImportReport(
    super.text, {
    super.undo,
    required this.taken,
    required this.left,
    this.asked = const [],
    this.locked = const [],
    this.layouts = const [],
    this.learned,
    required this.otherKinds,
    required this.isFirst,
    this.batches = const [],
    this.elsewhere = 0,
    this.notIn = const [],
  });
  final List<FileTaken> taken;
  final List<AccountAsked> asked;

  /// Those that need a password first. Nothing of them is saved yet, see [ReadFiles.unlocking].
  final List<LockedFile> locked;

  /// Those with a layout that is new to the app. Nothing of them is saved yet, see [KeepFormat].
  final List<LayoutAsked> layouts;
  final List<FileLeft> left;

  /// The bank whose layout a person has just explained. Null if that isn't what it is about.
  final String? learned;

  /// How many files in folders weren't opened, because banks don't give that kind.
  final int otherKinds;

  /// Whether the ledger had no files before.
  final bool isFirst;

  /// Everything that has to be taken back to undo it.
  final List<String> batches;

  /// How many of the files went to other ledgers.
  final int elsewhere;

  /// The [FileNotIn.id] of each file that wasn't imported when this was made.
  final List<String> notIn;

  int get added => taken.fold(0, (sum, file) => sum + file.added);

  /// How many rows of the files were there before.
  int get alreadyThere => taken.fold(0, (sum, file) => sum + file.alreadyThere);

  /// Whether it is about no file at all, but for those that a person is asked about.
  bool get isEmpty => taken.isEmpty && left.isEmpty;

  /// Whether a person has to say something first.
  bool get isAsking => asked.isNotEmpty || locked.isNotEmpty || layouts.isNotEmpty;

  /// Those whose columns a person can explain in some way.
  Iterable<TableFile> get tables => [
    for (final layout in layouts) ...layout.tables,
    for (final file in left)
      if (file.canLabel) file.table!,
  ];

  /// Those that are in the ledger now.
  Iterable<String> get fileIds => taken.map((file) => file.id).nonNulls;

  /// This one with what [next] did after it, once a person had said more about some of its files.
  ImportReport and(ImportReport next) => ImportReport(
    next.text,
    taken: [...taken, ...next.taken],
    left: [...left, ...next.left],
    asked: next.asked,
    locked: next.locked,
    layouts: next.layouts,
    learned: next.learned ?? learned,
    otherKinds: otherKinds,
    isFirst: isFirst,
    batches: [...batches, ...next.batches],
    elsewhere: elsewhere,
    notIn: {...notIn, ...next.notIn}.toList(),
  );

  /// This one with only these questions left, and with these files that nothing was taken from.
  ImportReport asking({
    required List<AccountAsked> asked,
    required List<LockedFile> locked,
    required List<LayoutAsked> layouts,
    List<FileLeft>? left,
  }) => ImportReport(
    text,
    undo: undo,
    taken: taken,
    left: left ?? this.left,
    asked: asked,
    locked: locked,
    layouts: layouts,
    learned: learned,
    otherKinds: otherKinds,
    isFirst: isFirst,
    batches: batches,
    elsewhere: elsewhere,
    notIn: notIn,
  );

  /// How many of [left] can have money that is missing now, and are still in [waiting].
  int missedAmong(List<NotIn> waiting) {
    final ids = {
      for (final NotIn(:files) in waiting)
        for (final file in files) file.id,
    };
    return left.where((file) => file.isMissed && ids.contains(file.id)).length;
  }

  /// What it is, over a page about it. [accounts] is how many are in the files that were read, and
  /// [missed] how many files aren't in, see [missedAmong].
  String title(int accounts, {int missed = 0}) {
    if (taken.isEmpty && locked.isNotEmpty) return needPassword(locked.length);
    if (taken.isEmpty && asked.isNotEmpty) return 'Which account is this?';
    if (layouts.isNotEmpty && locked.isEmpty && asked.isEmpty) {
      if (taken.isEmpty && layouts.length == 1) return layouts.single.question;
      final need = needAnswers(layouts);
      return taken.isEmpty ? need : '${counted(taken.length, 'file is', 'files are')} in. $need.';
    }
    if (taken.isEmpty && elsewhere > 0) return '${counted(left.length, 'file')} not read';
    if (taken.isEmpty) {
      return left.isEmpty ? 'There is no file from a bank there' : 'None of it could be read';
    }
    if (missed > 0) {
      final read = taken.length + elsewhere;
      return '$read of ${counted(read + missed, 'file')} ${read == 1 ? 'is' : 'are'} in';
    }
    final files = counted(taken.length, 'file');
    return accounts == 0 ? '$files read' : '${counted(accounts, 'account')} found in $files';
  }

  /// What the accounts and files on that page don't say themselves. Can be empty.
  String get about {
    final there = alreadyThere;
    return [
      if (taken.isNotEmpty) added == 0 ? 'Nothing in it was new.' : '${counted(added, 'new row')}.',
      if (added > 0 && there > 0)
        '${counted(there, 'row was', 'rows were')} there already, and '
            '${there == 1 ? 'isn’t' : 'aren’t'} counted twice.',
      if (learned case final bank? when taken.isNotEmpty)
        'The next file like this from $bank is read without asking.',
      if (otherKinds > 0)
        '${counted(otherKinds, 'other file')} left alone, because '
            '${otherKinds == 1 ? 'it isn’t' : 'they aren’t'} CSV, Excel or PDF.',
      if (isEmpty && !isAsking)
        'Look for CSV, Excel or PDF files on your bank’s site, under statements or transactions.',
    ].join(' ');
  }
}

/// What [missed] files that aren't in mean for the numbers, after an import of others.
String untilAllAreIn(int missed) =>
    'What you see won’t be complete until the other ${missed == 1 ? 'one is' : '$missed are'} in.';

/// `2 files need a password`
String needPassword(int files) => counted(files, 'file needs a password', 'files need a password');

/// `12 files need one answer`
String needAnswers(List<LayoutAsked> layouts) {
  final files = layouts.fold(0, (sum, of) => sum + of.files.length);
  return '${counted(files, 'file needs', 'files need')} '
      '${layouts.length == 1 ? 'one answer' : '${layouts.length} answers'}';
}

/// What came of an import in one sentence, and what is behind that, for a page with room for little
/// else. [accounts] are those in the files, and [missed] is as in [ImportReport.title].
({String title, String about}) importInShort(
  ImportReport report,
  List<AccountInFiles> accounts, {
  int missed = 0,
}) {
  final ImportReport(:taken, :left, :added, :alreadyThere) = report;
  final isOne = taken.length == 1,
      where = switch (accounts) {
        [] => '',
        [final only] => ' in ${only.title}',
        _ => ' in ${counted(accounts.length, 'account')}',
      };
  if (taken.isEmpty) {
    return left.isEmpty
        ? (
            title: 'There was nothing to add',
            about: 'Choose a CSV, Excel or PDF file of your bank.',
          )
        : (
            title: left.length == 1 ? 'This file couldn’t be read' : 'None of them could be read',
            about: 'Nothing was added.',
          );
  }
  if (added == 0) {
    return (
      title: 'Nothing in ${isOne ? 'it' : 'them'} was new',
      about: alreadyThere == 0
          ? 'There are no rows in ${isOne ? 'it' : 'them'}.'
          : '${alreadyThere == 1 ? 'Its one row is' : 'All $alreadyThere rows are'}$where already. '
                'Nothing is counted twice.',
    );
  }
  return (
    title: '${counted(added, 'new row')}$where',
    about: [
      if (missed > 0) untilAllAreIn(missed),
      if (accounts case [AccountInFiles(:final isWhole)])
        isWhole
      else if (accounts.where((account) => account.needsYou).length case final count when count > 0)
        '${counted(count, 'account needs', 'accounts need')} a look.',
      if (alreadyThere > 0)
        '${counted(alreadyThere, 'row was', 'rows were')} there already, and '
            '${alreadyThere == 1 ? 'isn’t' : 'aren’t'} counted twice.',
      if (report.learned case final bank?)
        'The next file like this from $bank is read without asking.',
    ].join(' '),
  );
}

/// A bank's file that was read. Nothing of it is saved yet.
class ReadFile {
  const ReadFile(this._file, this._at, this._ownFormat);
  final StatementFile _file;

  /// The format that read it, unless that comes with the app.
  final Format? _ownFormat;

  /// With its place in the folder that was imported.
  String get name => _file.name;

  /// Its place among all that were read with it.
  final int _at;
}

/// Files that are about the same accounts, or a Beancount file by itself.
class FilesTogether {
  const FilesTogether._(this.title, this.files, {this.beancount, this.hasNumber = true});

  /// The account, such as `UOB Card •••• 4417`, or the name of a Beancount file.
  final String title;

  /// Empty for a Beancount file.
  final List<ReadFile> files;

  /// Where the Beancount file is.
  final String? beancount;

  /// Whether its next files can be told by the number of the account.
  final bool hasNumber;

  int get count => beancount == null ? files.length : 1;

  /// Of the files, with their place in the folder that was imported.
  List<String> get names => beancount == null ? [for (final file in files) file.name] : [title];
}

/// What was found and read, before any of it is saved. It can be saved in any ledger, see [SaveFiles].
class FilesRead {
  const FilesRead._(
    this.together,
    this.left, {
    this.locked = const [],
    required this.otherKinds,
    required this.count,
    this.kept,
    this.learned,
  });
  final List<FilesTogether> together;

  /// Those that nothing was read from.
  final List<FileLeft> left;

  /// Those that need a password first.
  final List<LockedFile> locked;
  final int otherKinds;

  /// Of the files to tell the progress of.
  final int count;

  /// The id of the format that was kept to read them, see [ForgetFormat].
  final String? kept;

  /// The bank of that format, wherever it is kept.
  final String? learned;

  /// Those of banks, in the order in which they were read.
  List<ReadFile> get files =>
      [for (final of in together) ...of.files]..sort((a, b) => a._at.compareTo(b._at));

  /// Only [together], for a ledger that isn't the open one, and so with nothing else to say.
  FilesRead only(List<FilesTogether> together) => FilesRead._(
    together,
    const [],
    otherKinds: 0,
    count: together.fold(0, (sum, files) => sum + files.count),
  );

  /// Everything but what isn't in [together], which is saved elsewhere.
  FilesRead but(List<FilesTogether> together) => FilesRead._(
    together,
    left,
    locked: locked,
    otherKinds: otherKinds,
    count: count,
    learned: learned,
  );

  /// Those that another ledger may know how to read, see [ReadFiles.again].
  List<LockedFile> get unread => [
    ...locked,
    for (final FileLeft(:name, :isUnknown, :table) in left)
      if (isUnknown && table != null) LockedFile(name, table.bytes),
  ];

  /// Whether nothing is to be said about any other file.
  bool get isAllRead => left.isEmpty && locked.isEmpty;
}

/// Reads files and everything in folders, and saves nothing but the format in [keep].
///
/// It tells its [ImportProgress] after each file. Beancount files are only read when they are saved. If
/// it is cancelled, it stops after the file that is being read.
class ReadFiles extends CancellableChange<FilesRead> {
  const ReadFiles(this.paths, {this.areApart = false})
    : keep = null,
      locked = const [],
      password = null,
      before = null,
      others = const [];

  /// Keeps a format, and reads the file that it was made for with it, and those like it.
  const ReadFiles.keeping(KeepFormat this.keep)
    : paths = const [],
      areApart = true,
      locked = const [],
      password = null,
      before = null,
      others = const [];

  /// Reads files with the password that a person gave. It is kept with each of them, in the ledger that
  /// they go to, and tried on all that come after them.
  const ReadFiles.unlocking(this.locked, String this.password)
    : paths = const [],
      areApart = true,
      keep = null,
      before = null,
      others = const [];

  /// Tries [FilesRead.unread] of [before] with what [others] know, and gives everything that was read.
  const ReadFiles.again(FilesRead this.before, this.others)
    : paths = const [],
      areApart = true,
      keep = null,
      locked = const [],
      password = null;
  final List<String> paths;

  /// Whether the folders that they are in say nothing about them, see [Found].
  final bool areApart;
  final KeepFormat? keep;
  final List<LockedFile> locked;
  final String? password;
  final FilesRead? before;

  /// What the other ledgers of this device have learned.
  final List<KnownFromFiles> others;

  @override
  Future<FilesRead> makeUnless(
    Cancellation cancellation,
    LedgerNow now,
    void Function(Object) tell,
  ) async {
    // These have what is in the files already.
    if (keep != null || password != null || before != null) await cancellation.listen();
    if (keep case final keep?) {
      final kept = keep.keepIn(now);
      final (:alike, :apart) = keep.sorted();
      // Whoever cancels it from now on has to forget the format too, and so has to know which it is.
      return _read(
        now,
        [
          for (final TableFile(:name, :bytes) in [keep.file, ...alike]) (name, () async => bytes),
        ],
        tell,
        Cancellation(),
        kept: kept,
        apart: apart,
      );
    }
    Future<Uint8List> Function() given(Uint8List bytes) => () async {
      await cancellation.listen();
      return bytes;
    };
    if (password != null) {
      return _read(
        now,
        [for (final LockedFile(:name, :bytes) in locked) (name, given(bytes))],
        tell,
        cancellation,
      );
    }
    if (before case final before?) {
      return _read(
        now,
        [for (final LockedFile(:name, :bytes) in before.unread) (name, given(bytes))],
        tell,
        cancellation,
      );
    }
    final found = await Found.search(paths, areApart: areApart, check: cancellation.check);
    return _read(
      now,
      [
        for (final MapEntry(key: path, value: name) in found.bankFiles.entries)
          (name, File(path).readAsBytes),
      ],
      tell,
      cancellation,
      found: found,
    );
  }

  /// [bankFiles] are their names, with a way to get what is in them.
  Future<FilesRead> _read(
    LedgerNow now,
    List<(String, Future<Uint8List> Function())> bankFiles,
    void Function(Object) tell,
    Cancellation cancellation, {
    Found? found,
    Kept? kept,
    List<TableFile> apart = const [],
  }) async {
    final beancount = found?.beancount ?? const <String>[];
    var count = bankFiles.length + beancount.length;
    final reader = FilesReader(
      now,
      passwords: {
        ?password,
        ...now.ledger.filePasswords,
        for (final (formats: _, :passwords) in others) ...passwords,
      }.toList(),
      others: others,
      isNew: kept != null && kept.id == null ? kept.format : null,
    );
    final read = [...?before?.files], locked = <LockedFile>[];
    List<Format>? all;
    List<Format> formats() => all ??= now.formats();
    final left = <FileLeft>[
      ...?before?.left.where((of) => !of.isUnknown || of.table == null),
      // As they were, because this format isn't for them.
      for (final table in apart)
        FileLeft(
          table.name,
          const ['No format fits this file.'],
          isUnknown: true,
          table: table,
          id: Ledger.fileIdOf(table.bytes),
          bank: bankOfFile(table.name, const [], formats()),
        ),
      for (final path in found?.missing ?? const <String>[])
        FileLeft(p.basename(path), const ['It isn’t there any more.']),
      for (final (name, reason) in found?.unreadable ?? const <(String, String)>[])
        FileLeft(name, [_sentence(reason)]),
    ];

    /// Gives what to call it.
    String readOne(String name, Uint8List bytes) {
      try {
        final file = reader.read(name, bytes);
        read.add(ReadFile(file, read.length, reader.ownFormatOf(file)));
        return _about(file) ?? p.basename(name);
      } on NotRecognised catch (e) {
        final bank = e.isUnknown && e.isLikeStatement ? bankOfFile(name, e.top, formats()) : null;
        e.needsPassword
            ? locked.add(LockedFile(name, bytes))
            : left.add(
                FileLeft(
                  name,
                  e.reasons,
                  isUnknown: e.isUnknown,
                  isLikeStatement: e.isLikeStatement,
                  table: TableFile.of(name, bytes),
                  id: Ledger.fileIdOf(bytes),
                  bank: bank,
                  history: History.inLines(bank, e.lines),
                ),
              );
        return p.basename(name);
      }
    }

    var done = 0;
    tell(ImportProgress(done, count, ''));
    for (final (name, open) in bankFiles) {
      var about = p.basename(name);
      try {
        // Other questions are answered while this waits, and a cancel is heard.
        final bytes = await open();
        cancellation.check();
        final inside = unpacked(name, bytes);
        count += inside.length - 1;
        for (final (i, (name, bytes)) in inside.indexed) {
          if (i > 0) {
            tell(ImportProgress(++done, count, about));
            await cancellation.listen();
          }
          about = readOne(name, bytes);
        }
      } on NotRecognised catch (e) {
        left.add(FileLeft(name, e.reasons));
      } on FileSystemException catch (e) {
        left.add(FileLeft(name, [whyUnreadable(e)]));
      }
      tell(ImportProgress(++done, count, about));
    }
    final byStatement = {for (final file in read) file._file: file};
    return FilesRead._(
      [
        for (final files in groupByAccount([...byStatement.keys]))
          FilesTogether._(_about(files.first) ?? files.first.name, [
            for (final file in files) byStatement[file]!,
          ], hasNumber: files.first.statements.any((of) => of.account.number.isNotEmpty)),
        for (final path in beancount)
          FilesTogether._(p.basename(path), const [], beancount: path, hasNumber: false),
        ...?before?.together.where((of) => of.beancount != null),
      ],
      left,
      locked: locked,
      otherKinds:
          before?.otherKinds ?? found?.otherKinds.values.fold<int>(0, (sum, n) => sum + n) ?? 0,
      count: before?.count ?? count,
      kept: kept?.id ?? before?.kept,
      learned: kept?.format.bank ?? before?.learned,
    );
  }

  static String? _about(StatementFile file) => switch (file.statements) {
    [Statement(:final account), ...] => [
      ...account.ledgerAccount.split(':').skip(1),
      if (account.number.length >= 4) '•••• ${account.number.substring(account.number.length - 4)}',
    ].join(' '),
    _ => null,
  };

  static String _sentence(String reason) => reason[0].toUpperCase() + reason.substring(1);
}

/// Which of some files are about accounts that this ledger has. [known] is in the order of the files,
/// and null where that can't be told, because only something like it is here.
typedef Belonging = ({bool isEmpty, List<bool?> known});

class BelongingQuery extends LedgerQuery<Belonging> {
  const BelongingQuery(this.together);
  final List<FilesTogether> together;

  @override
  Object get given => together;

  @override
  Belonging answer(LedgerNow now) {
    final ledger = now.ledger;
    final bank = ledger.hasAccountsOf([
      for (final of in together) [for (final file in of.files) file._file],
    ]);
    return (
      isEmpty: ledger.entries.isEmpty && ledger.changes.all('file').isEmpty,
      known: [
        for (final (i, of) in together.indexed)
          if (of.beancount case final path?) _hasBeancount(ledger, path) else bank[i],
      ],
    );
  }

  static bool? _hasBeancount(Ledger ledger, String path) {
    try {
      return ledger.hasBeancount(path);
    } on FileSystemException {
      // Saving it says so.
      return false;
    }
  }
}

/// Saves what [ReadFiles] read: bank files as one change, and then each Beancount file as another.
///
/// It tells its [ImportProgress] after each Beancount file.
class SaveFiles extends LedgerChange<ImportReport> {
  const SaveFiles(this.read, {this.elsewhere = 0});
  final FilesRead read;

  /// How many of the files went to other ledgers.
  final int elsewhere;

  @override
  Future<ImportReport> make(LedgerNow now, void Function(Object) tell) =>
      _save(now, tell, read, elsewhere: elsewhere);

  /// [said] has the accounts that a person said.
  static Future<ImportReport> _save(
    LedgerNow now,
    void Function(Object) tell,
    FilesRead read, {
    Map<ReadFile, String> said = const {},
    int elsewhere = 0,
  }) async {
    final FilesRead(:together, :count, :otherKinds) = read;
    final ledger = now.ledger, isFirst = ledger.changes.all('file').isEmpty;
    final batches = <String>[], taken = <FileTaken>[], left = [...read.left];
    final files = read.files;
    final byStatement = {for (final file in files) file._file: file};
    final beancount = [for (final of in together) ?of.beancount];
    var done = count - beancount.length;
    final PlacedFiles(:sure, asked: unsure) = ledger.placeFiles(
      [...byStatement.keys],
      said: {for (final file in files) file._file: ?said[file]},
    );
    now.keepFormats([
      for (final ReadFile(:_ownFormat) in files)
        if (_ownFormat != null && sure.any((file) => file.format == _ownFormat.id)) _ownFormat,
    ]);
    if (sure.isNotEmpty) {
      final StatementImport(:batch, :files) = ledger.importStatements(sure);
      batches.addAll([?batch?.id]);
      for (final FileImport(:id, :name, :added, :alreadyThere) in files) {
        taken.add(FileTaken(id: id, name: name, added: added, alreadyThere: alreadyThere));
      }
    }
    for (final path in beancount) {
      await Future<void>.delayed(Duration.zero);
      final name = p.basename(path);
      try {
        final ImportResult(:batch, :added, :changed, :alreadyThere, :problems) = ledger
            .importBeancount(path);
        batches.addAll([?batch?.id]);
        taken.add(
          FileTaken(
            id: batch?.changes
                .where((change) => change.kind == 'file' && change.patch['name'] == name)
                .firstOrNull
                ?.id,
            name: name,
            added: added + changed,
            alreadyThere: alreadyThere,
            notes: [
              for (final Problem(:line, :message) in problems)
                line == null ? message : 'Line $line: $message',
            ],
          ),
        );
      } on FileSystemException catch (e) {
        left.add(FileLeft(name, [whyUnreadable(e)]));
      }
      tell(ImportProgress(++done, count, name));
    }
    final asked = _asked(ledger, unsure, byStatement);
    final (asked: layouts, left: others) = await LayoutAsked.among(left, now);
    List<Format>? all;
    List<Format> formats() => all ??= now.formats();
    final notIn = [
      for (final FileLeft(:id, :name, :bank, :table, :history, :isMissed) in others)
        if (isMissed && id != null)
          FileNotIn(
            id: id,
            name: name,
            bank: bank,
            history: history,
            why: table == null ? WhyNotIn.unread : WhyNotIn.columns,
          ),
      for (final LayoutAsked(:files, :labels) in layouts)
        for (final FileLeft(:id, :name, :bank) in files)
          if (id != null)
            FileNotIn(
              id: id,
              name: name,
              bank: bank ?? (labels.bank.isEmpty ? null : labels.bank),
              why: WhyNotIn.layout,
            ),
      for (final LockedFile(:name, :bytes) in read.locked)
        FileNotIn(
          id: Ledger.fileIdOf(bytes),
          name: name,
          bank: bankOfFile(name, const [], formats()),
          why: WhyNotIn.locked,
        ),
      for (final AccountAsked(:bank, :files) in asked)
        for (final file in files)
          FileNotIn(
            id: Ledger.fileIdOf(file._file.bytes),
            name: file.name,
            bank: bank,
            why: WhyNotIn.account,
          ),
    ];
    keepNotIn(now, notIn, taken: [for (final FileTaken(:id) in taken) ?id]);
    return ImportReport(
      _said(taken, others, asked, read.locked, layouts, elsewhere),
      undo: batches.length == 1 ? batches.single : null,
      taken: taken,
      left: others,
      asked: asked,
      locked: read.locked,
      layouts: layouts,
      learned: read.learned,
      otherKinds: otherKinds,
      isFirst: isFirst,
      batches: batches,
      elsewhere: elsewhere,
      notIn: [for (final FileNotIn(:id) in notIn) id],
    );
  }

  /// After the others are imported, because some can be of an account that came with those.
  static List<AccountAsked> _asked(
    Ledger ledger,
    List<WhichAccount> unsure,
    Map<StatementFile, ReadFile> read,
  ) {
    if (unsure.isEmpty) return const [];
    final names = Names.of(ledger);
    final byId = {
      for (final state in ledger.bankAccounts) bankAccountId(state.account): names.of(state.name),
    };
    return [
      for (final WhichAccount(:files, :known) in unsure)
        if ([
              for (final file in files)
                for (final Statement(:rows) in file.statements)
                  for (final StatementRow(:day) in rows) day,
            ]..sort()
            case final days)
          AccountAsked(
            bank: files.first.statements.first.account.bank,
            files: [for (final file in files) read[file]!],
            first: days.firstOrNull,
            last: days.lastOrNull,
            known: [
              for (final account in known)
                (
                  label: account.label,
                  name:
                      byId[bankAccountId(account)] ??
                      [account.bank, account.label].join(' ').trim(),
                ),
            ],
          ),
    ];
  }

  static String _said(
    List<FileTaken> taken,
    List<FileLeft> left,
    List<AccountAsked> asked,
    List<LockedFile> locked,
    List<LayoutAsked> layouts,
    int elsewhere,
  ) {
    if (locked.isNotEmpty) {
      return '${taken.isEmpty ? '' : '${counted(taken.length, 'file')} read. '}'
          '${needPassword(locked.length)}';
    }
    if (asked.isNotEmpty) {
      final waiting = asked.fold(0, (sum, of) => sum + of.files.length);
      return '${taken.isEmpty ? '' : '${counted(taken.length, 'file')} read. '}'
          'You have to say which account ${waiting == 1 ? '1 file is' : '$waiting files are'} of';
    }
    if (layouts.isNotEmpty) {
      return '${taken.isEmpty ? '' : '${counted(taken.length, 'file')} read. '}'
          '${needAnswers(layouts)}';
    }
    if (taken.isEmpty && elsewhere > 0) return '${counted(left.length, 'file')} not read';
    if (taken.isEmpty) {
      return left.isEmpty ? 'There is no file from a bank there' : 'None of it could be read';
    }
    final added = taken.fold(0, (sum, file) => sum + file.added);
    final read = '${counted(taken.length, 'file')} read';
    return added == 0
        ? '$read, and nothing in it was new'
        : '$read, with ${counted(added, 'new row')}';
  }
}

/// Saves the files of [ImportReport.asked], now that a person has said which accounts they are of: the
/// label of an account that is known, or what they call another one.
class SaveAnswered extends LedgerChange<ImportReport> {
  const SaveAnswered(this.answers);
  final List<(AccountAsked asked, String account)> answers;

  @override
  Future<ImportReport> make(LedgerNow now, void Function(Object) tell) {
    final read = [
      for (final (AccountAsked(:bank, :files), _) in answers) FilesTogether._(bank, files),
    ];
    return SaveFiles._save(
      now,
      tell,
      FilesRead._(
        read,
        const [],
        otherKinds: 0,
        count: read.fold(0, (sum, files) => sum + files.count),
      ),
      said: {
        for (final (asked, account) in answers)
          for (final file in asked.files) file: account,
      },
    );
  }
}

/// Reads files and everything in folders, and saves them in this ledger at once.
class ImportFiles extends LedgerChange<ImportReport> {
  const ImportFiles(this.paths);
  final List<String> paths;

  @override
  Future<ImportReport> make(LedgerNow now, void Function(Object) tell) async =>
      SaveFiles(await ReadFiles(paths).make(now, tell)).make(now, tell);
}
