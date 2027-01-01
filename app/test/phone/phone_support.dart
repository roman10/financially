import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show Head, Posting;
import 'package:prices/sources.dart' show Web;
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/phone/phone_frame.dart';
import 'package:pursefolk/src/phone/phone_ledgers.dart';
import 'package:pursefolk/src/phone/phone_scale.dart';
import 'package:pursefolk/src/phone/phone_sync.dart';
import 'package:pursefolk/src/phone/trouble.dart';

import '../support.dart';

/// An iPhone of the usual size, and the smallest that people still have.
const phoneSize = Size(390, 844), smallPhone = Size(320, 568);

/// Shows the whole phone around [ledger].
Future<App> pumpPhone(
  WidgetTester tester,
  Ledger ledger, {
  Place place = const OverviewPlace(),
  PretendedSync? sync,
  PhoneLedgers? phones,
  Future<TakenFiles> Function()? pickFiles,
  LedgerLink? link,
  Web? web,
  Safety? safety,
  Size size = phoneSize,
  Brightness brightness = Brightness.light,
}) => pumpApp(
  tester,
  ledger,
  place: place,
  link: link,
  web: web,
  safety: safety,
  sync: sync ?? PretendedSync(),
  phones: phones,
  pickFiles: pickFiles,
  size: size,
  brightness: brightness,
  child: PhoneScale(
    child: PhoneFrame(openSettings: () async {}, scanner: pretendedScanner),
  ),
);

/// The demo with four people and amounts of seven digits, which take a lot of room.
Ledger largeLedger() {
  final ledger = demoLedger();
  shareAccounts(ledger, people: ['Weiming', 'Jiaxuan', 'Minghui']);
  void enter(Day day, String text, String to, String from, String number) => ledger.enter(
    'Added',
    Transaction(
      Head(day),
      flag: '*',
      narration: text,
      postings: [
        Posting(to, number: Decimal.parse(number), currency: 'SGD'),
        Posting(from, number: -Decimal.parse(number), currency: 'SGD'),
      ],
    ),
  );
  final start = Day(2029, 9, 1);
  for (final (account, owner, number) in [
    ('Assets:Home', 'Weiming', '4835000.20'),
    ('Assets:Fund', 'Jiaxuan', '1240000.45'),
    ('Assets:Junior', 'Zhihao', '22345.55'),
    ('Liabilities:Loan', 'Weiming', '-1156416'),
  ]) {
    enter(start, 'What was there', account, 'Equity:Opening-Balances', number);
    SetOwners(account, [owner]).make(LedgerNow(ledger), (_) {});
  }
  for (var month = 1; month <= 11; month++) {
    enter(Day(2030, month, 5), 'Pay', 'Assets:Fund', 'Income:Salary', '34000');
    enter(Day(2030, month, 9), 'Trip', 'Expenses:Travel', 'Assets:Fund', '24000');
  }
  return ledger;
}

/// What the camera would show. Call [PretendedCamera.seen] for a code.
Widget pretendedScanner({required ValueChanged<String> onCode, required VoidCallback onRefused}) =>
    PretendedCamera(onCode, onRefused);

class PretendedCamera extends StatelessWidget {
  const PretendedCamera(this.seen, this.refuse, {super.key});
  final ValueChanged<String> seen;
  final VoidCallback refuse;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// A Mac that does what a test says.
class PretendedSync extends ChangeNotifier implements PhoneSync {
  @override
  DateTime? lastSync = DateTime(2030, 12, 16, 9, 5);
  @override
  bool hasLedger = true, isPaired = true, isSyncing = false, isAway = false, isRemoved = false;
  @override
  bool isOwn = false;
  @override
  Trouble? trouble;

  @override
  FilesHere? bankFiles;
  @override
  bool awaitsFiles = false, sendsFiles = false;

  /// The name of the Mac, if it waits for a ledger, and what the person said about that.
  String? emptyMac;
  bool isNameless = false;
  bool? hasMoved;

  /// What [pair], [allowNetwork] and [fetchFile] say.
  Trouble? pairTrouble, networkTrouble, fileTrouble;
  final paired = <String>[], fetched = <String>[];
  int syncs = 0;

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  @override
  Future<void> sync() async => syncs++;
  @override
  Future<Trouble?> pair(String text, {Future<bool> Function(String? macName)? mayMove}) async {
    paired.add(text);
    if (emptyMac case final mac?) {
      hasMoved = await mayMove!(isNameless ? null : mac);
      if (!hasMoved!) return declinedTrouble;
    }
    return pairTrouble;
  }

  @override
  Future<Trouble?> allowNetwork() async => networkTrouble;
  @override
  Future<Trouble?> fetchFile(String fileId) async {
    fetched.add(fileId);
    return fileTrouble;
  }

  @override
  Future<T> addingFiles<T>(Future<T> Function() save) {
    adding++;
    return save();
  }

  int adding = 0;

  @override
  DateTime? lastBackup;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Ledgers that are only names, except the one on screen and what [others] has.
class PretendedLedgers extends ChangeNotifier implements PhoneLedgers {
  PretendedLedgers([this.ledgers = familyAndCompany, this.others = const {}]);

  static const familyAndCompany = [
    NamedLedger(id: 'first', name: 'Family', kind: LedgerKind.household),
    NamedLedger(id: 'b', name: 'Acme', kind: LedgerKind.company),
  ];

  @override
  List<NamedLedger> ledgers;
  final Map<String, Ledger> others;
  final switched = <String>[], removed = <String>[], givenBack = <String>[];

  /// Whether those that aren’t on screen had their first sync.
  bool hasOthers = true;

  /// What [switchTo] and [borrow] say.
  LedgerTrouble? trouble;

  @override
  bool get isMany => ledgers.length > 1;
  @override
  NamedLedger get current => ledgers.first;
  @override
  SyncState stateOf(NamedLedger ledger) =>
      (lastSync: DateTime(2030, 12, 16, 9, 5), hasTrouble: ledger.id == 'c', isOwn: false);

  @override
  Future<void> switchTo(String id) async {
    if (trouble case final trouble?) throw trouble;
    switched.add(id);
  }

  @override
  Future<void> remove(String id) async => removed.add(id);
  @override
  Future<OpenLedger> borrow(String id) async {
    if (trouble case final trouble?) throw trouble;
    return OpenLedger(
      id,
      LedgerModel(LedgerDesk(others[id]!), Toasts()),
      PretendedSync()..hasLedger = hasOthers,
      isAnew: false,
    );
  }

  @override
  Future<void> giveBack(OpenLedger ledger, {bool sync = false}) async =>
      givenBack.add('${ledger.id}${sync ? ' to sync' : ''}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
