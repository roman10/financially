import 'package:ledger/ledger.dart';

/// The empty ledgers that wait for what a phone has. Anything else that went into one would be mixed
/// with that for good, so the desk only lets changes through that work while it waits.
final _awaiting = Expando<bool>();

bool isAwaiting(Ledger ledger) => _awaiting[ledger] ?? false;
void setAwaiting(Ledger ledger, {required bool isOn}) => _awaiting[ledger] = isOn;
