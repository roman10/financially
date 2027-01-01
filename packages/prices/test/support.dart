import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

/// Adds what a Beancount file says to a ledger, which is a new one if none is given.
Ledger ledgerOf(String text, {Ledger? to}) {
  final folder = Directory.systemTemp.createTempSync('prices');
  final ledger = to ?? Ledger.inMemory();
  if (to == null) addTearDown(ledger.close);
  try {
    final file = File('${folder.path}/own.beancount')..writeAsStringSync(text);
    expect(ledger.importBeancount(file.path).problems, isEmpty);
    return ledger;
  } finally {
    folder.deleteSync(recursive: true);
  }
}
