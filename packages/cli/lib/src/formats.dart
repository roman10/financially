import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import 'bank_files.dart';
import 'command.dart';

class FormatsCommand extends FinCommand with UsesFormats {
  FormatsCommand(super.out, this.formatsFolder) {
    addFormatsOption();
  }
  @override
  final String? formatsFolder;

  @override
  String get name => 'formats';
  @override
  String get description =>
      'The bank files that can be read. With a file: which format fits it, or why none does, and '
      'its first rows as they would be read.';
  @override
  String get invocation => 'fin formats [file]';

  @override
  int run() {
    final own = ownFormats(), all = mergeFormats(builtInFormats(), own);
    switch (argResults!.rest) {
      case []:
        final sorted = [...all]..sort((a, b) => a.id.compareTo(b.id));
        table([
          for (final format in sorted)
            [
              format.id,
              format.bank,
              format.accounts.isEmpty
                  ? format.ledgerAccount
                  : format.accounts.map((kind) => kind.ledgerAccount).join(', '),
              if (own.contains(format)) 'yours' else '',
            ],
        ]);
        return 0;
      case [final path]:
        return _try(path, all);
      default:
        usageException('Name one file at a time.');
    }
  }

  int _try(String path, List<Format> formats) {
    final StatementFile file;
    try {
      file = readBankFile(path, formats);
    } on NotRecognised catch (e) {
      out.writeln('${e.name} can’t be read.');
      list(e.reasons);
      return 1;
    }
    out.writeln('${file.name} fits ${file.format}.');
    for (final statement in file.statements) {
      _describe(statement);
    }
    final toLookAt = <String>[], notes = <String>[];
    for (final problem in file.problems) {
      (onlyToKnow.contains(problem.code) ? notes : toLookAt).add('$problem');
    }
    for (final (problems, what) in [(toLookAt, 'to look at'), (notes, 'to know')]) {
      if (problems.isEmpty) continue;
      out.writeln('\n${count(problems.length, 'thing')} $what:');
      list(problems);
    }
    return toLookAt.isEmpty ? 0 : 1;
  }

  void _describe(Statement statement) {
    final Statement(:account, :currency, :rows, :proof, :missing) = statement;
    out
      ..writeln(
        '\n${[account.ledgerAccount, if (account.number.isNotEmpty) 'number ${account.number}', currency].join(', ')}: '
        '${rows.isEmpty ? 'no rows' : '${count(rows.length, 'row')} from ${rows.first.day.iso} to ${rows.last.day.iso}'}.',
      )
      ..writeln(switch (proof) {
        Proof.addsUp => 'The rows add up to the bank’s balance.',
        Proof.unproven => 'The bank gives a balance, but too little to check the rows with it.',
        Proof.noBalance => 'The bank gives no balance to check the rows with.',
        Proof.doesNotAddUp => 'The rows miss the bank’s balance by $missing $currency.',
      });
    const most = 5;
    table(
      [
        for (final StatementRow(:day, :amount, :trade, :text) in rows.take(most))
          [
            '  ${day.iso}',
            '${amount ?? ''}',
            if (rows.any((row) => row.trade != null))
              trade == null
                  ? ''
                  : [
                      '${trade.quantity} ${trade.commodity}',
                      if (trade.price != null) 'at ${trade.price}',
                      if (trade.heldIn != null) 'in ${trade.heldIn}',
                    ].join(' '),
            text,
          ],
      ],
      right: {1},
    );
    if (rows.length > most) out.writeln('  and ${rows.length - most} more');
  }
}
