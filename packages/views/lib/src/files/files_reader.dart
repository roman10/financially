import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';

/// What a ledger learned from the files in it, and what helps to read the next ones: formats of the
/// person's own by id, and passwords.
typedef KnownFromFiles = ({Map<String, String> formats, Set<String> passwords});

/// That of one ledger, for files that turn out to belong to it while another one is open.
class KnownFromFilesQuery extends LedgerQuery<KnownFromFiles> {
  const KnownFromFilesQuery();

  @override
  KnownFromFiles answer(LedgerNow now) =>
      (formats: now.ledger.formats, passwords: now.ledger.filePasswords);
}

/// Reads files with every format and password that is known here.
class FilesReader {
  FilesReader(
    LedgerNow now, {
    this.passwords = const [],
    List<KnownFromFiles> others = const [],
    Format? isNew,
  }) : _ledger = now.ledger,
       _here = now.formatsHere(),
       _then = {
         for (final (:formats, passwords: _) in others)
           for (final format in LedgerNow.formatsFrom(formats)) format.id: format,
         for (final format in now.formatsKept()) format.id: format,
         ?isNew?.id: ?isNew,
       };

  /// [isNew] is a format that a person has just made, where there is no folder that has it now.
  final Ledger _ledger;

  /// Tried one after the other on a PDF that is locked.
  final List<String> passwords;

  /// Those that come with the app, or what the person put in their place. A format of the person's own
  /// is only tried on what none of these fits, because the app can have one for the same files by now,
  /// but see [_inItsAccount].
  late final List<Format> _first = [
    for (final format in _here)
      if (!LedgerNow.isOwn(format)) format,
  ];

  /// Those and the person's own on this computer.
  final List<Format> _here;

  /// Those of ledgers, by id. They are only tried on what nothing else fits, because nobody can take
  /// one out again.
  final Map<String, Format> _then;

  /// Throws a [NotRecognised] if it can't be read.
  StatementFile read(String name, Uint8List bytes) {
    try {
      return _inItsAccount(name, bytes, readStatement(name, bytes, _first, passwords: passwords));
    } on NotRecognised catch (e) {
      if (!e.isUnknown || _here.length == _first.length && _then.isEmpty) rethrow;
    }
    try {
      return readStatement(name, bytes, _here, passwords: passwords);
    } on NotRecognised catch (e) {
      if (!e.isUnknown || _then.isEmpty) rethrow;
      try {
        return readStatement(name, bytes, [..._then.values], passwords: passwords);
      } on NotRecognised {
        // What is closest among all that are here says more.
        throw e;
      }
    }
  }

  /// Reads a file that is here already, once more. It stays in its account, whatever fits it now.
  StatementFile readAgain(String name, Uint8List bytes, {required String? format}) {
    final file = read(name, bytes);
    final before = file.format == format ? null : _own[format];
    if (before == null) return file;
    final as = readStatement(name, bytes, [before], passwords: passwords);
    return _accountsIn(as).containsAll(_accountsIn(file)) ? file : as;
  }

  /// [file], which a format of the app read, or what a format of the person's own says of it if that
  /// has read the files of this account so far.
  ///
  /// The app's can tell the number of an account that the person's own doesn't know, or call the bank
  /// something else. That would be another account, without what came before, what the person said
  /// about it, and the rows they sorted.
  StatementFile _inItsAccount(String name, Uint8List bytes, StatementFile file) {
    if (_own.isEmpty) return file;
    final accounts = _accountsIn(file);
    if (_held.any(accounts.contains)) return file;
    for (final MapEntry(key: id, value: fileId) in _readWithOwn.entries) {
      if (!(_isSameLayout[(id, file.format)] ??= _fits(file.format, fileId))) continue;
      try {
        final as = readStatement(name, bytes, [_own[id]!], passwords: passwords);
        return _accountsIn(as).containsAll(accounts) ? file : as;
      } on NotRecognised {
        // It is of another kind.
      }
    }
    return file;
  }

  /// Whether the format [id] fits the file [fileId], which is here. A format without the names of any
  /// columns fits files of several banks, so that it fits a new file says little.
  bool _fits(String id, String fileId) {
    final bytes = _ledger.fileBytes(fileId);
    if (bytes == null) return false;
    try {
      readStatement(
        '',
        bytes,
        [..._first.where((format) => format.id == id)],
        passwords: [?_ledger.filePassword(fileId)],
      );
      return true;
    } on NotRecognised {
      return false;
    }
  }

  /// By the id of a format of the person's own and that of one of the app.
  final _isSameLayout = <(String, String), bool>{};

  late final Map<String, Format> _own = {
    for (final format in _then.values) format.id: format,
    for (final format in _here)
      if (LedgerNow.isOwn(format)) format.id: format,
  };

  /// A file that is here for each of [_own] that has read any.
  late final Map<String, String> _readWithOwn = {
    for (final Item(:id, :fields) in _ledger.changes.all('file'))
      if (fields['format'] case final String format when _own.containsKey(format)) format: id,
  };

  late final Set<String> _held = {
    for (final state in _ledger.bankAccounts) _accountOf(state.account),
  };

  static Set<String> _accountsIn(StatementFile file) => {
    for (final Statement(:account) in file.statements) _accountOf(account),
  };

  /// The same for all accounts of one kind that a person told apart, because a file doesn't say
  /// which it is about.
  static String _accountOf(BankAccount account) => bankAccountId(
    BankAccount(bank: account.bank, number: account.number, ledgerAccount: account.ledgerAccount),
  );

  /// The one that read [file], if it is a person's own.
  Format? ownFormatOf(StatementFile file) => [
    ..._here,
    ..._then.values,
  ].where((format) => format.id == file.format && LedgerNow.isOwn(format)).firstOrNull;
}
