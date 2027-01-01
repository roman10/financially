import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:importer/importer.dart';
import 'package:importer/src/changed_layout.dart' show keysOf;
import 'package:ledger/statement.dart';
import 'package:path/path.dart' as p;
import 'package:toml/toml.dart';

import '../test/helpers.dart' show describe;
import 'embed_formats.dart';

/// Checks a format that somebody shared with its made-up file, and adds both to this package:
/// `dart run tool/add_format.dart my-bank.toml my-bank.csv --id xx.my-bank.account`.
///
/// It writes the format, its invented file and what the test expects of that, and nothing if a check
/// fails. With `--check` it never writes anything. Whether money in and out are the right way round,
/// only a person can say, so it shows what it read.
void main(List<String> arguments) {
  final parser = ArgParser()
    ..addOption('id', help: 'What the format is called here, such as xx.my-bank.account.')
    ..addOption('bank', help: 'The name of the bank, if it is written in another way here.')
    ..addOption('account', help: 'Where these accounts belong, such as Liabilities:MyBank:Card.')
    ..addMultiOption('without', help: 'Words to leave out of both files, such as a name.')
    ..addFlag('check', negatable: false, help: 'Only check, and write nothing.');
  final ArgResults given;
  try {
    given = parser.parse(arguments);
  } on FormatException catch (e) {
    return _stop(64, '${e.message}\n${parser.usage}');
  }
  if (given.rest.length != 2 || given.option('id') == null) {
    return _stop(64, 'add_format.dart FORMAT.toml SAMPLE.csv --id ID\n${parser.usage}');
  }
  final package = p.dirname(p.dirname(p.fromUri(Platform.script)));
  try {
    final added = AddedFormat.checked(
      package: package,
      id: given.option('id')!,
      format: File(given.rest[0]).readAsStringSync(),
      sample: File(given.rest[1]).readAsBytesSync(),
      bank: given.option('bank'),
      account: given.option('account'),
      without: {...given.multiOption('without')},
    );
    stdout.writeln(added.report);
    if (given.flag('check')) return;
    added.writeTo(package);
    stdout.writeln('\nAdded ${added.id}. Now run “dart test” here.');
  } on CannotAdd catch (e) {
    _stop(1, 'Not added. ${e.reason}');
  } on FileSystemException catch (e) {
    _stop(1, 'Not added. ${e.path} can’t be read as text, or written.');
  }
}

void _stop(int code, String why) {
  stderr.writeln(why);
  exitCode = code;
}

