import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../files/missing.dart';
import '../files/not_in.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../prices/prices.dart';
import '../review/alike.dart';
import '../review/review.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import '../shared/cover.dart';
import 'lent.dart';

/// Something that only the person can put right.
class Need {
  const Need(this.title, this.detail, this.opens, {this._action, this.balance, this.rise});
  final String title, detail;
  final Place opens;

  /// What pressing it does, in a word or two.
  String get action =>
      _action ??
      switch (opens) {
        _ when balance != null => 'Give one',
        _ when rise != null => 'Say what',
        FilesPlace(fileId: _?) => 'Open file',
        FilesPlace() => 'See files',
        PricesPlace() => 'Set value',
        ReviewPlace() => 'Review',
        _ => 'Open',
      };
  final String? _action;

  /// The account whose balance somebody has to give. Null if that isn't what is needed.
  final WantedBalance? balance;

  /// The loan of which somebody has to say what the bank paid with it. Null if that isn't needed.
  final LoanRise? rise;
}

/// An account that needs a balance to count from.
typedef WantedBalance = ({
  String account,
  String name,
  String currency,

  /// Whether it is money owed, as on a card.
  bool isOwed,

  /// The day of its first row.
  Day? first,
});

/// What the person has to do, with what makes the numbers wrong first.
///
/// Apart from the `OverviewQuery`, because everything has to be matched before it is known what
/// there is to review, which takes a while in a long ledger.
class NeedsQuery extends LedgerQuery<List<Need>> {
  const NeedsQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  @override
  List<Need> answer(LedgerNow now) => [
    ..._gaps(now),
    ..._fileProblems(now),
    ?_notIn(now),
    ..._splitDoubts(now),
    ..._balances(now),
    ..._oldValues(now),
    ?_missingFiles(now),
    ?_toReview(now),
  ];

  /// What an account is called, with the currency if it has several.
  static String _name(LedgerNow now, BankAccountState state) {
    final isOnly = now.cover.accounts.where((cover) => cover.state.name == state.name).length == 1;
    return '${now.names.of(state.name)}${isOnly ? '' : ' ${state.currency}'}';
  }

  /// More than this many accounts that don't add up are one line.
  static const _mostGaps = 3;

  List<Need> _gaps(LedgerNow now) {
    final everywhere = [
      for (final AccountCover(:state, :mismatches) in now.cover.accounts)
        for (final mismatch in mismatches) (state, mismatch),
    ]..sort((a, b) => b.$2.gap.to.compareTo(a.$2.gap.to));
    // One answer settles these, so they never wait behind the others.
    final rises = <Need>[], all = <(BankAccountState, Mismatch)>[];
    for (final (state, mismatch) in everywhere) {
      final name = _name(now, state);
      if (loanRise(now, state, mismatch, name) case final rise?) {
        rises.add(
          Need(
            'More is owed on $name',
            '${mismatch.describe(today)}. Say what the bank paid with it.',
            mismatch.opens,
            rise: rise,
          ),
        );
      } else {
        all.add((state, mismatch));
      }
    }
    final shown = all.length > _mostGaps ? all.take(_mostGaps - 1) : all;
    final rest = {for (final (state, _) in all.skip(shown.length)) now.names.of(state.name)};
    return [
      ...rises,
      for (final (state, mismatch) in shown) _gap(_name(now, state), state, mismatch),
      if (rest.isNotEmpty)
        Need(
          counted(all.length - shown.length, 'more gap'),
          'In ${listedUpTo(3, rest.toList())}',
          const FilesPlace(),
        ),
      for (final file in _filesWithoutGap(now, everywhere)) file,
    ];
  }

  Need _gap(String name, BankAccountState state, Mismatch mismatch) => Need(
    mismatch.isOneBalance ? 'One balance of $name doesn’t fit' : '$name doesn’t add up',
    mismatch.describe(today),
    mismatch.opens,
  );

  /// Files that don't add up by themselves, while the ledger has no other balance to compare with.
  Iterable<Need> _filesWithoutGap(LedgerNow now, List<(BankAccountState, Mismatch)> gaps) sync* {
    final known = {for (final (_, mismatch) in gaps) mismatch.fileId};
    final files = now.ledger.filesNotAddingUp.difference(known);
    for (final AccountCover(:state, :statements) in now.cover.accounts) {
      if (gaps.any((gap) => gap.$1 == state)) continue;
      for (final file in statements.where((s) => !s.addsUp && files.contains(s.fileId))) {
        yield Need(
          '${_name(now, state)} doesn’t add up',
          'Something is missing in one file, between ${file.from.near(today)} and '
              '${file.to.near(today)}',
          FilesPlace(fileId: file.fileId),
        );
      }
    }
  }

