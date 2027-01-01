import 'dart:typed_data';

import 'package:pdf_text/pdf_text.dart' show opensWith;

import '../ledger/now.dart';
import '../ledger/requests.dart';

/// A PDF that none of the passwords known so far opens. It has what was in the file and not where that
/// is, as a `TableFile` does.
class LockedFile {
  const LockedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// Which of [files] a password opens, so that a wrong one is said before anything else happens.
class OpensWithQuery extends LedgerQuery<List<bool>> {
  const OpensWithQuery(this.files, this.password);
  final List<LockedFile> files;
  final String password;

  @override
  Object get given => (files, password);

  @override
  List<bool> answer(LedgerNow now) => [for (final file in files) opensWith(file.bytes, password)];
}
