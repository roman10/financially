import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// The sentence for a mistake in a file called mine.toml.
String mistake(String toml) {
  try {
    Format.parse(toml, source: 'mine.toml');
  } on FormatException catch (e) {
    return e.message;
  }
  fail('This format should have a mistake.');
}

/// A format for a file that only says what accounts hold, to which a test adds what it is about.
const onlyHoldings = '''
id = "mine"
bank = "Test Bank"
account = "Assets:Test"
currency = "SGD"
[find]
balance_day = '^As of (.*)\$'
[read]
day = "%Y-%m-%d"
[holdings]
header = ["Name", "Units", "Worth"]
name = "Name"
commodity = '^([A-Z]+)'
units = "Units"
closing = "Worth"''';

const pdfOnly = '[match]\ncontains = "Holdings"\n[pdf]\nend = "End"';

/// A format whose rows are checked with what an account was worth, with more keys for its kind of
/// account and for what it holds.
String portfolio({
  String accounts = '',
  String worth = "worth = 'Worth,(.*),(.*)'",
  String holdings = '',
}) =>
    '''
id = "mine"
bank = "Test Bank"
currency = "SGD"
[match]
header = ["Date", "Details", "Amount"]
[pdf]
end = 'End'
[find]
balance_day = '^As of (.*)\$'
[columns]
day = "Date"
text = "Details"
amount = "Amount"
[direction]
column = "Details"
money_in = ["Interest"]
money_out = ["Fee"]
[read]
day = "%Y-%m-%d"
[holdings]
header = ["Name", "Before", "Paid", "Units", "After"]
name = "Name"
commodity = '^([A-Z]+)'
opening = "Before"
units = "Units"
closing = "After"
$holdings
[[accounts]]
above = 'Fund'
account = "Assets:Test"
$worth
$accounts''';