/// Why a format can’t be added, in plain sentences.
class CannotAdd implements Exception {
  const CannotAdd(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

/// A shared format that passed every check, as it is written into this package.
class AddedFormat {
  const AddedFormat._(this.id, this.format, this.sample, this.read, this.words, this.notes);

  final String id;

  /// The format file, and the CSV file.
  final String format, sample;

  /// What the format reads from [sample].
  final StatementFile read;

  /// Those in the names of the columns and in the patterns that not every bank uses, but for those left out.
  final List<String> words;

  /// What a person has to look at.
  final List<String> notes;

  static const _mostFormat = 64 * 1024, _mostSample = 2 * 1024 * 1024;
  static final _isId = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$');

  /// The sample is made up once more, and the comments of the format are left out. So if somebody
  /// sent a real file after all, it still doesn’t get in here.
  static AddedFormat checked({
    required String package,
    required String id,
    required String format,
    required Uint8List sample,
    String? bank,
    String? account,
    Set<String> without = const {},
  }) {
    if (!_isId.hasMatch(id) || id.startsWith('own.')) {
      throw CannotAdd('“$id” can’t be an id. Write it like xx.my-bank.account.');
    }
    if (File(_formatPath(package, id)).existsSync() ||
        File(_samplePath(package, id)).existsSync()) {
      throw CannotAdd('There is a format called $id already. A newer layout is called $id.v2.');
    }
    if (format.length > _mostFormat || sample.length > _mostSample) {
      throw const CannotAdd('The files are too large for a format and a made-up file.');
    }
    final builtIn = _formatsOf(package);
    final Format sent;
    try {
      sent = Format.parse(format, source: 'the format');
    } on FormatException catch (e) {
      throw CannotAdd('The format has a mistake: ${e.message}');
    }
    _isNew(sample, builtIn);

    final shared = shareFormat(sent, sample, without: without);
    if (shared == null) {
      throw const CannotAdd(
        'Only a format for a simple table in a CSV file can be checked here. Add this one by hand.',
      );
    }
    if (shared.problem != null) {
      throw const CannotAdd(
        'The format doesn’t read the made-up file, or not without the words left out.',
      );
    }
    final map = keysOf(Format.parse(shared.format))
      ..['id'] = id
      ..['bank'] = bank ?? sent.bank
      ..['account'] = account ?? sent.ledgerAccount;
    final text =
        '# Sent by somebody who uses this bank, with a made-up file.\n${TomlDocument.fromMap(map)}\n';
    final Format parsed;
    try {
      parsed = Format.parse(text, source: id);
    } on FormatException catch (e) {
      throw CannotAdd('The format has a mistake: ${e.message}');
    }
    _isSpelledAsBefore(parsed.bank, builtIn);

    final all = [...builtIn, parsed];
    _leavesOthersAlone(package, all, id);
    final StatementFile read;
    try {
      read = readStatement('$id.csv', utf8.encode(shared.sample), all);
    } on NotRecognised catch (e) {
      throw CannotAdd(e.reasons.join(' '));
    }
    for (final Statement(:proof, :missing, :currency) in read.statements) {
      if (proof == Proof.doesNotAddUp) {
        throw CannotAdd('The rows miss the balance in the file by $missing $currency.');
      }
    }
    final left = {for (final word in without) word.toLowerCase()};
    return AddedFormat._(
      id,
      text,
      shared.sample,
      read,
      [
        for (final word in shared.words)
          if (!left.contains(word.toLowerCase())) word,
      ],
      [
        if (read.statements.any((s) => s.proof != Proof.addsUp)) 'No balance proves the amounts, so compare money in and out with the names of the columns.',
        for (final problem in read.problems)
          if (!onlyToKnow.contains(problem.code)) '$problem',
        if (parsed.bank != sent.bank)
          'Whoever sent it calls the bank “${sent.bank}”. Their files will go to a new account.',
        if (parsed.ledgerAccount != sent.ledgerAccount)
          'Whoever sent it has these accounts in ${sent.ledgerAccount}.',
        if ({
              for (final other in builtIn)
                if (other.bank == parsed.bank && other.accounts.isEmpty) other.ledgerAccount,
            }
            case final others when others.isNotEmpty && !others.contains(parsed.ledgerAccount))
          'Other formats of ${parsed.bank} use ${others.join(', ')}, and this one ${parsed.ledgerAccount}.',
      ],
    );
  }

  /// Throws if the app reads [sample] without the new format.
  static void _isNew(Uint8List sample, List<Format> builtIn) {
    try {
      final file = readStatement('sample.csv', sample, builtIn);
      throw CannotAdd('The app reads this file already, with ${file.format}.');
    } on NotRecognised catch (e) {
      if (!e.isUnknown) throw CannotAdd(e.reasons.join(' '));
    }
  }

  /// The name of a bank is part of what identifies an account.
  static void _isSpelledAsBefore(String bank, List<Format> builtIn) {
    String plain(String name) =>
        name.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    for (final other in builtIn) {
      if (other.bank != bank && plain(other.bank) == plain(bank)) {
        throw CannotAdd('The bank is called “${other.bank}” here. Add --bank "${other.bank}".');
      }
    }
  }

  /// Throws if a file that a format here is tested with would now fit the new one too.
  static void _leavesOthersAlone(String package, List<Format> all, String id) {
    for (final file in Directory(p.join(package, 'test/fixtures')).listSync().whereType<File>()) {
      final name = p.basename(file.path);
      try {
        readStatement(name, file.readAsBytesSync(), all);
      } on NotRecognised catch (e) {
        throw CannotAdd('With $id, $name can’t be read any more. ${e.reasons.join(' ')}');
      }
    }
  }

  /// All that a person has to look at.
  String get report {
    const most = 12;
    final lines = describe(read);
    return [
      '$id reads ${read.statements.fold(0, (sum, s) => sum + s.rows.length)} rows:',
      for (final line in lines.take(most)) '  $line',
      if (lines.length > most) '  and ${lines.length - most} more lines',
      '',
      if (words.isNotEmpty) ...[
        'Is one of these a name? Then leave it out with --without:',
        '  ${words.join(', ')}',
        '',
      ],
      'To look at:',
      '  Is every amount the right way round? What is paid is below zero.',
      for (final note in notes) '  $note',
    ].join('\n');
  }

  void writeTo(String package) {
    final test = File(p.join(package, 'test/formats_test.dart'));
    final tests = test.readAsStringSync();
    const end = '\n};\n\nvoid main() {';
    if (end.allMatches(tests).length != 1) {
      throw const CannotAdd('The list in test/formats_test.dart doesn’t end as it did.');
    }
    final entry = [
      '\n  ${_quoted(id)}: [',
      for (final line in describe(read)) '    ${_quoted(line)},',
      '  ],',
    ].join('\n');
    File(_formatPath(package, id)).writeAsStringSync(format);
    File(_samplePath(package, id)).writeAsStringSync(sample);
    test.writeAsStringSync(tests.replaceFirst(end, '$entry$end'));
    File(p.join(package, builtInFile)).writeAsStringSync(embed(package));
  }

  static String _formatPath(String package, String id) => p.join(package, 'formats', '$id.toml');
  static String _samplePath(String package, String id) =>
      p.join(package, 'test/fixtures', '$id.csv');

  /// Those in the folder, and not those built into this program, which can be older.
  static List<Format> _formatsOf(String package) => formatsIn(p.join(package, 'formats'));
}

/// [text] as a string in Dart.
String _quoted(String text) {
  final safe = text
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
  return "'$safe'";
}
