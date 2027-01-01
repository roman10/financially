import 'package:ledger/ledger.dart';

import 'calm.dart';

final _gap = RegExp(r'[\s\x00-\x1f\x7f-\x9f]+');

/// What is written about a transaction, on one line: who it was with if somebody said so, or else
/// what the bank wrote. Empty if neither is known.
String textOf(Transaction entry) {
  for (final text in [?entry.payee, ?entry.narration]) {
    if (onOneLine(text) case final line when line.isNotEmpty) return line;
  }
  return '';
}

/// [textOf] a transaction, read for who was paid.
BankText readOf(Transaction entry) => BankText.read(textOf(entry));

/// What to call a transaction: who it was with, and what somebody typed for it, without the words
/// that a bank puts around them, nor its capitals. Empty if nothing is known. [codes] are those of the
/// investments, which stay as they are.
String titleOf(Transaction entry, {required Set<String> codes}) {
  if (onOneLine(entry.payee ?? '') case final payee when payee.isNotEmpty) return payee;
  final BankText(:title, :name, :place, :typed) = readOf(entry);
  final isTrade = entry.postings.any((posting) => posting.isUnits);
  final said = isTrade ? title : [calm(name, codes: codes), ?place].join(', ');
  return typed == null ? said : '$said, “$typed”';
}

/// A text without line breaks and other gaps in it.
String onOneLine(String text) => text.replaceAll(_gap, ' ').trim();

/// `1 file`, `3 files`, `2,000 files`.
String counted(int count, String thing, [String? things]) =>
    '${_grouped(count)} ${count == 1 ? thing : things ?? '${thing}s'}';

String _grouped(int count) => '$count'.replaceAll(RegExp(r'(?<=\d)(?=(\d{3})+$)'), ',');

/// “A, B and C”
String listed(List<String> things) => things.length < 2
    ? things.join()
    : '${things.sublist(0, things.length - 1).join(', ')} and ${things.last}';

/// “A, B or C”
String either(List<String> things) => things.length < 2
    ? things.join()
    : '${things.sublist(0, things.length - 1).join(', ')} or ${things.last}';

/// [text] with a capital letter at the start.
String capital(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// “A, B and 3 more”
String listedUpTo(int most, List<String> things) => listed(
  things.length <= most ? things : [...things.take(most - 1), '${things.length - most + 1} more'],
);
