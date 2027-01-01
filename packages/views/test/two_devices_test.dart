import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

import 'files.dart';

/// Reviewing on a Mac and a phone that share a ledger, and don't always know what the other did.
void main() {
  late Ledger mac, phone;
  setUp(() => (mac, phone) = (Ledger.inMemory(), Ledger.inMemory()));
  tearDown(() {
    mac.close();
    phone.close();
  });

  void sync() {
    for (var round = 0; round < 3; round++) {
      phone.receive(mac.changes.since(phone.changes.known));
      mac.receive(phone.changes.since(mac.changes.known));
      mac.settle();
      phone.settle();
    }
    expect(phone.exportBeancount(), mac.exportBeancount());
  }

  T make<T>(Ledger on, LedgerChange<T> change) => change.make(LedgerNow(on), (_) {}) as T;
  Review review(Ledger on) => const ReviewQuery(null).answer(LedgerNow(on));
  AskedWhich which(Ledger on) => review(on).asked.whereType<AskedWhich>().single;
  AskedAll all(Ledger on) => review(on).asked.whereType<AskedAll>().first;
  AskedFor about(Ledger on, String title) => [
    for (final asked in review(on).asked) ...asked is AskedAll ? asked.parts : [asked],
  ].whereType<AskedFor>().firstWhere((asked) => asked.title == title);

  /// An answer, which can get to the ledger later.
  FiledAs under(Ledger on, String title, String name) =>
      FiledAs.of(about(on, title), review(on).purposes.matching(name, isOut: true).first);
  Answered file(Ledger on, String title, String name) =>
      make(on, FileAnswers([under(on, title, name)]));
  FileAnswers yesTo(AskedAll asked) =>
      FileAnswers([for (final part in asked.parts) FiledAs.of(part, part.proposal!.purpose)]);

  /// The other account of the only row on a [day] with this [text].
  String accountOf(String text, String day, {Ledger? on}) => (on ?? mac).entries
      .whereType<Transaction>()
      .singleWhere((entry) => entry.narration == text && entry.day.iso == '2030-$day')
      .postings
      .last
      .account;
  Batch importOf(Ledger on) =>
      on.changes.log().firstWhere((batch) => batch.changes.any((change) => change.kind == 'file'));

  void kestrel(List<(String, String, String)> rows) {
    mac.importStatements([bankFile('Kestrel', '700001234', rows)]);
    sync();
  }

  /// The money left Kestrel once, and two deposits could be it.
  void moved() {
    mac.importStatements([
      bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'MOVED')]),
      bankFile('Osprey', '55009876', [('03-04', '100.00', 'IN A'), ('03-02', '100.00', 'IN B')]),
    ]);
    sync();
  }

  /// Last month says what FINCH and WREN are for.
  void proposed() {
    mac.importStatements([
      bankFile('Kestrel', '700001234', [
        ('02-01', '-4.00', 'FINCH'),
        ('02-02', '-5.00', 'FINCH'),
        ('02-03', '-9.00', 'WREN'),
        ('02-04', '-8.00', 'WREN'),
      ]),
    ]);
    file(mac, 'FINCH', 'Eating out');
    file(mac, 'WREN', 'Transport');
    kestrel([('03-01', '-4.00', 'FINCH'), ('03-02', '-9.00', 'WREN'), ('03-03', '-1.00', 'LARK')]);
  }

  group('answers that were given before a sync', () {
    test('about one row, the later one counts, and taking it back brings the other', () {
      kestrel([('03-01', '-4.00', 'FINCH')]);
      final first = file(phone, 'FINCH', 'Transport');
      file(mac, 'FINCH', 'Eating out');
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Eating-Out');
      expect(review(phone).asked, isEmpty);
      expect(
        make(phone, TakeBack(first.undo!)).text,
        'It was changed again since, so it stays as it is now',
      );
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Eating-Out');

      kestrel([('03-02', '-7.00', 'WREN')]);
      file(phone, 'WREN', 'Transport');
      final last = file(mac, 'WREN', 'Eating out');
      sync();
      make(mac, TakeBack(last.undo!));
      sync();
      expect(accountOf('WREN', '03-02'), 'Expenses:Transport');
    });

    test('with a new category of the same name lead to one category', () {
      kestrel([('03-01', '-4.00', 'FINCH'), ('03-02', '-9.00', 'WREN')]);
      file(mac, 'FINCH', 'Bird food');
      file(phone, 'WREN', 'bird food');
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Bird-Food');
      expect(accountOf('WREN', '03-02'), 'Expenses:Bird-Food');
      expect(
        mac.entries.whereType<Open>().where((open) => open.account == 'Expenses:Bird-Food'),
        hasLength(1),
      );
    });

    test('for one row and for all of them, the later one counts for that row', () {
      proposed();
      file(mac, 'FINCH', 'Kids');
      final said = make(phone, yesTo(all(phone)));
      expect(said.text, '2 transactions filed');
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Eating-Out');
      make(phone, TakeBack(said.undo!));
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Kids');
      expect(accountOf('WREN', '03-02'), 'Expenses:To-Review');
    });

    for (final isMatchLast in [true, false]) {
      test(
        'that it is a transfer and that it isn’t, ${isMatchLast ? 'the first' : 'the second'} later',
        () {
          moved();
          final AskedWhich(:id, :candidates, :kind) = which(phone);
          void match() => make(phone, SaySameMoney(id, candidates.first.entryId, kind: kind));
          void spend() {
            final ids = [for (final other in candidates) other.entryId];
            make(mac, SayOtherMoney(id, ids, kind: kind));
            file(mac, 'MOVED', 'Eating out');
          }

          isMatchLast ? spend() : match();
          isMatchLast ? match() : spend();
          sync();
          expect(mac.transfers, hasLength(isMatchLast ? 1 : 0));
          expect(accountOf('MOVED', '03-02') == 'Expenses:Eating-Out', !isMatchLast);
          // A deposit that isn't a side of it is still asked about.
          expect(review(phone).asked, hasLength(isMatchLast ? 1 : 2));
        },
      );
    }
  });

  group('an answer that comes after a sync', () {
    test('leaves what the other device said', () {
      proposed();
      final late = yesTo(all(phone)), one = under(phone, 'LARK', 'Transport');
      file(mac, 'FINCH', 'Kids');
      file(mac, 'LARK', 'Kids');
      sync();
      final said = make(phone, late);
      expect(said.text, 'Filed under Transport, 1 was settled already');
      final nothing = make(phone, FileAnswers([one]));
      expect((nothing.text, nothing.undo, nothing.also), ('That was settled already', null, null));
      sync();
      expect(accountOf('FINCH', '03-01'), 'Expenses:Kids');
      expect(accountOf('LARK', '03-03'), 'Expenses:Kids');
      expect(accountOf('WREN', '03-02'), 'Expenses:Transport');
      make(phone, TakeBack(said.undo!));
      expect(accountOf('FINCH', '03-01', on: phone), 'Expenses:Kids');
    });

    test('leaves a transfer that a new file made sure', () {
      kestrel([('03-02', '-100.00', 'TO OSPREY 55009876'), ('03-05', '-9.00', 'WREN')]);
      final late = FileAnswers([
        FiledAs.of(
          review(phone).asked.whereType<AskedFor>().firstWhere((asked) => asked.title != 'WREN'),
          review(phone).purposes.spending.first,
        ),
        under(phone, 'WREN', 'Transport'),
      ]);
      mac.importStatements([
        bankFile('Osprey', '55009876', [('03-03', '100.00', 'IN')]),
      ]);
      sync();
      expect(phone.transfers, hasLength(1));
      expect(make(phone, late).text, 'Filed under Transport, 1 was settled already');
      sync();
      expect(mac.transfers, hasLength(1));
      expect(accountOf('WREN', '03-05'), 'Expenses:Transport');
      expect(review(phone).asked, isEmpty);
    });

    test('is still kept for the other rows if one is gone', () {
      mac.importStatements([
        bankFile('Osprey', '55009876', [('03-03', '-6.00', 'FINCH')]),
      ]);
      final osprey = importOf(mac);
      kestrel([('03-05', '-9.00', 'WREN')]);
      final late = FileAnswers([
        under(phone, 'FINCH', 'Eating out'),
        under(phone, 'WREN', 'Transport'),
      ]);
      make(mac, TakeBack(osprey.id));
      sync();
      expect(make(phone, late).text, 'Filed under Transport, 1 was settled already');
      sync();
      expect(accountOf('WREN', '03-05'), 'Expenses:Transport');
    });

    test('about which row it is leaves what was said, or does nothing if the rows are gone', () {
      moved();
      final AskedWhich(:id, :candidates, :kind) = which(phone);
      final [first, second] = [for (final other in candidates) other.entryId];
      make(mac, SaySameMoney(id, first, kind: kind));
      sync();
      for (final late in [
        SaySameMoney(id, second, kind: kind),
        SayOtherMoney(id, [first, second], kind: kind),
      ]) {
        final said = make(phone, late);
        expect((said.text, said.undo), ('That was settled already', null));
      }
      sync();
      expect({mac.transfers.single.from, mac.transfers.single.to}, {id, first});
      make(mac, TakeBack(importOf(mac).id));
      sync();
      expect(make(phone, SaySameMoney(id, first, kind: kind)).text, 'That was settled already');
    });
  });
}
