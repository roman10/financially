import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:test/test.dart';

void main() {
  test('what a person says about an investment that a file named stays', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final day = Day(2030, 3, 31);
    ledger.importStatements([
      StatementFile(
        name: 'portfolio.pdf',
        bytes: Uint8List.fromList([1]),
        format: 'kestrel',
        statements: [
          Statement(
            account: const BankAccount(
              bank: 'Kestrel',
              number: '1',
              ledgerAccount: 'Assets:Kestrel',
            ),
            currency: 'SGD',
            rows: const [],
            proof: Proof.noBalance,
            holdings: StatedHoldings(day, [
              StatedHolding(
                commodity: 'US0000000011',
                units: Decimal.parse('3'),
                worth: Decimal.parse('30.00'),
                name: 'Kites Inc.',
              ),
            ]),
          ),
        ],
      ),
    ]);
    Asset asset() => Assets.of(ledger.entries)['US0000000011'];
    expect((asset().name, asset().kind), ('Kites Inc.', AssetKind.share));

    ledger.save('Changed', [
      Assets.of(ledger.entries).entryWith('US0000000011', {
        Asset.kindKey: AssetKind.other.name,
        Asset.homeKey: 'kept',
      }, day: day),
    ]);
    ledger.settle();
    expect((asset().name, asset().kind, asset().home), ('Kites Inc.', AssetKind.other, 'kept'));
    expect(ledger.entries.whereType<Commodity>(), hasLength(1));
  });
}
