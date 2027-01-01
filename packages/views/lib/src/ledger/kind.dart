import 'package:ledger/ledger.dart';

import 'now.dart';
import 'requests.dart';

const _kind = 'ledger', _id = 'kind';

/// Whether [ledger] is that of a business, as far as this device was told. The categories that
/// it begins with follow from that.
bool isOfCompany(Ledger ledger) => ledger.local.get(_kind, _id)?['company'] == true;

/// Notes in [ledger] whether it is that of a business.
///
/// The list of ledgers says so too, but it is outside of them, and what works on one never sees that.
void keepKind(Ledger ledger, {required bool isCompany}) {
  if (isCompany == isOfCompany(ledger)) return;
  ledger.local.put(_kind, {
    _id: isCompany ? {'company': true} : null,
  });
}

/// Whether the ledger is that of a business.
class IsCompanyQuery extends LedgerQuery<bool> {
  const IsCompanyQuery();
  @override
  bool get isQuick => true;
  @override
  bool answer(LedgerNow now) => isOfCompany(now.ledger);
}

/// Says whether the open ledger is that of a business, after a person changed that.
class KeepKind extends LedgerChange<void> {
  const KeepKind({required this.isCompany});
  final bool isCompany;

  @override
  bool get worksWhileAwaiting => true;

  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      keepKind(now.ledger, isCompany: isCompany);
}