  List<Need> _fileProblems(LedgerNow now) {
    final byCode = <String, List<Problem>>{};
    for (final problem in now.ledger.fileProblems) {
      (byCode[problem.code] ??= []).add(problem);
    }
    byCode.remove(BookProblem.fileDoesNotAddUp);
    List<Problem> take(List<String> codes) => [for (final code in codes) ...?byCode.remove(code)];

    final unread = take([StatementFile.unreadRow]);
    final unclear = take(['row-unclear', 'trade-unclear', 'sale-without-purchase']);
    final disagreeing = take([BookProblem.balancesDisagree, BookProblem.tradesDisagree]);
    final apart = take(['trade-money-apart']);
    final unitsWrong = take([BookProblem.unitsWrong]);
    final gone = take(['row-not-in-files']);
    final oldUnits = take([StatementFile.oldUnits]);
    final impossible = take(['event-impossible']);
    final others = [for (final problems in byCode.values) ...problems];
    return [
      if (unread.isNotEmpty)
        Need(
          '${counted(unread.length, 'row')} couldn’t be read',
          'So something may be missing in the numbers here',
          _placeOf(unread.first),
        ),
      if (unclear.isNotEmpty)
        Need(
          '${counted(unclear.length, 'row isn’t', 'rows aren’t')} counted',
          'The files don’t say enough about ${unclear.length == 1 ? 'it' : 'them'}',
          _placeOf(unclear.first),
        ),
      if (disagreeing.isNotEmpty)
        Need(
          'Files disagree in ${counted(disagreeing.length, 'place')}',
          'They say different things about the same day',
          _placeOf(disagreeing.first),
        ),
      if (apart.isNotEmpty)
        Need(
          '${counted(apart.length, 'trade doesn’t', 'trades don’t')} fit the account’s own rows',
          'The money counts once, but isn’t shown with the units',
          _placeOf(apart.first),
        ),
      if (unitsWrong.isNotEmpty)
        Need(
          '${counted(unitsWrong.length, 'holding isn’t', 'holdings aren’t')} as in the files',
          'Trades may be missing, or units that came or went without money',
          _placeOf(unitsWrong.first),
        ),
      if (oldUnits.isNotEmpty)
        Need(
          'Units from before a share split',
          'Add the split under Investments. Until then what they are worth is wrong in ${listedUpTo(3, [for (final AccountCover(:state) in now.cover.accounts)
            if (state.hasOldUnits) now.names.of(state.name)])}',
          const InvestmentsPlace(),
        ),
      if (impossible.isNotEmpty)
        Need(
          '${counted(impossible.length, 'move of units doesn’t', 'moves of units don’t')} fit the files',
          'There weren’t as many, so ${impossible.length == 1 ? 'it isn’t' : 'they aren’t'} counted',
          const InvestmentsPlace(),
        ),
      if (gone.isNotEmpty)
        Need(
          '${counted(gone.length, 'row is', 'rows are')} in no file any more',
          'You changed ${gone.length == 1 ? 'it' : 'them'}, so nothing was taken away',
          _placeOf(gone.first),
        ),
      if (others.isNotEmpty)
        Need(
          '${counted(others.length, 'problem')} in files',
          'Something in them isn’t as expected',
          _placeOf(others.first),
        ),
    ];
  }

  /// What the person gave the app without it being read. They may think that it is counted.
  Need? _notIn(LedgerNow now) {
    final waiting = notIn(now);
    if (waiting.isEmpty) return null;
    final byBank = <String?, int>{};
    for (final NotIn(:bank, :files) in waiting) {
      byBank[bank] = (byBank[bank] ?? 0) + files.length;
    }
    final count = byBank.values.fold(0, (sum, files) => sum + files);
    final from = [
      for (final MapEntry(key: bank, value: files) in byBank.entries)
        if (bank != null) byBank.length == 1 ? bank : '$files from $bank',
      if (byBank[null] case final others? when byBank.length > 1) counted(others, 'other'),
    ];
    return Need(
      '${counted(count, 'file isn’t', 'files aren’t')} in yet',
      [
        if (from.isNotEmpty) '${byBank.length == 1 ? 'From ' : ''}${listedUpTo(3, from)}.',
        'What you see isn’t complete without ${count == 1 ? 'it' : 'them'}.',
      ].join(' '),
      const FilesPlace(isNotIn: true),
      action: waiting.any((of) => of.canAdd) ? 'Add files' : 'See which',
    );
  }

  /// Neither side says which of the two is wrong, and adding the split puts only one of them right.
  Iterable<Need> _splitDoubts(LedgerNow now) sync* {
    for (final SplitDoubt(:code, :times, :trade, :price) in now.prices.splitDoubts) {
      String said(PricePoint of) => Money(of.number, of.currency).text;
      yield Need(
        'What ${now.prices.assets[code].name ?? code} was worth may be $times times wrong',
        'A trade on ${trade.day.near(today)} was at ${said(trade)}, but the price then was '
            '${said(price)}. Only one of them may count a share split.',
        InvestmentsPlace(code: code),
      );
    }
  }

  Iterable<Need> _balances(LedgerNow now) => [
    for (final balance in wantedBalances(now))
      Need(
        'What ${balance.isOwed ? 'is owed on ' : 'is in '}${balance.name} isn’t known',
        'Its files give no balance. Give one to count from.',
        AccountsPlace(account: balance.account),
        balance: balance,
      ),
  ];

  /// The balance of each account that can't be counted without one.
  static List<WantedBalance> wantedBalances(LedgerNow now) => [
    for (final AccountCover(:state, :needsBalance) in now.cover.accounts)
      if (needsBalance)
        (
          account: state.name,
          name: _name(now, state),
          currency: state.currency,
          isOwed: state.name.startsWith('Liabilities:'),
          first: state.first,
        ),
  ];

  /// Homes and the like, whose price nobody else will say again.
  Iterable<Need> _oldValues(LedgerNow now) sync* {
    for (final code in unitsHeld(now, on: today).keys) {
      final asset = now.prices.assets[code];
      if (asset.kind.isTraded || asset.name == null) continue;
      final day = now.prices.newestOf(code, on: today)?.day;
      if (day != null && !isPriceOld(asset, day, today)) continue;
      yield Need(
        day == null
            ? 'What ${asset.name} is worth isn’t known'
            : '${asset.name} was last valued on ${day.near(today)}',
        'Say what it is worth now',
        PricesPlace(code: code),
      );
    }
  }

  Need? _toReview(LedgerNow now) {
    final byMonth = questionsByMonth(now);
    if (byMonth.isEmpty) return null;
    final all = byMonth.values.fold(0, (sum, count) => sum + count);
    final title = '${counted(all, 'question')} to review';
    if (whereToReview(byMonth.keys) case final place when place.isEverywhere) {
      // The sidebar has the number of all months too, so only the text says that it can be fewer.
      final once = askedEverywhere(now).count;
      if (once < all) {
        return Need(
          title,
          'Only ${counted(once, 'question')} if you answer for all months at once',
          place,
        );
      }
    }
    final MapEntry(key: month, value: count) = byMonth.entries.first;
    return Need(
      title,
      count == all
          ? 'In ${month.near(today)}, where the files can’t settle it'
          : '${counted(count, 'is', 'are')} in ${month.near(today)}, the rest from before',
      const ReviewPlace(),
    );
  }

  Need? _missingFiles(LedgerNow now) {
    final missing = missingFiles(now, today);
    if (missing.isEmpty) return null;
    if (missing case [MissingFiles(:final title, :final span)]) {
      return Need(
        '$title has no file $span',
        'Import it if there is one',
        const FilesPlace(),
        action: 'Add files',
      );
    }
    return Need(
      '${counted(missing.length, 'account has', 'accounts have')} a file missing',
      listedUpTo(3, [for (final MissingFiles(:title, :span) in missing) '$title $span']),
      const FilesPlace(),
      action: 'Add files',
    );
  }
}

/// Where to see what a problem is about.
Place _placeOf(Problem problem) => switch (problem) {
  Problem(entry: Entry(:final id?)) => TransactionsPlace(entryId: id),
  Problem(:final fileId, :final line) => FilesPlace(fileId: fileId, line: line),
};
