import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import 'accounts.dart';
import 'bank_files.dart';
import 'command.dart';
import 'gaps.dart';

class ImportCommand extends LedgerCommand with UsesFormats {
  ImportCommand(super.out, this.formatsFolder) {
    addFormatsOption();
    argParser.addOption(
      'account',
      help:
          'Whose account the files are of, if they give no number for it: one of fin accounts, or '
          'what you call another one at that bank.',
      valueHelp: 'NAME',
    );
  }
  @override
  final String? formatsFolder;

  @override
  String get name => 'import';
  @override
  String get description =>
      'Add bank files (CSV, Excel or PDF), folders and ZIP files of them, and Beancount files with everything they '
      'include.';
  @override
  String get invocation => 'fin import <files or folders>';
  @override
  bool get creates => true;

  late final Found _found;

  /// The bank files that could be read.
  final _read = <StatementFile>[];
  final _notRecognised = <String>[];

  /// Reads everything before a new ledger is started, so that none is if there is nothing to add.
  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.isEmpty) usageException('Name the files or folders to import.');
    final formats = mergeFormats(builtInFormats(), ownFormats());
    _found = await Found.search(rest);
    if (_found.missing case [final path, ...]) {
      throw Stop('There is no file or folder at $path.');
    }
    _found.beancount.removeWhere(
      (path) => !_canRead(path, () => File(path).openSync().closeSync()),
    );
    _found.bankFiles.forEach((path, name) {
      _canRead(path, () {
        void orSay(String name, void Function() read) {
          try {
            read();
          } on NotRecognised catch (e) {
            _notRecognised.add('$name: ${e.reasons.join(' ')}');
          }
        }

        orSay(name, () {
          for (final (name, bytes) in unpacked(name, File(path).readAsBytesSync())) {
            orSay(name, () => _read.add(readStatement(name, bytes, formats)));
          }
        });
      });
    });
    if (_found.beancount.isEmpty && _read.isEmpty) {
      _sayWhatWasLeftOut();
      throw const Stop('Nothing was added, because there is no file here that can be read.');
    }
    return super.run();
  }

  bool _canRead(String path, void Function() read) {
    try {
      read();
      return true;
    } on FileSystemException catch (e) {
      _found.unreadable.add((path, whyUnreadable(e)));
      return false;
    }
  }

  @override
  int act(Ledger ledger, List<String> rest) {
    final isFine = [
      for (final path in _found.beancount) _importBeancount(ledger, path),
      if (_read.isNotEmpty) _importBankFiles(ledger),
      _sayWhatWasLeftOut(),
    ];
    return isFine.contains(false) ? 1 : 0;
  }

  bool _importBeancount(Ledger ledger, String path) {
    final ImportResult(:batch, :added, :changed, :alreadyThere, :problems) = ledger.importBeancount(
      path,
    );
    if (_found.beancount.length > 1 || _read.isNotEmpty) out.writeln('$path:');
    out.writeln('Added $added, changed $changed, already there $alreadyThere.');
    sayHowToUndo(batch);
    if (problems.isEmpty) return true;
    out.writeln('${count(problems.length, 'thing')} to look at in the file:');
    list([for (final problem in problems) '$problem']);
    return false;
  }

  bool _importBankFiles(Ledger ledger) {
    final PlacedFiles(:sure, :asked) = _place(ledger);
    final StatementImport(:batch, :files, :problems) = ledger.importStatements(sure);
    _sayFormats();
    final added = files.fold(0, (sum, file) => sum + file.added);
    final alreadyThere = files.fold(0, (sum, file) => sum + file.alreadyThere);
    out.writeln('Added ${count(added, 'row')}, already there $alreadyThere.');
    sayHowToUndo(batch);

    // By id, because the ledger can know the same file by another name.
    final notAddingUp = ledger.filesNotAddingUp;
    final isFine = _sayProblems(
      [for (final file in files) ...file.problems, ...problems],
      {
        for (final file in files)
          if (notAddingUp.contains(file.id)) file.name,
      },
    );
    _sayUnknownOpenings(ledger.bankAccounts);
    _sayAsked(ledger, asked);
    final gaps = describeGaps(ledger.book).length;
    if (gaps > 0) {
      out.writeln(
        'In ${count(gaps, 'place')} the rows don’t lead from one balance to the next. To see '
        '${gaps == 1 ? 'it' : 'them'}: fin check',
      );
    }
    return isFine && asked.isEmpty;
  }

  PlacedFiles _place(Ledger ledger) {
    final said = argResults!.option('account');
    if (said == null) return ledger.placeFiles(_read);
    final known = ledger.bankAccounts.where((state) => state.name == said).firstOrNull?.account;
    if (known != null && known.number.isNotEmpty) {
      throw Stop('The files of $said give its number, so they don’t need --account.');
    }
    if (known == null && said.contains(':')) {
      throw Stop('No bank file is about an account called $said. To see them all: fin accounts');
    }
    try {
      return ledger.placeFiles(_read, said: {for (final file in _read) file: known?.label ?? said});
    } on ArgumentError catch (e) {
      throw Stop('${e.message}');
    }
  }

  void _sayAsked(Ledger ledger, List<WhichAccount> asked) {
    if (asked.isEmpty) return;
    final names = {
      for (final state in ledger.bankAccounts) bankAccountId(state.account): state.name,
    };
    out.writeln(
      'Not added, because the bank doesn’t say which account it is, and it doesn’t go on from the '
      'one that is there. Import it again with --account and one of these, or with what you call '
      'another account:',
    );
    for (final WhichAccount(:files, :known) in asked) {
      list([for (final file in files) file.name]);
      list([
        for (final account in known)
          '  --account ${names[bankAccountId(account)] ?? account.ledgerAccount}',
      ]);
    }
  }

  /// Whether there is nothing a person has to do. [stillOff] names the files whose rows don't add
  /// up, also when the balances in other files are taken into account.
  bool _sayProblems(List<Problem> found, Set<String> stillOff) {
    final off = <String>[], toLookAt = <String>[], notes = <String>[];
    for (final StatementFile(:name, :statements) in _read) {
      for (final Statement(:proof, :missing, :currency) in statements) {
        if (proof != Proof.doesNotAddUp) continue;
        stillOff.contains(name)
            ? off.add('$name: by $missing $currency.')
            : notes.add(
                '$name: the rows miss the balance in this file by $missing $currency, but they fit '
                'the balances before and after.',
              );
      }
    }
    for (final problem in found) {
      (onlyToKnow.contains(problem.code) ? notes : toLookAt).add('$problem');
    }
    _say(off, 'file doesn’t', 'files don’t', ' add up to the bank’s own balance:');
    _say(toLookAt, 'thing', 'things', ' to look at:');
    _say(notes, 'thing', 'things', ' to know:');
    return off.isEmpty && toLookAt.isEmpty;
  }

  /// For the accounts in the files that were read just now.
  void _sayUnknownOpenings(List<BankAccountState> accounts) {
    final read = {
      for (final file in _read)
        for (final Statement(:account, :currency) in file.statements)
          (account.bank, account.number, currency),
    };
    _say(
      [
        for (final state in accounts)
          if (needsBalance(state) &&
              read.contains((state.account.bank, state.account.number, state.currency)))
            howToSetBalance(state),
      ],
      'account has',
      'accounts have',
      ' no known opening balance. Give what the bank shows for the start of any day, below zero if '
          'it was owed:',
    );
  }

  void _sayFormats() {
    final byFormat = <String, int>{};
    for (final file in _read) {
      byFormat[file.format] = (byFormat[file.format] ?? 0) + 1;
    }
    out.writeln('Read ${count(_read.length, 'bank file')}:');
    table(
      [
        for (final id in byFormat.keys.toList()..sort()) ['  $id', '${byFormat[id]}'],
      ],
      right: {1},
    );
  }

  /// Whether nothing was.
  bool _sayWhatWasLeftOut() {
    // All of them, because a statement could be among PDFs that are something else.
    _say(_notRecognised, 'file wasn’t', 'files weren’t', ' recognised:', most: null);
    _say(
      [for (final (name, reason) in _found.unreadable) '$name: $reason'],
      'file or folder',
      'files or folders',
      ' couldn’t be read:',
    );
    if (_found.otherKinds.isNotEmpty) {
      final kinds = [
        for (final MapEntry(key: ending, value: n) in _found.otherKinds.entries)
          ending.isEmpty ? '$n without an ending' : '$n $ending',
      ];
      out.writeln(
        'Left alone, because a folder is only searched for CSV, Excel and PDF: '
        '${kinds.join(', ')}.',
      );
    }
    return _notRecognised.isEmpty && _found.unreadable.isEmpty;
  }

  /// Says at most 20 lines, so that one bad file doesn't push the rest off the screen, or all if
  /// [most] is null.
  void _say(List<String> lines, String one, String many, String rest, {int? most = 20}) {
    if (lines.isEmpty) return;
    out.writeln('${count(lines.length, one, many)}$rest');
    list(lines.take(most ?? lines.length));
    if (most != null && lines.length > most) {
      out.writeln(
        '  and ${lines.length - most} more. To see everything about one file: fin formats <file>',
      );
    }
  }
}
