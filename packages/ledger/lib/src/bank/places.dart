import '../accounts.dart';
import '../day.dart';
import '../investments/events/event.dart';
import '../investments/events/rights_used.dart';
import '../investments/events/units_expired.dart';
import '../investments/events/units_moved.dart';
import '../investments/units.dart';
import '../model.dart';
import '../owners.dart';
import '../statement.dart';
import 'bank_row.dart';
import 'held.dart';
import 'made_entries.dart';
import 'transfers.dart';

/// Finds the account that has the units of a trade, if its file says that it isn't the broker's own,
/// such as one at a central depository or for retirement.
///
/// The file only says what kind of account that is, and a household can have several. So it is the
/// one that paid for most of these trades, by its bank rows with exactly their money. If that doesn't
/// tell, it is the one with the same owners as the broker's. Until it is clear, the units are in the
/// broker's account.
class Places {
  /// [_ledger] has what people wrote and changed, [_saved] all entries as they were saved, and
  /// [_events] what happened to investments.
  Places(this._bank, this._names, this._ledger, this._saved, this._events);
  final BankFiles _bank;
  final Accounts _names;
  final List<Entry> _ledger;
  final Map<String, Fields> _saved;
  final Iterable<InvestmentEvent> _events;

  /// By the broker's account and what the file says.
  final _found = <(String accountId, String heldIn), String?>{};

  /// The id of the account that gets the units of [trade], or that they leave.
  String accountOf(HeldRow trade) {
    final own = trade.from.accountId;
    final Trade(:heldIn, :commodity) = trade.trade!;
    if (heldIn == null || _isPlacedByHand(_names.nameFor(own), commodity, heldIn)) return own;
    final found = _found.putIfAbsent((own, heldIn), () => _find(own, heldIn));
    return found != null && _isOpen(_names.nameFor(found), trade.row.day) ? found : own;
  }

  /// Whether the owners of the account named [account] can decide where the units of some trades are.
  bool areByOwnersOf(String account) => _bank.rows.any(
    (held) => switch (held.trade?.heldIn) {
      final heldIn? => _names.nameFor(held.from.accountId) == account || _isWithin(account, heldIn),
      null => false,
    },
  );

  String? _find(String own, String heldIn) {
    final inFiles = {
      for (final HeldStatement(:accountId, :statement) in _bank.statements)
        if (_isWithin(statement.account.ledgerAccount, heldIn)) accountId,
    };
    final all = {
      ...inFiles,
      for (final Open(:account) in _opens)
        if (_isWithin(account, heldIn)) _names.idFor(account),
    }..remove(own);
    final paid = _paidBy(inFiles, own, heldIn);
    final most = paid.values.fold(0, (most, count) => count > most ? count : most);
    final likely = most == 0 ? all : all.where((id) => paid[id] == most).toSet();
    if (most > 0 && likely.length == 1) return likely.single;
    final owners = _ownersOf(own);
    if (owners.isEmpty) return null;
    final theirs = [
      for (final id in likely)
        if (_ownersOf(id) case final other
            when other.length == owners.length && other.containsAll(owners))
          id,
    ];
    return theirs.length == 1 ? theirs.single : null;
  }

  /// How many trades each of [accounts] paid for, or got the money of.
  Map<String, int> _paidBy(Set<String> accounts, String own, String heldIn) {
    final days = <(String accountId, String currency, String amount), List<Day>>{};
    for (final HeldRow(:from, :row, :trade) in _bank.rows) {
      if (trade != null || row.amount == null || !accounts.contains(from.accountId)) continue;
      final key = (from.accountId, from.statement.currency, '${row.amount!.trimmed}');
      (days[key] ??= []).add(row.day);
    }
    final counts = <String, int>{};
    for (final HeldRow(:from, :row, :trade) in _bank.rows) {
      if (from.accountId != own || trade?.heldIn != heldIn || row.amount == null) continue;
      for (final id in accounts) {
        final near = days[(id, from.statement.currency, '${row.amount!.trimmed}')] ?? const [];
        if (near.any((day) => daysBetween(row.day, day) <= mostDaysOnTheWay)) {
          counts[id] = (counts[id] ?? 0) + 1;
        }
      }
    }
    return counts;
  }

  late final _opens = _ledger.whereType<Open>().toList();
  late final _owners = {
    for (final open in _opens)
      open.account: {for (final name in ownersIn(open)) name.toLowerCase()},
  };
  Set<String> _ownersOf(String id) => _owners[_names.nameFor(id)] ?? const {};

  /// The days on which people opened and closed accounts. The app opens its own when it needs to.
  late final _opened = {
    for (final Open(:id, :account, :day) in _opens)
      if (!isMade(_saved[id] ?? const {})) account: day,
  };
  late final _closed = {
    for (final Close(:account, :day) in _ledger.whereType<Close>()) account: day,
  };
  bool _isOpen(String account, Day day) =>
      (_opened[account]?.compareTo(day) ?? 0) <= 0 && (_closed[account]?.compareTo(day) ?? 1) > 0;

  /// Whether a person wrote something about this [commodity] that needs the units in the
  /// [broker]’s account, such as a move of them from there to [heldIn]. They would count twice, or be
  /// missing there, if the app put them elsewhere.
  bool _isPlacedByHand(String broker, String commodity, String heldIn) =>
      _byHand[(broker, commodity)]?.any(
        (others) => others.isEmpty || others.any((other) => _isWithin(other, heldIn)),
      ) ??
      false;

  /// For an account and what it has: where else the units are in each thing that a person wrote.
  late final _byHand = _findByHand();

  Map<(String account, String commodity), List<Set<String>>> _findByHand() {
    final all = <(String, String), List<Set<String>>>{};
    void add(String commodity, Set<String> accounts, Set<String> places) {
      for (final account in accounts) {
        (all[(account, commodity)] ??= []).add({...accounts, ...places}..remove(account));
      }
    }

    final places = {
      for (final HeldRow(:entryId, :trade) in _bank.rows)
        if (trade != null) entryId: trade.heldIn,
    };
    for (final entry in _ledger) {
      if (entry is! Transaction) continue;
      final accounts = <String, Set<String>>{};
      for (final posting in entry.postings) {
        if (posting case Posting(isUnits: true, :final account, :final currency?)) {
          (accounts[currency] ??= {}).add(account);
        }
      }
      // A trade that a person changed is only about units of the same place.
      accounts.forEach((commodity, accounts) => add(commodity, accounts, {?places[entry.id]}));
    }
    for (final event in _events) {
      switch (event) {
        case UnitsMoved(:final commodity, :final from, :final to):
          add(commodity, {from, to}, const {});
        case RightsUsed(:final commodity, :final account) ||
            UnitsExpired(:final commodity, :final account):
          add(commodity, {account}, const {});
        default:
          break;
      }
    }
    return all;
  }

  static bool _isWithin(String account, String above) =>
      account == above || account.startsWith('$above:');
}