void main() {
  test('the format the tests start from is right', () {
    final format = Format.parse(testFormat());
    expect(format.id, 'test');
    expect(format.bank, 'Test Bank');
  });

  test('amounts of rows can come from other lines, if what an account was worth proves them', () {
    final format = Format.parse(
      portfolio(
        accounts: "[accounts.sums]\n\"Fee\" = 'Fee,(.*)'",
        holdings: 'income = "Paid"\nincome_rows = ["Interest"]\nsum = \'^Total\$\'',
      ),
    );
    expect(format.accounts.single.sums.keys, ['Fee']);
    expect(format.holdings!.incomeRows, ['Interest']);
  });

  group('one sentence says what is wrong with', () {
    /// Each mistake, and the sentence after the name of the file.
    final cases = {
      'a key nobody knows': (
        testFormat(top: 'currency = "SGD"\ncolour = "red"'),
        '“colour” isn’t a key a format can have. It can have id, bank, account, currency, '
            'currency_in_name, note and not_needed, and the tables currencies, words, match, '
            'pdf, accounts, balances, split, find, columns, direction, read, rows, fee, foreign, '
            'own_money, expect, continued, trades, places, new_units, since_split and holdings.',
      ),
      'a key nobody knows in a table': (
        testFormat(read: 'seperator = ";"'),
        '“read.seperator” isn’t a key a format can have. In [read] it can have day, '
            'balance_day, old_units_day, separator, decimal_comma, minus, plus, symbol, thousands, owed_is_positive and '
            'ends_on_balance_day.',
      ),
      'a table that isn’t one': ('match = "Date"', '“match” must be a table, written as [match].'),
      'a key that is missing': (
        testFormat().replaceFirst('bank = "Test Bank"', ''),
        '“bank” is missing.',
      ),
      'a key in a table that is missing': (
        testFormat().replaceFirst('day = "Date"', ''),
        '“columns.day” is missing.',
      ),
      'a number where text belongs': (
        testFormat().replaceFirst('"test"', '7'),
        '“id” must be text in quotes, and not empty.',
      ),
      'empty text': (testFormat(id: ' '), '“id” must be text in quotes, and not empty.'),
      'text where true or false belongs': (
        testFormat(read: 'owed_is_positive = "yes"'),
        '“read.owed_is_positive” must be true or false.',
      ),
      'a share split without a line that tells of it': (
        testFormat(tables: "[new_units]\n'Example split' = \"20 for 1\""),
        '[new_units] needs [trades], and “rows.old_units” for the lines that it is about.',
      ),
      'a share split that isn’t two numbers': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "{Details}"\n[rows]\nold_units = ["split"]\n'
              "[new_units]\n'Example split' = \"20:1\"",
        ),
        '“new_units.Example split” must be written like "20 for 1".',
      ),
      'a share split without its day': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "{Details}"\n'
              "[since_split]\n'EXAMPLE' = \"20 for 1 after 2030-02-31\"",
        ),
        '“since_split.EXAMPLE” must be written like "20 for 1 after 2030-03-10".',
      ),
      'a place that nothing names': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "{Details}"\n[places]\nDepot = "Assets:Depot"',
        ),
        '“trades.place” and [places] need each other.',
      ),
      'a place without accounts for it': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "{Details}"\nplace = "In"',
        ),
        '“trades.place” and [places] need each other.',
      ),
      'a place that isn’t an account': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "{Details}"\nplace = "In"\n[places]\n"The depot" = "Depot"',
        ),
        '“places.The depot” must start with Assets or Liabilities and have at least one more part, '
            'such as Assets:Bank.',
      ),
      'places of nothing': (
        testFormat(tables: '[places]\nDepot = "Assets:Depot"'),
        '[places] needs [trades].',
      ),
      'a share split of nothing': (
        testFormat(tables: "[since_split]\n'EXAMPLE' = \"20 for 1 after 2030-03-10\""),
        '[since_split] needs [trades].',
      ),
      'text where a list belongs': (
        testFormat(tables: '[rows]\nskip = "Total"'),
        '“rows.skip” must be a list of texts, such as ["one", "two"].',
      ),
      'a list with a number in it': (
        testFormat(header: '"Date", 2'),
        '“match.header” must be a list of names, or of lists of names.',
      ),
      'a column that isn’t in the header': (
        testFormat(columns: 'amount = "Total"'),
        '“columns.amount” names “Total”, which isn’t in “match.header”.',
      ),
      'a column that is in the header twice': (
        testFormat(header: '"Date", "Details", "Sum", "Sum"', columns: 'amount = "Sum"'),
        '“columns.amount” names “Sum”, which is in “match.header” twice. Use its number instead.',
      ),
      'a column number that is too high': (
        testFormat(columns: 'amount = 5'),
        '“columns.amount” is column 5, but [match] has 4 columns.',
      ),
      'a column that is neither name nor number': (
        testFormat(columns: 'amount = true'),
        '“columns.amount” must be the name of a column, or its number.',
      ),
      'a pattern that isn’t one': (
        testFormat(find: "account = '([0-9'"),
        '“find.account” isn’t a pattern this app can use: ([0-9',
      ),
      'a pattern with nothing to keep': (
        testFormat(find: r"account = 'Account \d+'"),
        '“find.account” must have round brackets around the part to keep.',
      ),
      'a way to write days without a year': (
        testFormat().replaceFirst('%Y-%m-%d', '%m-%d'),
        '“read.day” has no year (%Y or %y), so “find.balance_day” and “read.balance_day” must give '
            'a day that has one.',
      ),
      'a way to write days without a month': (
        testFormat().replaceFirst('%Y-%m-%d', '%Y-%d'),
        '“read.day” must have a day (%d), a month (%m, %b or %B) and a year (%Y or %y), such as '
            '"%d/%m/%Y".',
      ),
      'a day of the balance without a year': (
        testFormat(find: "balance = '(.+)'\nbalance_day = '(.+)'", read: 'balance_day = "%d %b"'),
        '“read.balance_day” must have a year (%Y or %y).',
      ),
      'a separator that is too long': (
        testFormat(read: 'separator = ", "'),
        '“read.separator” must be one character, such as ";".',
      ),
      'no currency': (
        testFormat(top: ''),
        'the currency must come from exactly one of currency, currency_in_name, find.currency, '
            'columns.currency or continued.currency.',
      ),
      'two currencies': (
        testFormat(top: 'currency = "SGD"\ncurrency_in_name = ["USD"]'),
        'the currency must come from exactly one of currency, currency_in_name, find.currency, '
            'columns.currency or continued.currency.',
      ),
      'a currency that isn’t one': (
        testFormat(top: 'currency = "S\$"'),
        'the currency “S\$” must be three capital letters, such as SGD.',
      ),
      'an account that isn’t one': (
        testFormat().replaceFirst('Assets:Test', 'Test'),
        '“account” must start with Assets or Liabilities and have at least one more part, such as '
            'Assets:Bank.',
      ),
      'two places for the account number': (
        testFormat(find: r"account = '(\d+)'", columns: 'amount = "In"\naccount = "Out"'),
        'the account number must come from only one of find.account, columns.account, '
            'continued.account or [[accounts]].',
      ),
      'several kinds of account in a file that isn’t a PDF': (
        testFormat(tables: "[[accounts]]\nabove = 'Loan'\naccount = \"Assets:Test\""),
        '[[accounts]] can only be used with [pdf].',
      ),
      'an account for all kinds of account': (
        testFormat(
          tables: "[pdf]\nend = 'End'\n[[accounts]]\nabove = 'Loan'\naccount = \"Assets:Test\"",
        ),
        '“account” can’t be used with [[accounts]], where each has its own.',
      ),
      'a key nobody knows in a kind of account': (
        testFormat(tables: "[[accounts]]\nbelow = 'Loan'"),
        '“accounts.below” isn’t a key a format can have. In [[accounts]] it can have above, '
            'column, worth, sums and account.',
      ),
      'a kind of account that isn’t in a list': (
        testFormat(tables: "[accounts]\nabove = 'Loan'"),
        '“accounts” must be a list of tables, each written as [[accounts]].',
      ),
      'no amount': (
        testFormat(columns: 'money_in = "In"'),
        '[columns] must have either “amount”, or both “money_in” and “money_out”.',
      ),
      'two kinds of amount': (
        testFormat(columns: 'amount = "Out"\nmoney_in = "In"'),
        '[columns] can’t have “amount” together with “money_in” or “money_out”.',
      ),
      'half of a foreign amount': (
        testFormat(columns: 'amount = "Out"\nforeign_amount = "In"'),
        '[columns] needs “foreign_amount” and “foreign_currency” together.',
      ),
      'a day without a balance': (
        testFormat(find: "balance_day = '(.+)'"),
        '“find.balance_day” needs “find.balance” or “rows.closing_balance” as well.',
      ),
      'an opening balance that could be in two columns': (
        testFormat(tables: "[rows]\nopening_balance = 'Start'"),
        '“rows.opening_balance” needs “columns.balance”, or one column in “columns.amount”.',
      ),
      'a closing balance with an account in every row': (
        testFormat(
          columns: 'amount = "In"\naccount = "Out"',
          tables: "[rows]\nclosing_balance = 'End'",
        ),
        '“rows.closing_balance” is for one account, so it can’t be used with columns.account, '
            'columns.currency, continued.account or continued.currency.',
      ),
      'a closing balance in two places': (
        testFormat(
          find: "balance = '(.+)'",
          columns: 'amount = "In"',
          tables: "[rows]\nclosing_balance = 'End'",
        ),
        'the closing balance must come from only one of find.balance or rows.closing_balance.',
      ),
      'a PDF whose tables have no end': (testFormat(tables: '[pdf]'), '“pdf.end” is missing.'),
      'a PDF with a separator': (
        testFormat(read: 'separator = ";"', tables: "[pdf]\nend = 'End'"),
        '“read.separator” can’t be used with [pdf], where the header says where columns are.',
      ),
      'a PDF with one balance for all accounts': (
        testFormat(find: "balance = '(.+)'", tables: "[pdf]\nend = 'End'"),
        '“find.balance” can’t be used with [pdf], because a PDF can be about several accounts. Use '
            '“rows.closing_balance”.',
      ),
      'a name for a currency that isn’t one': (
        testFormat(tables: '[currencies]\n"US Dollar" = "Dollar"'),
        'the currency “Dollar” must be three capital letters, such as SGD.',
      ),
      'a plain word that says nothing': (
        testFormat(tables: '[words]\nstripe_fee = ""'),
        '“words.stripe_fee” must be text in quotes.',
      ),
      'a column to split under a header': (
        testFormat(tables: "[split]\ncolumn = 2\npattern = '(.+) (.+)'"),
        '[split] can only be used with “match.shape” or [pdf].',
      ),
      'a table that ends in two ways': (
        testFormat(tables: "[pdf]\nend = 'End'\nends_with_page = true"),
        '“pdf.end” can’t be used with “pdf.ends_with_page”.',
      ),
      'names of columns on no line': (
        testFormat(tables: "[pdf]\nend = 'End'\nheader_lines = 0"),
        '“pdf.header_lines” must be a number from 1 to 9.',
      ),
      'accounts by column and by line': (
        testFormat(
          columns: '',
          tables:
              '[pdf]\nend = "End"\n[[accounts]]\ncolumn = "Out"\nabove = "Loan"\n'
              'account = "Assets:Test"',
        ).replaceFirst('account = "Assets:Test"\n', ''),
        '“accounts.column” can’t be used with “accounts.above” or “accounts.worth”.',
      ),
      'accounts by column with an amount for all': (
        testFormat(
          columns: 'amount = "In"',
          tables: '[pdf]\nend = "End"\n[[accounts]]\ncolumn = "Out"\naccount = "Assets:Test"',
        ).replaceFirst('account = "Assets:Test"\n', ''),
        '“columns.amount” can’t be used with “accounts.column”.',
      ),
      'half of what an account was worth': (
        testFormat(
          tables:
              "[pdf]\nend = 'End'\n[[accounts]]\nabove = 'Fund'\nworth = 'Fund,(.*)'\n"
              'account = "Assets:Test"',
        ).replaceFirst('account = "Assets:Test"\n', ''),
        '“accounts.worth” must have round brackets around what the account was worth before the '
            'rows, and around what it was worth after them.',
      ),
      'what an account holds, but not what it was worth': (
        testFormat(tables: "[pdf]\nend = 'End'\n[holdings]\nheader = ['Name']"),
        '[holdings] needs “find.balance_day”, which says when an account held them.',
      ),
      'what an account holds in a file that isn’t a PDF': (
        testFormat(
          find: "balance = '^Balance (.*)\$'\nbalance_day = '^As of (.*)\$'",
          tables:
              '[holdings]\nheader = ["Name", "Units", "Worth"]\nname = "Name"\n'
              "commodity = '^([A-Z]+)'\nunits = \"Units\"\nclosing = \"Worth\"",
        ),
        '[holdings] can only be used with [pdf].',
      ),
      'an account with only a balance in a file that isn’t a PDF': (
        testFormat(
          find: "balance = '^Balance (.*)\$'\nbalance_day = '^As of (.*)\$'",
          tables:
              "[[balances]]\nline = '^Deposit (.*),(.*)\$'\naccount = \"Assets:Test\"\n"
              'currency = "SGD"',
        ),
        '[[balances]] can only be used with [pdf], and needs “find.balance_day”, which says when '
            'the accounts held them.',
      ),
      'an account with only a balance in no currency': (
        testFormat(
          tables:
              "[pdf]\nend = 'End'\n[[balances]]\nline = '^Deposit (.*),(.*)\$'\n"
              'account = "Assets:Test"',
        ),
        '“balances.line” must have round brackets around the number of the account, around the '
            'currency unless “balances.currency” says it, and around the balance.',
      ),
      'an account with only a balance in a currency that isn’t one': (
        testFormat(
          tables:
              "[pdf]\nend = 'End'\n[[balances]]\nline = '^Deposit (.*),(.*)\$'\n"
              'account = "Assets:Test"\ncurrency = "Dollar"',
        ),
        '“balances.currency” must be three capital letters, such as SGD.',
      ),
      'a total of accounts in different currencies': (
        testFormat(
          tables:
              "[pdf]\nend = 'End'\n[[balances]]\nline = '^Loan (.*),(.*),(.*)\$'\n"
              "account = \"Liabilities:Test\"\ntotal = '^Total (.*)\$'",
        ),
        '“balances.total” must have round brackets around the total, and needs '
            '“balances.currency”.',
      ),
      'a loan that is neither true nor false': (
        testFormat(
          tables:
              "[pdf]\nend = 'End'\n[[balances]]\nline = '^Loan (.*),(.*)\$'\n"
              'account = "Liabilities:Test"\ncurrency = "SGD"\nloan = "yes"',
        ),
        '“balances.loan” must be true or false.',
      ),
      'money from the same account that isn’t in any column': (
        testFormat(
          columns: '',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\nprice = "In"\narrived = ["Buy"]\n'
              'commodity = "X-{Details}"\ncash = true',
        ),
        '“trades.cash” needs “columns.amount”.',
      ),
      'a sign that says which way money went, without money': (
        testFormat(
          columns: 'amount = "In"',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "X-{Details}"\nsigned = true',
        ),
        '“trades.signed” needs “trades.cash”, and can’t be used with [direction].',
      ),
      'a sign and a column that both say which way money went': (
        testFormat(
          columns: 'amount = "In"',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'commodity = "X-{Details}"\ncash = true\nsigned = true\n'
              '[direction]\ncolumn = "Out"\nmoney_in = ["CR"]\nmoney_out = ["DR"]',
        ),
        '“trades.signed” needs “trades.cash”, and can’t be used with [direction].',
      ),
      'units that were moved and also bought': (
        testFormat(
          columns: 'amount = "In"',
          tables:
              '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\n'
              'moved = ["Rights", "Buy"]\ncommodity = "X-{Details}"',
        ),
        '“Buy” can’t be in “trades.moved” and also mean that units were bought or sold.',
      ),
      'a table on one of two sheets, and on both of them': (
        testFormat(match: 'sheet = "Trades"\nsheet_above = "Summary"'),
        '[match] can’t have both “sheet_above” and “sheet”.',
      ),
      'only what an account holds, without what the file is': (
        '$onlyHoldings\n[pdf]\nend = "End"',
        '“match.contains” is missing.',
      ),
      'only what an account holds, with a column for a row': (
        '$onlyHoldings\n[match]\ncontains = "Holdings"\n[pdf]\nend = "End"\n'
            '[columns]\nday = "Name"',
        '[columns] is about rows, so it needs “match.header”.',
      ),
      'only what an account holds, with what came and went': (
        '$onlyHoldings\narrived = "Worth"\n[match]\ncontains = "Holdings"\n[pdf]\nend = "End"',
        '“holdings.opening”, “arrived” and “left” are for checking rows, so they need '
            '“accounts.worth”.',
      ),
      'only what an account holds, with what paid income': (
        '$onlyHoldings\nincome = "Worth"\n[match]\ncontains = "Holdings"\n[pdf]\nend = "End"',
        '“holdings.income”, “income_rows” and “sum” are for rows without an amount, so they need '
            '“accounts.worth”, which proves the amounts.',
      ),
      'what investments cost together, but not each': (
        '$onlyHoldings\ntotal_cost = "Cost,(.*)"\n$pdfOnly',
        '“holdings.total_cost” needs “holdings.cost”.',
      ),
      'codes of investments that are in a column and in their names': (
        '$onlyHoldings\ncode = "Units"\nown_code = "([a-z]+)"\n$pdfOnly',
        '“holdings.own_code” is looked for in names, so it can’t be used with “holdings.code”.',
      ),
      'a line of an investment that it doesn’t have': (
        '$onlyHoldings\nlines = 2\nclosing_line = 3\n$pdfOnly',
        '“holdings.closing_line” must be one of the “holdings.lines” of each investment.',
      ),
      'more lines of an investment than a table can have': (
        '$onlyHoldings\nlines = 10\n$pdfOnly',
        '“holdings.lines” must be a number from 1 to 9.',
      ),
      'sums of rows that nothing proves': (
        portfolio(accounts: "[accounts.sums]\n\"Fee\" = 'Fee,(.*)'", worth: ''),
        '“accounts.sums” needs “accounts.worth”, which proves the amounts.',
      ),
      'sums of rows that aren’t a table': (
        portfolio(accounts: 'sums = "Fee"'),
        '“accounts.sums” must be a table, written as [accounts.sums] below its [[accounts]].',
      ),
      'a sum of rows without what it is': (
        portfolio(accounts: "[accounts.sums]\n\"Fee\" = 'Fee,'"),
        '“accounts.sums.Fee” must have round brackets around what the rows come to.',
      ),
      'a sum of rows whose money could have gone either way': (
        portfolio(accounts: "[accounts.sums]\n\"Levy\" = 'Levy,(.*)'"),
        '“Levy” in “accounts.sums” must be in “direction.money_in” or “direction.money_out” too.',
      ),
      'rows with income whose money could have gone either way': (
        portfolio(holdings: 'income = "Paid"\nincome_rows = ["Coupon"]'),
        '“Coupon” in “holdings.income_rows” must be in “direction.money_in” or '
            '“direction.money_out” too.',
      ),
      'income without the rows that have it': (
        portfolio(holdings: 'income = "Paid"'),
        '“holdings.income” and “holdings.income_rows” need each other.',
      ),
      'the sum of all without the income in it': (
        portfolio(holdings: "sum = '^Total\$'"),
        '“holdings.sum” needs “holdings.income”.',
      ),
      'a balance before the rows without the one after them': (
        testFormat(find: "opening_balance = 'Start:,(.*)'"),
        '“find.opening_balance” needs “find.balance”.',
      ),
      'a balance in two places': (
        testFormat(find: "balance = '(.+)'", columns: 'amount = "In"\nbalance = "Out"'),
        '“find.balance” is for one account whose rows have no balance, so it can’t be used with '
            'columns.balance, columns.account, columns.currency, continued.account or '
            'continued.currency.',
      ),
      'a header and a shape': (
        testFormat(match: "shape = ['.+']"),
        '[match] must have either “header” or “shape”, and not both.',
      ),
      'a trade that never happens': (
        testFormat(
          columns: 'amount = "In"',
          tables: '[trades]\naction = "Details"\nunits = "Out"\ncommodity = "{Details}"',
        ),
        '[trades] must have “arrived”, “vested” or “left”.',
      ),
      'another currency in the text without its amount': (
        testFormat(tables: "[foreign]\npattern = 'for ([A-Z]{3})'"),
        '“foreign.pattern” must have round brackets around the currency, and then around the amount.',
      ),
      'money of the same owner without the rows': (
        testFormat(tables: '[own_money]'),
        '“own_money.rows” is missing.',
      ),
      'a fee without a column': (testFormat(tables: '[fee]'), '“fee.column” is missing.'),
      'a fee of an investment': (
        testFormat(
          columns: 'amount = "In"',
          tables:
              '[fee]\ncolumn = "Out"\n[trades]\naction = "Details"\nunits = "Out"\n'
              'arrived = ["Buy"]\ncommodity = "X-{Details}"',
        ),
        '[fee] can’t be used with [trades].',
      ),
      'an investment without a name': (
        testFormat(
          columns: 'amount = "In"',
          tables: '[trades]\naction = "Details"\nunits = "Out"\narrived = ["Buy"]\ncommodity = "X"',
        ),
        '“trades.commodity” must name a column in braces, such as "SGX-{Code}".',
      ),
    };
    for (final MapEntry(key: name, value: (toml, sentence)) in cases.entries) {
      test(name, () => expect(mistake(toml), 'mine.toml: $sentence'));
    }
  });

  test('text that isn’t TOML names the line', () {
    for (final toml in ['id = "a"\nbank = \n', 'id = "a"\n[match\n', '# note\nid: a\n']) {
      expect(mistake(toml), 'mine.toml: what starts on line 2 isn’t valid TOML.');
    }
    expect(mistake('id = "a"\nid = "b"'), 'mine.toml: “id” is there twice.');
    expect(mistake('id = "a"\n[id]\nx = 1'), startsWith('mine.toml: '));
  });

  test('without the name of a file the sentence still reads well', () {
    expect(
      () => Format.parse('id = 7'),
      throwsA(isFormatException.having((e) => e.message, 'message', startsWith('This format: '))),
    );
  });
}
