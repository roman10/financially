// Made from the files in formats/ by tool/embed_formats.dart. Change those, not this.

/// Another one whenever the formats or the code that reads files changed. The app then reads the files
/// that it holds once more.
const builtInReading = '204c9da0a2dc7d5b';

const builtInSources = {
  'airwallex.statement.toml': r"""
# Airwallex account statement, the PDF. Each file is about one currency, and every row has the balance
# after it. The files of all currencies can have the same account number.
id = "airwallex.statement"
bank = "Airwallex"
account = "Assets:Airwallex"

[match]
header = ["Date", "Details", "Credit", "Debit", "Balance"]
contains = '\bairwallex\.com$'

[pdf]
end = '^Page \d+ of \d+$'
page = '^Page (\d+) of (\d+)$'

[find]
account = '(?:^|,)Account number: ([\d-]+)$'
currency = '^([A-Z]{3}) Account Activity'
balance_day = '^Ending balance on (\w+ \d+ \d+),'

[columns]
day = "Date"
text = "Details"
money_in = "Credit"
money_out = "Debit"
balance = "Balance"

# “Conversion Buy SGD 130.00 1 USD = 1.300000 SGD” on the side that paid, and “Conversion Sell USD ...” on
# the other. Each names what the other one has.
[foreign]
pattern = '^Conversion (?:Buy|Sell) ([A-Z]{3}) (\d[\d,]*(?:\.\d+)?)(?: |$)'

[read]
day = "%b %d %Y"

[rows]
opening_balance = '^,Starting balance,'
closing_balance = '^,Ending balance,'
""",
  'saxo.cash.statement.toml': r"""
# Saxo Bank account statement, the PDF. It has the same rows as saxo.cash.
id = "saxo.cash.statement"
bank = "Saxo"
account = "Assets:Saxo"
note = "This file says what shares cost and what they were sold for, but not how many there were. The report of your trades says that. If you haven’t imported it yet, download it from Saxo as an Excel file. The app then puts the two together."

[match]
header = ["Posting Date", "Value Date", "Event", "Net Change", "Cash Balance", "Comment"]
contains = '^Account Statement Report$'

[pdf]
ends_with_page = true
centred = true

[find]
account = '^Account Statement, ([\w/]+), [A-Z]{3}$'
currency = '^Account Statement, [\w/]+, ([A-Z]{3})$'
opening_balance = '^(-?[\d,]+\.\d\d),(?:-?[\d,]+\.\d\d,){3}-?[\d,]+\.\d\d$'
balance = '^(?:-?[\d,]+\.\d\d,){3}(-?[\d,]+\.\d\d),-?[\d,]+\.\d\d$'
balance_day = '^\d+-\w+-\d+ - (\d+-\w+-\d+)$'

[columns]
day = "Posting Date"
text = ["Event", "Comment"]
amount = "Net Change"
balance = "Cash Balance"

[read]
day = "%d-%b-%Y"
""",
  'saxo.cash.toml': r"""
# Saxo Bank account statement: the cash in one account, saved as CSV. Every row has the balance after
# it. The file doesn't say which currency it is in, so that has to be in its name.
id = "saxo.cash"
bank = "Saxo"
account = "Assets:Saxo"
currency_in_name = [
  "SGD", "USD", "EUR", "GBP", "HKD", "JPY", "AUD", "CAD", "CHF", "CNH", "DKK", "MYR", "NOK", "NZD",
  "SEK",
]

[match]
header = [
  "Account ID", "Posting Date", "Value Date", "Event", "Net Change", "Cash Balance", "Comment",
]

[columns]
day = "Posting Date"
text = ["Event", "Comment"]
amount = "Net Change"
balance = "Cash Balance"
account = "Account ID"

[read]
day = "%d-%b-%Y"
""",
  'saxo.cash.v2.toml': r"""
# Saxo Bank account statement, saved as XLSX. The first sheet has the currency and the balances, and
# the second has the rows of saxo.cash.
id = "saxo.cash.v2"
bank = "Saxo"
account = "Assets:Saxo"
note = "This file says what shares cost and what they were sold for, but not how many there were. The report of your trades says that. If you haven’t imported it yet, download it from Saxo as an Excel file. The app then puts the two together."

[match]
header = [
  "Account ID", "Posting Date", "Value Date", "Event", "Net Change", "Cash Balance", "Comment",
]
sheet_above = "Account Summary"
contains = '^Account ID,Currency,Start Cash Balance,Credited,Debited,End Cash Balance,Account value'

[find]
currency = '^[^,]+,([A-Z]{3}),'
opening_balance = '^[^,]+,[A-Z]{3},([^,]*),'
balance = '^[^,]+,[A-Z]{3},[^,]*,[^,]*,[^,]*,([^,]*),'

[columns]
day = "Posting Date"
text = ["Event", "Comment"]
amount = "Net Change"
balance = "Cash Balance"
account = "Account ID"

[read]
day = "%d-%b-%Y"
""",
  'saxo.portfolio.toml': r"""
# Saxo Bank portfolio report, the PDF. Only its list of holdings is read: how many shares there are and
# what they are worth. The rows for the money and the trades are in files of their own.
id = "saxo.portfolio"
bank = "Saxo"
account = "Assets:Saxo"

[match]
contains = '^Holdings, [A-Z]{3}$'

[pdf]
end = '^(Total,|Page \d+ of \d+)'
page = 'Page (\d+) of (\d+)'
# The name of a share goes on above and below the line with its numbers.
centred = true

[holdings]
header_lines = 3
header = [
  "Instrument", "Instrument currency", "Quantity", "Conversion Rate", "Open price", "Current price",
  "% Price change", "Unrealized P/L", "Market Value", "Market Value %",
]
name = 1
commodity = '\(ISIN: ?([A-Z]{2}[A-Z0-9]{9}\d)\)$'
units = "Quantity"
closing = "Market Value"
# What each kind of investment is worth in the summary.
total = '^(?!Cash,|Total Accruals,|Grand Total,)[A-Z][\w &-]*,(?:-|-?[\d,]+\.\d\d),(-?[\d,]+\.\d\d),-?[\d.]+ %$'

[find]
# A report about several accounts doesn't say which one has what, so it isn't read.
account = 'Account\(s\): (\w+/\w+),Generated at:'
currency = '^Holdings, ([A-Z]{3})$'
balance_day = '^(\d\d-[A-Z][a-z]{2}-\d{4})$'

[read]
day = "%d-%b-%Y"
""",
  'saxo.trades.toml': r"""
# Saxo Bank trades with their bookings, saved as XLSX. The sheet of trades has what each one cost in
# the currency of the account, with all fees. Only the sheet of bookings has the number of the account.
#
# The rows of the account statement name the number of the trade, so the money isn't counted twice.
# The price isn't read, because it can be in another currency.
id = "saxo.trades"
bank = "Saxo"
account = "Assets:Saxo"

[match]
sheet = "Trades"
header = [
  "Client ID", "Trade Date", "Value Date", "Position ID", "Trade ID", "Corporate Action Id",
  "Bk Record Id", "Booking Id", "Transaction Type", "Event",
  [
    "Booked Amount (SGD)", "Booked Amount (USD)", "Booked Amount (EUR)", "Booked Amount (GBP)",
    "Booked Amount (HKD)", "Booked Amount (JPY)", "Booked Amount (AUD)", "Booked Amount (CAD)",
    "Booked Amount (CHF)", "Booked Amount (CNH)", "Booked Amount (DKK)", "Booked Amount (MYR)",
    "Booked Amount (NOK)", "Booked Amount (NZD)", "Booked Amount (SEK)",
  ],
  "Currency", "Conversion Rate", "Conversion cost", "Realized P/L", "Total cost", "Instrument",
  "Instrument Symbol", "Instrument ISIN", "Instrument currency", "Type", "Exchange Description",
  "Order ID", "Adjusted Trade Date", "Trade execution date", "Trade Event Type", "Trade Type",
  "Open/Close", "Traded Quantity", "Price", "Traded Value", "Spread cost", "From Derivative",
  "Underlying asset type",
]

[find]
# In the sheet of bookings, where the number of the trade comes after that of the account.
account = '^(\w+/\w+),\d+,'

[columns]
day = "Trade Date"
text = "Instrument"
amount = 11
currency = "Currency"
reference = "Trade ID"

[read]
day = "%d-%b-%Y"

[expect]
"Transaction Type" = ["Trade"]

[trades]
action = "Event"
arrived = ["Buy To Open"]
left = ["Sell To Close"]
moved = ["Transfer in To Open", "Transfer out To Close"]
units = "Traded Quantity"
# The symbol changes when a company takes another name, and this doesn't.
commodity = "{Instrument ISIN}"
name = "Instrument"
cash = true
""",
  'sg.arta.statement.toml': r"""
# Arta Finance monthly statements, the PDFs. BNY Pershing keeps the account and writes them.
#
# Money that isn't invested is in a money market fund. Both are the money of the account here, because
# the fund is worth 1 US dollar for each unit, and the bank moves money in and out by itself.
id = "sg.arta.statement"
bank = "Arta Finance"
account = "Assets:Arta"
currency = "USD"

[match]
header = [
  "Process/ Settlement Date", ["Trade/ Transaction Date", ""], "Activity Type", "Description",
  "Quantity", "Price", "Accrued Interest", "Amount", "Currency",
]
contains = '(?:ARTAFINANCE\.COM|artafinance\.com)'

[pdf]
end = '^(?:TOTAL [A-Z]|Total Value of Transactions|Total Accrued Interest,|Transactions Summary|Page \d+ of \d+)'
header_lines = 3
close_columns = true
page = '^Page (\d+) of (\d+)$'
# What went in and out of the money market fund.
skip = ['^[\d/]+,(?:Opening Balance|Closing Balance|Deposit|Withdrawal),']

[find]
account = 'Account Number: ([A-Z\d-]+)$'
balance_day = '^(?:.*,)?\w+ \d+, \d{4} - (\w+ \d+, \d{4})$'
opening_balance = '^TOTAL CASH, MONEY FUNDS AND BANK DEPOSITS,\$([\d,.]+\.\d\d),'
balance = '^TOTAL CASH, MONEY FUNDS AND BANK DEPOSITS,\$[\d,.]+\.\d\d,\$([\d,.]+\.\d\d)(?:,|$)'

[split]
column = "Activity Type"
pattern = '(?:PURCHASED|SOLD|SECURITY REDEEMED) ([A-Z0-9.]+)'

[columns]
day = "Process/ Settlement Date"
purchased = "Trade/ Transaction Date"
text = ["Activity Type", "Description"]
amount = "Amount"

[read]
day = "%m/%d/%y"
balance_day = "%B %d, %Y"

[expect]
"Currency" = ["USD"]

[rows]
skip = [
  # Headings.
  '^,*(?:Securities Bought and Sold|Dividends and Interest|Distributions|Fees|Cash Withdrawals and Deposits|Other Transactions),*$',
  '^,*Total (?:Securities Bought and Sold|Dividends and Interest|Distributions|Fees|Cash Withdrawals and Deposits|Other Transactions)\b',
  # What the rows in each currency come to.
  '^,*(?:U\.S\. DOLLARS|[A-Z ]+),*(?:-?[\d,.]+,+){2}[A-Z]{3}$',
]

[continued]
text = ["Activity Type", "Description"]

[trades]
action = "Activity Type"
arrived = ["PURCHASED"]
left = ["SOLD", "SECURITY REDEEMED"]
# A note that is paid back in shares, and shares that go to another part of the same account.
moved = ["MERGER SECURITY EXCHANGED", "ACTIVITY WITHIN YOUR ACCT"]
units = "Quantity"
price = "Price"
commodity = "{10}"
name = "Description"
cash = true
signed = true

[holdings]
header = [
  "", "Security Identifier", "Quantity", "Market Price", "Market Value", ["Unrealized Gain/Loss", ""],
  ["Estimated Annual Income", ""], ["Estimated Yield", ""], ["Accrued Interest", ""],
]
header_lines = 2
name = 1
code = "Security Identifier"
# Such as "*" or "*,5" for what is said below the table, and "M" for what is held on margin. A number
# can stand right before the name. That of a company can also start with one, such as "3M".
marks = '(?:[*M\d](?:,[*M\d])* |[*\d](?:,[*\d])*(?=[A-Z]{2}))'
units = "Quantity"
closing = "Market Value"
skip = ['^Total ']
total = '^TOTAL (?!CASH\b)[^,]+,\$([\d,.]+\.\d\d)(?:,|$)'
""",
  'sg.citi.card.toml': r"""
# Citibank Singapore credit cards: account activity saved as CSV. The file has no header, no balance
# and no currency. Its columns are the day, the text, two for amounts, and the card number. Money
# spent is negative. Only the first amount column has been seen in use.
id = "sg.citi.card"
bank = "Citi"
account = "Liabilities:Citi:Card"
currency = "SGD"

[match]
shape = ['\d\d/\d\d/\d{4}', '.+', '(-?[\d,.]+)?', '(-?[\d,.]+)?', "'?\\d{16}'?"]

[columns]
day = 1
text = 2
amount = [3, 4]
account = 5

[read]
day = "%d/%m/%Y"
""",
  'sg.cpf.history.toml': r"""
# CPF transaction history, the PDF for a period that a person chooses. Every row has a column for each
# of the three accounts, so a transfer between them is one row. Interest comes once a year, as INT.
#
# The appendix explains the codes, such as CON for contributions and HSE for housing.
id = "sg.cpf.history"
bank = "CPF"
currency = "SGD"

[match]
header = [
  "Date", "Code", "For Mth/ Year of", "Ref", "Ordinary Account ($)", "Special Account ($)",
  "MediSave Account ($)",
]
contains = '^Transaction history$'

[pdf]
header_lines = 3
end = '^(REF [A-Z] :|\d+ of \d+$)'
page = '^(\d+) of (\d+)$'

[[accounts]]
column = "Ordinary Account ($)"
account = "Assets:CPF:Ordinary"

[[accounts]]
column = "Special Account ($)"
account = "Assets:CPF:Special"

[[accounts]]
column = "MediSave Account ($)"
account = "Assets:CPF:MediSave"

[find]
account = '^\(CPF Account Number: ([A-Z0-9]+)\)$'
balance_day = '^\(From \d+ \w+ \d+ to (\d+ \w+ \d+)\)$'

[columns]
day = "Date"
text = ["Code", "For Mth/ Year of", "Ref"]

[read]
day = "%d %b %Y"

[rows]
opening_balance = '^\d+ \w+ \d+,BAL,'
closing_balance = '^\d+ \w+ \d+,BAL,'
""",
  'sg.cpf.yearly.toml': r"""
# CPF yearly statement of account, the PDF. Every row has a column for each
# of the three accounts, so a transfer between them is one row. Interest comes once a year, as INT.
#
# The appendix explains the codes, such as CON for contributions and HSE for housing.
id = "sg.cpf.yearly"
bank = "CPF"
currency = "SGD"

[match]
header = [
  "Date", "Code", "For Mth/ Year of", "Ref", "Ordinary Account ($)", "Special Account ($)",
  "MediSave Account ($)",
]
contains = '^Yearly Statement of Account for \d{4}$'

[pdf]
header_lines = 3
end = '^(REF [A-Z] :|See Appendix |\d+ of \d+$)'
page = '^(\d+) of (\d+)$'

[[accounts]]
column = "Ordinary Account ($)"
account = "Assets:CPF:Ordinary"

[[accounts]]
column = "Special Account ($)"
account = "Assets:CPF:Special"

[[accounts]]
column = "MediSave Account ($)"
account = "Assets:CPF:MediSave"

[find]
account = '^\(CPF Account Number: ([A-Z0-9]+)\)$'
balance_day = '^\(For \d+ \w+ \d+ to (\d+ \w+ \d+)\)$'

[columns]
day = "Date"
text = ["Code", "For Mth/ Year of", "Ref"]

[read]
day = "%d %b"
balance_day = "%d %b %Y"
ends_on_balance_day = true

[rows]
opening_balance = '^\d+ \w+,BAL,'
closing_balance = '^\d+ \w+,BAL,'
""",
  'sg.dbs.account.toml': r"""
# DBS accounts that can hold several currencies: "Transaction History" saved as CSV from digibank.
# Each file is about one currency. Some text has commas that the bank doesn't quote, so a line can
# have more cells than the header. They all belong to the last column.
id = "sg.dbs.account"
bank = "DBS"
account = "Assets:DBS"

[match]
header = [
  "Transaction Date", "Value Date", "Statement Code", "Reference", "Debit Amount",
  "Credit Amount", "Client Reference", "Additional Reference", "Misc Reference",
]

[find]
account = '^Account Details For:,.*?([\d-]{9,}),*$'
currency = 'Currency:, *([A-Z]{3}) - '
balance = 'Ledger Balance:,(-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = 'Statement as at:, *(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
text = ["Statement Code", "Reference", "Client Reference", "Additional Reference", "Misc Reference"]
money_out = "Debit Amount"
money_in = "Credit Amount"

[read]
day = "%d %b %Y"
""",
  'sg.dbs.account.v2.toml': r"""
# DBS and POSB accounts in Singapore dollars: "Transaction History" saved as CSV from digibank.
# Some text has commas that the bank doesn't quote, so a line can have more cells than the header.
# They all belong to the last column.
id = "sg.dbs.account.v2"
bank = "DBS"
account = "Assets:DBS"
currency = "SGD"

[match]
header = [
  "Transaction Date", "Reference", "Debit Amount", "Credit Amount", "Transaction Ref1",
  "Transaction Ref2", "Transaction Ref3",
]

[find]
account = '^Account Details For:,.*?([\d-]{9,}),*$'
balance = 'Ledger Balance:,(-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = 'Statement as at:, *(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
text = ["Reference", "Transaction Ref1", "Transaction Ref2", "Transaction Ref3"]
money_out = "Debit Amount"
money_in = "Credit Amount"

[read]
day = "%d %b %Y"
""",
  'sg.dbs.account.v3.toml': r"""
# DBS and POSB accounts, each file about one currency: "Transaction History" saved as CSV from
# digibank, as it has been since the end of 2026.
id = "sg.dbs.account.v3"
bank = "DBS"
account = "Assets:DBS"

[match]
header = [
  "Transaction Date", "Value Date", "Statement Code", "Description", "Supplementary Code",
  "Supplementary Code Description", "Client Reference", "Additional Reference", "Status",
  "Currency", "Debit Amount", "Credit Amount",
]

[find]
account = '^Account Details For:,.*?([\d-]{9,}),*$'
currency = 'Currency:, *([A-Z]{3}) - '
balance = 'Ledger Balance:,(?:[A-Z]{3} )?(-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = 'Statement as at:, *(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
# The second one has the supplementary code and both references in it, but is empty for interest. The
# first one says what the statement code stands for.
text = ["Supplementary Code Description", "Description"]
money_out = "Debit Amount"
money_in = "Credit Amount"

[expect]
"Status" = ["Settled"]

[read]
day = "%d %b %Y"
""",
  'sg.dbs.account.v4.toml': r"""
# DBS and POSB accounts, each file about one currency: "Transaction History" saved as CSV from
# digibank, as it is for some accounts at the end of 2026.
id = "sg.dbs.account.v4"
bank = "DBS"
account = "Assets:DBS"

[match]
header = [
  "Transaction Date", "Transaction Code", "Description", "Transaction Ref1", "Transaction Ref2",
  "Transaction Ref3", "Status", "Debit Amount", "Credit Amount",
]

[find]
account = '^Account Details For:,.*?([\d-]{9,}),*$'
currency = 'Ledger Balance:,([A-Z]{3}) '
balance = 'Ledger Balance:,(?:[A-Z]{3} )?(-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = 'Statement as at:, *(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
# The second one has all references in it, but is empty for interest.
text = ["Transaction Code", "Description"]
money_out = "Debit Amount"
money_in = "Credit Amount"

[expect]
"Status" = ["Settled"]

[read]
day = "%d %b %Y"
""",
  'sg.dbs.deposit.toml': r"""
# Statements of a POSB Child Development Account, the PDFs. One is about a calendar year.
id = "sg.dbs.deposit"
bank = "DBS"
account = "Assets:DBS"
currency = "SGD"

[match]
header = ["Date", "Details of Transactions", "Withdrawal($)", "Deposit($)", "Balance($)"]
contains = '^Details of Your '

[pdf]
end = '^(?:Total Interest Earned in a Year|Message For You)'
page = '^Page (\d+) of (\d+)$'

[find]
account = '^Details of Your .*,Account No\.: (\d[\d-]+)$'
balance_day = '^As at (\d+ \w+ \d+)$'

[columns]
day = "Date"
text = "Details of Transactions"
money_out = "Withdrawal($)"
money_in = "Deposit($)"
balance = "Balance($)"

[read]
day = "%d %b"
ends_on_balance_day = true
balance_day = "%d %b %Y"

[rows]
opening_balance = '^,Balance Brought Forward,'
closing_balance = '^,Balance Carried Forward,'
skip = ['^,Total,']

[continued]
text = "Details of Transactions"
""",
  'sg.dbs.srs.toml': r"""
# DBS Supplementary Retirement Scheme account, saved as CSV from digibank.
id = "sg.dbs.srs"
bank = "DBS"
account = "Assets:DBS:SRS"
currency = "SGD"

[match]
header = ["Date", "Code", "Reference No.", "Debit(Withdrawal)", "Credit(Deposit)"]

[find]
account = 'SRS Account ([\d -]+)'
balance = 'Available Cash Balance:,(-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = 'Statement as at:, *(\d+ \w+ \d+)'

[columns]
day = "Date"
text = ["Code", "Reference No."]
money_out = "Debit(Withdrawal)"
money_in = "Credit(Deposit)"

[read]
day = "%d %b %Y"
""",
  'sg.dbs.srs.v2.toml': r"""
# DBS Supplementary Retirement Scheme account, saved as CSV from digibank, as it has been since the
# end of 2026.
id = "sg.dbs.srs.v2"
bank = "DBS"
account = "Assets:DBS:SRS"
currency = "SGD"

[match]
# The bank has a letter missing in the name of one.
header = [
  "Transaction Date", "Transaction Code", "Transaction ID", "Currency Code", "Transaction Amount",
  "Transaction Type", "Transaction Particulars 1",
  ["Transaction Partculars 2", "Transaction Particulars 2"], "Value Date",
]
contains = '^SRS Transactions,*$'

[find]
account = '^Account,([\d-]+),*$'
balance = '^Available Cash Balance, *SGD (-?[\d,]*\d(\.\d+)?)'
# The day of the download, not of the newest row.
balance_day = '^Date,(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
text = ["Transaction Partculars 2", "Transaction Particulars 1"]
reference = "Transaction ID"
amount = "Transaction Amount"

[direction]
column = "Transaction Type"
money_in = ["Credit"]
money_out = ["Debit"]

[expect]
"Currency Code" = ["SGD"]

[read]
day = "%d %b %Y"
""",
  'sg.dbs.statement.toml': r"""
# DBS and POSB consolidated statements, the PDFs. One is about several accounts, and about each
# currency that an account can hold. Every row has the balance after it, except in the account for CPF
# investments, where a line of its own has it at the end of a day.
id = "sg.dbs.statement"
bank = "DBS"

[currencies]
"SINGAPORE DOLLAR" = "SGD"
"UNITED STATES DOLLAR" = "USD"

[match]
header = [
  "Date", "Description", ["Contract No.", ""], "Withdrawal (-)", "Deposit (+)",
  ["Balance", "Balance (SGD)"],
]
contains = '^Consolidated Statement$'

[pdf]
# A table that goes on on the next page has the balance so far at its end.
end = '^(?:Balance Carried Forward(?:,|$)|Total:,|(?:Account Summary|Transaction Details) as of )'
page = 'Page (\d+) of (\d+)$'
# What happened to a fixed deposit. The money that came out of it is a row of the savings account.
not_read = ['^\d\d/\d\d/\d{4},\d{6,},']

[[accounts]]
account = "Assets:DBS:SRS"
# The second one is above the table with what the account holds.
above = '^(?:Supplementary Retirement Scheme Account,Account No\. |SRS Account,)(\d[\d-]+)(?:,|$)'

[[accounts]]
account = "Assets:DBS:CPF"
above = '^(?:CPF Investment Account,Account No\. |CPFIS-OA,)(\d[\d-]+)(?:,|$)'

[[accounts]]
account = "Assets:DBS"
above = '^(?!(?:Fixed Deposit|FIXED DEPOSIT|CPF|S(?:RS|upplementary)) ?).*,Account No\. (\d[\d-]+)$'

# Fixed deposits have no table like the others, but the first page says how much is in them.
[[balances]]
account = "Assets:DBS:Fixed-Deposit"
line = '^FIXED DEPOSIT,(\d[\d-]+),([A-Z]{3}),([\d,]+\.\d\d),'

# The table of this one can end without a balance.
[[balances]]
account = "Assets:DBS:CPF"
currency = "SGD"
line = '^CPFIS-OA,(\d[\d-]+),([\d,]+\.\d\d)$'

[find]
currency = '(?:^,CURRENCY: |,(?:Balance|Market Value##) \()([A-Z ]+)[,)]'
balance_day = '^Account Summary as at (\d+ \w+ \d+)$'

[columns]
day = "Date"
text = ["Description", "Contract No."]
money_out = "Withdrawal (-)"
money_in = "Deposit (+)"
balance = "Balance"

[read]
day = "%d/%m/%Y"
balance_day = "%d %b %Y"
minus = "-"

[rows]
opening_balance = '^,Balance Brought Forward,,,,(?:[A-Z]{3} )?[\d,.]+-?$'
balance_optional = true
closing_balance = '^,?Total Balance Carried Forward(?: in [A-Z]{3})?:.*\d'
skip = [
  '^,CURRENCY: ',
  # A month without interest ends with a line that has only its last day and the balance.
  '^\d\d/\d\d/\d{4},,,,,[\d.,]+-?$',
  # Those of the account for CPF investments can have no balance.
  '^,(?:Balance Brought Forward|Total Balance Carried Forward:),*$',
  # A mark above a table that goes on, or below one that ends.
  '^\w,[\d, ]*$',
]

[continued]
text = "Description"

# What was bought with retirement money. The table for that of CPF has more columns, but doesn't say
# what was gained.
[holdings]
header = [
  "Name", "Free Qty*", ["Pending Sales (Qty/ SGD)", ""], ["Unit Cost# (SGD)", ""],
  "Total Cost (SGD)", "Market Value## (SGD)", ["Unrealised Profit/Loss (SGD)", ""],
]
header_lines = 3
name = "Name"
# Singapore Savings Bonds and Treasury bills, with the day on which they end.
commodity = '^((?:SSB|TB) \w+)(?: \d{6})?$'
units = "Free Qty*"
# The bank doesn't always know the value.
closing = ["Market Value## (SGD)", "Total Cost (SGD)"]
total = '^Total:,(?:[\d,]+\.\d\d,(?=[\d,]+\.\d\d))?([\d,]+\.\d\d)'
""",
  'sg.hsbc.account.statement.toml': r"""
# HSBC Singapore composite statements, the PDFs. One is about all accounts of a customer. The amount
# of a row, and the balance after it, are on the last of its lines.
id = "sg.hsbc.account.statement"
bank = "HSBC"

[match]
header = ["Date", "Transaction Details", "Deposits", "Withdrawals", "Balance (DR=Debit)"]
contains = '^Composite Statement$'

[pdf]
end = '^BALANCE CARRIED FORWARD,'

# The CSV files don't have the number of the account, and the account has to be the same.
[[accounts]]
above = '^EVERYDAY GLOBAL ACC,[\d-]+$'
account = "Assets:HSBC"

[[accounts]]
above = '^HOME LOAN,([\d-]+)$'
account = "Liabilities:HSBC:Loan"

[find]
# In the second line of the header.
currency = '^,,,,([A-Z]{3})$'
balance_day = '(?:^|,)Statement Date,(\d\d[A-Z]{3}\d{4})$'

[columns]
day = "Date"
text = "Transaction Details"
money_in = "Deposits"
money_out = "Withdrawals"
balance = "Balance (DR=Debit)"

[read]
day = "%d%b%Y"
minus = "DR"

[rows]
# A page can end in the middle of a row.
skip = ['^,,,,[A-Z]{3}$', '^,BALANCE BROUGHT FORWARD,']
opening_balance = '^(,OPENING BALANCE|\d+\w+\d{4},BALANCE BROUGHT FORWARD),'
closing_balance = '^,CLOSING BALANCE,'

[continued]
text = "Transaction Details"
amount = true
""",
  'sg.hsbc.account.toml': r"""
# HSBC Singapore bank accounts: transaction history saved as CSV. The file has no header. Its columns
# are the day, the text, the amount and the balance after the row. It says neither the number of the
# account nor its currency.
id = "sg.hsbc.account"
bank = "HSBC"
account = "Assets:HSBC"
currency_in_name = ["SGD", "USD", "EUR", "GBP", "AUD", "NZD", "CAD", "CHF", "HKD", "JPY", "CNY"]

[match]
shape = ['\d\d/\d\d/\d{4}', '.+', '-?[\d,]*\d\.\d\d', '-?[\d,]*\d\.\d\d']

[columns]
day = 1
text = 2
amount = 3
balance = 4

[read]
day = "%d/%m/%Y"
""",
  'sg.hsbc.card.statement.toml': r"""
# HSBC Singapore credit card statements, the PDFs. Purchases are positive.
id = "sg.hsbc.card.statement"
bank = "HSBC"
account = "Liabilities:HSBC:Card"
currency = "SGD"

[match]
# The line above it has the first words of two of the names.
header = ["DATE", "DATE", "DESCRIPTION", "AMOUNT(SGD)"]
contains = '^POST,TRAN'

[pdf]
# On the first page, the summary of the account is to the right of the table.
beside = true
end = '^Continued on next page'

[find]
# The CSV files only have the last four digits, and the account has to be the same. The name on the
# card stands before the number in the table.
account = '(?:^(?:\d{4}-){3}|\d{4}-XXXX-XXXX-)(\d{4}),?$'
balance_day = '^(?:Statement )?From \d+ \w+ \d{4} to (\d+ \w+ \d{4})'

[columns]
day = 1
purchased = 2
text = "DESCRIPTION"
amount = "AMOUNT(SGD)"

[read]
day = "%d %b"
balance_day = "%d %b %Y"
minus = "CR"
owed_is_positive = true

[rows]
skip = ['^,,.* \d{4}-XXXX-XXXX-\d{4},$']
opening_balance = '^,,Previous Statement Balance,'
closing_balance = '^,,Total Due,'

[continued]
text = "DESCRIPTION"
""",
  'sg.hsbc.card.toml': r"""
# HSBC Singapore credit cards: transaction history saved as CSV. The file has no header, no balance
# and no currency. Its columns are the posting day, the text and the amount. Money spent is negative.
#
# The text ends with the day of the purchase, the last digits of the card, and the amount in the
# currency of the purchase. Payments don't have that amount.
id = "sg.hsbc.card"
bank = "HSBC"
account = "Liabilities:HSBC:Card"
currency = "SGD"

[match]
shape = [
  '\d\d/\d\d/\d{4}', '.+ \d\d/\d\d/\d{4} •••• •••• •••• \d{4}( .+)?', '-?[\d,]*\d\.\d\d',
]

[split]
column = 2
pattern = '(.+) (\d\d/\d\d/\d{4}) •••• •••• •••• (\d{4})(?: (-?[\d,]*\d\.\d\d) ([A-Z]{3}))?'

[columns]
day = 1
amount = 3
text = 4
purchased = 5
account = 6
foreign_amount = 7
foreign_currency = 8

[read]
day = "%d/%m/%Y"
""",
  'sg.ocbc.account.toml': r"""
# OCBC current and savings accounts: "Transaction History" saved as CSV from online banking.
# The first line of a row's text shares a line with its day, and the rest can be on lines below it.
id = "sg.ocbc.account"
bank = "OCBC"
account = "Assets:OCBC"
currency = "SGD"

[match]
header = [
  "Transaction date", "Value date", "Description", "Withdrawals (SGD)", "Deposits (SGD)",
]

[find]
account = '^Account details for:,.*?([\d-]{9,}),*$'
# There is no "balance_day", because the file doesn't give one. The balance is from the moment of
# the download, which can be weeks after the newest row. The app finds the opening balance once three
# files or more agree on it.
balance = 'Ledger Balance,(-?[\d,]*\d(\.\d+)?)'

[columns]
day = "Transaction date"
text = "Description"
money_out = "Withdrawals (SGD)"
money_in = "Deposits (SGD)"

[read]
day = "%d/%m/%Y"

[continued]
text = "Description"
""",
  'sg.ocbc.card.statement.toml': r"""
# OCBC credit card statements, the PDFs. Purchases are positive, and a payment is in brackets. They
# have only the day of each purchase, as the bank's CSV files do.
id = "sg.ocbc.card.statement"
bank = "OCBC"
account = "Liabilities:OCBC:Card"
currency = "SGD"

[match]
header = ["TRANSACTION DATE", "DESCRIPTION", "AMOUNT (SGD)"]

[pdf]
end = 'PAGE \d+ OF \d+$'
page = 'PAGE (\d+) OF (\d+)$'

[find]
# In the table, where the rows have a day, the name on the card is before its number.
account = '^[^,\d][^,]*,(\d{4}-\d{4}-\d{4}-\d{4}),$'
balance_day = '^(\d\d-\d\d-\d{4}),\d\d-\d\d-\d{4},S\$'

[columns]
day = "TRANSACTION DATE"
text = "DESCRIPTION"
amount = "AMOUNT (SGD)"

[read]
day = "%d/%m"
balance_day = "%d-%m-%Y"
minus = "()"
owed_is_positive = true

[rows]
# The name of the card, and the name on it with its number.
skip = ['^[A-Z][^,]*,,$', '^[^,\d][^,]*,\d{4}-\d{4}-\d{4}-\d{4},$']
opening_balance = '^,?LAST MONTH.S BALANCE,'
closing_balance = '^,?SUBTOTAL,'
# The bank can post a purchase days later, on the next statement.
days_overlap = true

[continued]
text = "DESCRIPTION"
""",
  'sg.ocbc.card.toml': r"""
# OCBC credit cards: "Transaction history" saved as CSV from online banking. It gives the credit
# limit but no balance. A supplementary card has a section of its own on the same bill.
id = "sg.ocbc.card"
bank = "OCBC"
account = "Liabilities:OCBC:Card"
currency = "SGD"

[match]
header = ["Transaction date", "Description", "Withdrawals (SGD)", "Deposits (SGD)"]
contains = "Credit limit"

[find]
account = '^Account details for:,.*?([\d-]{15,}),*$'

[columns]
day = "Transaction date"
text = "Description"
money_out = "Withdrawals (SGD)"
money_in = "Deposits (SGD)"

[read]
day = "%d/%m/%Y"

[rows]
skip = ['^(Main|Supplementary) [Cc]redit [Cc]ard']

[continued]
text = "Description"
""",
  'sg.ocbc.savings.statement.toml': r"""
# OCBC current and savings account statements, the PDFs. Every row has the balance after it. Of a home
# loan they only say what is still owed.
id = "sg.ocbc.savings.statement"
bank = "OCBC"
account = "Assets:OCBC"
currency = "SGD"

[match]
# The line above it has the rest of the names: Transaction Date, Value Date.
header = ["Date", "Date", "Description", "Cheque", "Withdrawal", "Deposit", "Balance"]
# A statement of a single account can come without this page. The period is then above the table.
contains = '^(INFORMATION AT A GLANCE|[^,]+,\d+ [A-Z]{3} \d{4} TO \d+ [A-Z]{3} \d{4})$'

[pdf]
# The totals can be alone on the last page, below the names of the columns.
end = '^(Deposit Insurance Scheme|Total Withdrawals/Deposits,)'
page = 'Page (\d+) of (\d+)$'
# Loans in other currencies.
not_read = ['^Your Total (?!Singapore Dollar ).*Loans,.*[1-9]']

[[balances]]
line = '^HOUSING LOAN,(\d[\d-]+),([\d,]+\.\d\d)$'
currency = "SGD"
account = "Liabilities:OCBC:Loan"
loan = true
total = '^Your Total Singapore Dollar Loans,([\d,]+\.\d\d)$'

[find]
account = '^Account No\. (\d[\d-]+)$'
# Alone on a line, or at the end of the period.
balance_day = '^(?:[^,]+,\d+ [A-Z]{3} \d{4} TO )?(\d+ [A-Z]{3} \d{4})$'

[columns]
# The bank's CSV files have this day too, and not the one from which the money earns interest.
day = 1
text = "Description"
reference = "Cheque"
money_out = "Withdrawal"
money_in = "Deposit"
balance = "Balance"

[read]
day = "%d %b"
balance_day = "%d %b %Y"

[rows]
opening_balance = ',BALANCE B/F,'
closing_balance = ',BALANCE C/F,'
# Interest is on the first day of the next month, but on the statement of this one.
days_overlap = true

[continued]
text = "Description"
""",
  'sg.ocbc.securities.toml': r"""
# OCBC Securities trades, saved as CSV. Each trade has two lines. The second one has the account
# number, the exchange and the currencies, under columns with other names.
#
# "Account" on the first line says where the units are held. Only purchases have been seen so far.
id = "sg.ocbc.securities"
bank = "OCBC"
account = "Assets:OCBC:Securities"

[match]
header = [
  "Date", "Account", "Code", "Name", "Action", "Quantity", "Price", "Nett amount",
  "Contract/Reference",
]

[columns]
day = "Date"
text = ["Account", "Action", "Code", "Name"]
reference = "Contract/Reference"
amount = "Nett amount"

[read]
day = "%d/%m/%Y"

[continued]
text = ["Code", "Name"]
account = "Account"
currency = "Nett amount"
price_currency = "Price"

[trades]
action = "Action"
arrived = ["Buy"]
left = ["Sell"]
units = "Quantity"
price = "Price"
commodity = "SGX-{Code}"
place = "Account"

[places]
CDP = "Assets:CDP"
SRS = "Assets:OCBC:SRS"
""",
  'sg.ocbc.srs.statement.toml': r"""
# OCBC statements of a Supplementary Retirement Scheme account, the PDFs. Every row of its cash has the
# balance after it. Below the cash are the units that came and went, which this leaves out, because the
# table after them has what the account holds at the end of the month.
id = "sg.ocbc.srs.statement"
bank = "OCBC"
account = "Assets:OCBC:SRS"
currency = "SGD"

[match]
header = ["DATE", "DESCRIPTION", "DEBIT ($)", "CREDIT ($)", "BALANCE ($)"]
contains = '^SUPPLEMENTARY RETIREMENT SCHEME$'

[pdf]
# Every page has the names of the columns, also one that only has something else below them.
end = '^(SECURITY INVESTMENT ACTIVITY$|INVESTMENT VALUE AS OF THIS MONTH$|Total Cost \(\$\),|OTHER INFORMATION$|\.{20}|.*/PG ?\d+ ?OF )'
page = '/PG ?(\d+) ?OF ?(\d+)'
# The units that came and went.
skip = ['^\d\d[A-Z]{3},(.+,)?[+-][\d.,]+(,[\d.,]+)?$', '^\d\d[A-Z]{3},.+BALANCE BROUGHT FORWARD,']

[find]
account = '^ACCOUNT NUMBER,(\d[\d-]+)$'
# Where the investments are listed.
balance_day = '^Quantity Receivable,at,(\d\d/\d\d/\d{4})$'

[columns]
day = "DATE"
text = "DESCRIPTION"
money_out = "DEBIT ($)"
money_in = "CREDIT ($)"
balance = "BALANCE ($)"

[read]
day = "%d%b"
balance_day = "%d/%m/%Y"

[rows]
opening_balance = '^\d\d[A-Z]{3},BAL. BROUGHT FORWARD,'

[continued]
text = "DESCRIPTION"

# Each investment has three lines: its units and what they cost, then the units on hold and what all of
# them are worth, and then the units still to come. Most shares have a name that only this bank uses.
[holdings]
header = ["Investment", "Quantity", "Cost ($)"]
lines = 3
name = "Investment"
units = "Quantity"
cost = "Cost ($)"
closing = "Cost ($)"
closing_line = 2
commodity = '^\w+ ((?:SSB|TB) \w+)(?: \d{6})?$'
own_code = '^(\S+) '
total_cost = '^Total Cost \(\$\),([\d,.]+)$'
""",
  'sg.ocbc.srs.toml': r"""
# OCBC Supplementary Retirement Scheme account, saved as CSV from online banking. No balance.
id = "sg.ocbc.srs"
bank = "OCBC"
account = "Assets:OCBC:SRS"
currency = "SGD"

[match]
header = ["Date", "Details", "Withdrawals (SGD)", "Deposits (SGD)"]

[find]
account = 'SRS Account ([\d -]+)'

[columns]
day = "Date"
text = "Details"
money_out = "Withdrawals (SGD)"
money_in = "Deposits (SGD)"

[read]
day = "%d %b %Y"
""",
  'sg.stashaway.statement.toml': r"""
# StashAway monthly statements, the PDFs. One is about several portfolios. Each has a table of what it
# holds, and one of its transactions if there were any.
#
# The money in a portfolio is what all of it is worth less its investments. The line for cash isn't
# used for that. In the month of the first deposit, it has that deposit as if it had been there before,
# and it can be in US dollars.
id = "sg.stashaway.statement"
bank = "StashAway"

[match]
# There was a second column of the total value until April 2026.
header = ["Date", "Transaction", "Units", "Value Per Unit", "Total Value", ["Total Value", ""]]
contains = '^PORTFOLIO DETAILS / '

[pdf]
# The number of the page.
end = '^\d+$'

[[accounts]]
above = '^Simple Plus$'
worth = '^Simple Plus,(\$[\d,.]+|-),.*,(\$[\d,.]+|-)$'
account = "Assets:StashAway:Simple-Plus"

[[accounts]]
above = '^Simple SGD$'
worth = '^Simple SGD,(\$[\d,.]+|-),.*,(\$[\d,.]+|-)$'
account = "Assets:StashAway:Simple-SGD"

# The rest of its name is how long it runs. There can be several at a time.
[[accounts]]
above = '^Simple Guaranteed \('
worth = '^Simple Guaranteed,(\$[\d,.]+|-),.*,(\$[\d,.]+|-)$'
account = "Assets:StashAway:Simple-Guaranteed"

[[accounts]]
above = '^Income Investing$'
worth = '^Income Investing,(\$[\d,.]+|-),.*,(\$[\d,.]+|-)$'
account = "Assets:StashAway:Income-Investing"

# Since May 2026, its rows have "-" in place of every amount. The line for all of it has what was paid
# in or out, and the fee, and the table of what it holds has the rest.
[accounts.sums]
"Deposit" = '^Income Investing,(?:\$[\d,.]+|-),(-?\$[\d,.]+|-),'
"Withdrawal" = '^Income Investing,(?:\$[\d,.]+|-),(-?\$[\d,.]+|-),'
"Management fee" = '^Income Investing,.*,(-?\$[\d,.]+|-),(?:\$[\d,.]+|-)$'

[holdings]
header = [
  "", "Opening Balance", ["Bought", "Investment"], ["Sold", "Redemption"], ["Rebates", "Dividends"],
  "Closing Balance", "Profit/Loss %", "Total",
]
name = 1
commodity = '\(([A-Z0-9]+)\)$'
opening = "Opening Balance"
arrived = "Bought"
left = "Sold"
closing = "Closing Balance"
units = "Total"
skip = ['^Cash [A-Z]{3}\b', '^Total$']
income = "Rebates"
income_rows = ["Dividend rebate"]
sum = '^Total$'

[find]
account = '^((?=\w*\d)[A-Z0-9]{8})(?:,|$)'
currency = '^(?:Reporting Currency: |,,,\()([A-Z]{3})(?:\),|$)'
balance_day = '^\d+ \w+ \d+ - (\d+ \w+ \d+)$'

[split]
column = "Transaction"
pattern = '(Deposit|Withdrawal|Management fee|Dividend rebate|Buy|Sell|Portfolio investment|Portfolio redemption)(?: \([^()]*\)| ([A-Z0-9]+))?'

[columns]
day = "Date"
text = "Transaction"
amount = [5, 6]

[direction]
column = 7
money_in = ["Deposit", "Dividend rebate"]
money_out = ["Withdrawal", "Management fee"]

[read]
day = "%d %b %Y"

[rows]
skip = ['^,,,\([A-Z]{3}\),']

[continued]
text = "Transaction"

[trades]
action = 7
arrived = ["Buy", "Portfolio investment"]
left = ["Sell", "Portfolio redemption"]
units = "Units"
price = "Value Per Unit"
commodity = "{8}"
cash = true
""",
  'sg.uob.card.history.toml': r"""
# UOB credit card history, saved from online banking as XLS. It covers several statements, newest
# first, and what came after the last one. Purchases are positive. The rows of each statement start
# with a line that has the balance of the statement before.
#
# The balance above the table is that of the newest statement on the day of the download, whichever
# days the file covers, so it isn't used.
id = "sg.uob.card.history"
bank = "UOB"
account = "Liabilities:UOB:Card"

[match]
header = [
  "Transaction Date", "Posting Date", "Description", "Foreign Currency Type",
  "Transaction Amount(Foreign)", "Local Currency Type", "Transaction Amount(Local)",
]
contains = 'Statement Date:,\d+ \w+ \d+ To '

[find]
account = 'Account Number:,(\d+)'
currency = 'Statement Balance:,-?[\d,.]+,([A-Z]{3})'

[columns]
day = "Posting Date"
purchased = "Transaction Date"
text = "Description"
amount = "Transaction Amount(Local)"
foreign_amount = "Transaction Amount(Foreign)"
foreign_currency = "Foreign Currency Type"

[read]
day = "%d %b %Y"
owed_is_positive = true

[rows]
opening_balance = '^,,Previous Balance,'
# A purchase without a posting day.
pending = ['^\d+ \w+ \d+,,']
""",
  'sg.uob.card.statement.toml': r"""
# UOB credit card statements, the PDFs. Purchases are positive. One can be about several cards, each
# with the balance of the statement before and a total.
id = "sg.uob.card.statement"
bank = "UOB"
account = "Liabilities:UOB:Card"
currency = "SGD"

[match]
header = ["Post", "Trans", "Description of Transaction", "Transaction Amount"]
contains = '^United Overseas Bank Limited'

[pdf]
# A page can have a line to cut along between the table and the small print.
end = '^(-+ ?End of Transaction Details|-{20}|Please note that you)'

[find]
# The name on the card follows the number.
account = '^(\d{4}-\d{4,6}-\d{4,5}(?:-\d{4})?)[ ,]'
balance_day = '^Statement Date,(\d+ \w+ \d+)$'

[columns]
day = "Post"
purchased = "Trans"
text = "Description of Transaction"
amount = "Transaction Amount"

[read]
day = "%d %b"
balance_day = "%d %b %Y"
minus = "CR"
owed_is_positive = true

[rows]
# The second line of the header has the currency.
skip = ['^Date,Date,,SGD$', '^,,SUB TOTAL,']
opening_balance = '^,,PREVIOUS BALANCE,'
closing_balance = '^,,TOTAL BALANCE FOR '

[continued]
text = "Description of Transaction"
""",
  'sg.uob.card.toml': r"""
# UOB credit card statements, saved from online banking. Purchases are positive. The first line of
# the table is the balance of the statement before.
id = "sg.uob.card"
bank = "UOB"
account = "Liabilities:UOB:Card"

[match]
header = [
  "Transaction Date", "Posting Date", "Description", "Foreign Currency Type",
  "Transaction Amount(Foreign)", "Local Currency Type", "Transaction Amount(Local)",
]
# Files about more than one statement have two days there.
contains = 'Statement Date:,\d+ \w+ \d+(,|$)'

[find]
account = 'Account Number:,(\d+)'
currency = '(?:Account Number:,\d+|Statement Balance:,-?[\d,.]+),([A-Z]{3})'
balance = 'Statement Balance:,(-?[\d,]*\d(\.\d+)?)'
# A row posted on this day can be on this statement or on the next one.
balance_day = 'Statement Date:,(\d+ \w+ \d+)'

[columns]
day = "Posting Date"
purchased = "Transaction Date"
text = "Description"
amount = "Transaction Amount(Local)"
foreign_amount = "Transaction Amount(Foreign)"
foreign_currency = "Foreign Currency Type"

[read]
day = "%d %b %Y"
owed_is_positive = true

[rows]
opening_balance = '^,,Previous Balance,'
""",
  'sg.uob.card.v2.toml': r"""
# UOB credit card statements in a shorter layout, without foreign amounts or the balance before.
# Purchases are positive.
#
# The names of the two day columns are the wrong way round in this layout. In every row seen, the
# day under "Transaction Date" is the later one, and only those days fit between two statements.
id = "sg.uob.card.v2"
bank = "UOB"
account = "Liabilities:UOB:Card"

[match]
header = ["Transaction Date", "Posting Date", "Description", "Transaction Amount(Local)"]

[find]
account = 'Account Number:,(\d+)'
currency = 'Account Number:,\d+,([A-Z]{3})'
balance = 'Statement Balance:,(-?[\d,]*\d(\.\d+)?)'
# A row posted on this day can be on this statement or on the next one.
balance_day = 'Statement Date:,(\d+ \w+ \d+)'

[columns]
day = "Transaction Date"
purchased = "Posting Date"
text = "Description"
amount = "Transaction Amount(Local)"

[read]
day = "%d %b %Y"
owed_is_positive = true
""",
  'sg.uob.card.v3.toml': r"""
# UOB credit card statements in a shorter layout that starts with the posting day, without foreign
# amounts or the balance before. Purchases are positive.
id = "sg.uob.card.v3"
bank = "UOB"
account = "Liabilities:UOB:Card"

[match]
header = ["Posting Date", "Trans Date", "Description", "Transaction Amount(Local)"]

[find]
account = 'Account Number:,(\d+)'
currency = 'Account Number:,\d+,([A-Z]{3})'
balance = 'Statement Balance:,(-?[\d,]*\d(\.\d+)?)'
# A row posted on this day can be on this statement or on the next one.
balance_day = 'Statement Date:,(\d+ \w+ \d+)'

[columns]
day = "Posting Date"
purchased = "Trans Date"
text = "Description"
amount = "Transaction Amount(Local)"

[read]
day = "%d %b %Y"
owed_is_positive = true
""",
  'sg.uob.loan.statement.toml': r"""
# UOB home loan statements, on paper. Every row has the balance after it, with DR behind it if that is
# owed. One file can have the statements of several months.
id = "sg.uob.loan.statement"
bank = "UOB"
account = "Liabilities:UOB:Loan"
currency = "SGD"

[match]
header = ["Date", "Description", "Debit", "Credit", "Outstanding Balance"]
contains = '^United ?Overseas ?Bank'

[pdf]
# Below the rows is a number, or what they come to on the last page of a month.
end = '^(\d{4,}$|TOTAL\b|Please note)'
# A mark on the paper can close the gap between two columns.
close_columns = true

[find]
# The name and the address are to the left of it.
account = '(?:^|,)ACCOUNT ?NO\.?[ ,:]*(\d+-\d+)(?:,|$)'

[columns]
day = "Date"
text = "Description"
money_out = "Debit"
money_in = "Credit"
balance = "Outstanding Balance"

[read]
day = "%d%b%y"
minus = "DR"
plus = "CR"

[rows]
# On every page.
opening_balance = '^[^,]*,BALANCE ?B/F,'
# When the loan is paid off with too much, the balance leaves that out at once. Two rows at the end then
# say that it was set aside and paid back.
not_in_balance = '^[^,]*,#? ?(Credit|CREDIT|CR|DR) ?(Advance|ADVANCE) ?(Payment|PAYMENT)'
""",
  'sg.uob.savings.statement.toml': r"""
# UOB current and savings account statements, the PDFs. Every row has the balance after it.
id = "sg.uob.savings.statement"
bank = "UOB"
account = "Assets:UOB"
currency = "SGD"

[match]
header = ["Date", "Description", "Withdrawals", "Deposits", "Balance"]
contains = '^United Overseas Bank Limited'

[pdf]
# A page can have a line to cut along between the table and the small print.
end = '^(-+ ?End of Transaction Details|-{20}|Please note that you)'

[find]
account = '^One Account,(\d{3}-\d{3}-\d{3}-\d)(?: |$)'
balance_day = '^Period: \d+ \w+ \d+ to (\d+ \w+ \d+)$'

[columns]
day = "Date"
text = "Description"
money_out = "Withdrawals"
money_in = "Deposits"
balance = "Balance"

[read]
day = "%d %b"
balance_day = "%d %b %Y"

[rows]
# The second line of the header has the currency.
skip = ['^,,SGD,SGD,SGD$']
opening_balance = '^\d+ \w+,BALANCE B/F,'
# With a number, because a text can have a line that is only "Total".
closing_balance = '^,Total,.*\d$'

[continued]
text = "Description"
""",
  'sg.uob.savings.toml': r"""
# UOB current and savings accounts, saved from online banking. Every row has the balance after it.
id = "sg.uob.savings"
bank = "UOB"
account = "Assets:UOB"

# Files from the end of 2026 on don't have the currency, only the name of the product. Add a product
# only if it can't be in another currency.
[currencies]
"One Account" = "SGD"

[match]
header = [
  "Transaction Date", "Transaction Description", "Withdrawal", "Deposit", "Available Balance",
]

[find]
account = 'Account Number:,(\d+)'
currency = '(?:Account Number:,\d+|Account Type:),([A-Z]{3}|One Account)'

[columns]
day = "Transaction Date"
text = "Transaction Description"
money_out = "Withdrawal"
money_in = "Deposit"
balance = "Available Balance"

[read]
day = "%d %b %Y"
""",
  'stripe.balance.toml': r"""
# Stripe's balance history, saved as CSV. One file has the rows of every currency. It has no balance.
#
# An amount that a customer paid has Stripe's fee taken off in "Net", so the fee is a row of its own.
id = "stripe.balance"
bank = "Stripe"
account = "Assets:Stripe"

[match]
header = [
  "id", "Type", "Source", "Amount", "Fee", "Net", "Currency", "Created (UTC)", "Available On (UTC)",
]

[columns]
day = "Created (UTC)"
text = "Type"
reference = "id"
amount = "Net"
currency = "Currency"

[fee]
column = "Fee"
# The fee of a fee is its tax, and one below zero was given back. Both stay part of their row.
unless = ['^[^,]*,(stripe_fee|stripe_fx_fee|tax_fee),', '^([^,]*,){4}-']

[own_money]
# What Stripe pays out to a bank, what comes back if that fails, and what is put in from there.
rows = ['^[^,]*,(payout|payout_cancel|payout_failure|topup|topup_reversal),']

[words]
adjustment = "Adjustment by Stripe"
charge = "Card payment"
payment = "Payment"
payment_failure_refund = "Payment that failed"
payment_refund = "Refund"
payout = "Payout to your bank"
payout_cancel = "Payout that was cancelled"
payout_failure = "Payout that failed"
refund = "Refund"
refund_failure = "Refund that failed"
stripe_fee = "Stripe fee"
stripe_fx_fee = "Stripe fee for changing money"
tax_fee = "Tax on Stripe fee"
topup = "Top-up from your bank"
topup_reversal = "Top-up that was taken back"

[read]
day = "%Y-%m-%d %t"
""",
  'us.morgan-stanley.releases.toml': r"""
# Morgan Stanley StockPlan Connect: shares that a company released to an employee, saved as CSV from
# the activity report. The price is what a share was worth that day. No money moves.
id = "us.morgan-stanley.releases"
bank = "Morgan Stanley"
account = "Assets:MorganStanley"
currency = "USD"
note = "This report writes “$” without saying whose dollars, and some downloads have been in another currency than US dollars. It was read as US dollars, so compare a price in it with the one that day on Morgan Stanley’s website. If they differ, undo this import."

[match]
header = [
  "Date", "Order Number", "Plan", "Type", "Order Status", "Price", "Quantity",
  "Net Share Proceeds", "Net Share Proceeds", "Tax Payment Method",
]

[columns]
day = "Date"
text = ["Type", "Plan"]
reference = "Order Number"

[read]
day = "%d-%b-%Y"

[expect]
"Order Status" = ["Completed"]

[trades]
action = "Type"
vested = ["Released Shares"]
units = "Quantity"
price = "Price"
commodity = "{Plan}"

# All shares are as they are since the split, also those from before it.
[since_split]
'^GSU' = "20 for 1 after 2022-07-15"
""",
  'us.morgan-stanley.releases.v2.toml': r"""
# Morgan Stanley StockPlan Connect: the "Releases Report", saved as CSV. It has the same releases as
# the "Releases Net Shares Report", which us.morgan-stanley.releases reads, but with a number for
# each. Read either or both: a release that is in both counts once, because its day and units are the
# same.
id = "us.morgan-stanley.releases.v2"
bank = "Morgan Stanley"
account = "Assets:MorganStanley"
currency = "USD"
note = "This report writes “$” without saying whose dollars, and some downloads have been in another currency than US dollars. It was read as US dollars, so compare a price in it with the one that day on Morgan Stanley’s website. If they differ, undo this import."

[match]
header = [
  "Vest Date", "Order Number", "Plan", "Type", "Status", "Price", "Quantity", "Net Cash Proceeds",
  "Net Share Proceeds", "Tax Payment Method",
]

[columns]
day = "Vest Date"
text = ["Type", "Plan"]
reference = "Order Number"

[read]
day = "%d-%b-%Y"

[expect]
"Status" = ["Complete"]
# No release has paid out cash so far, so it isn't clear what that would mean.
"Net Cash Proceeds" = ["$0.00", "0.00"]

[trades]
action = "Type"
vested = ["Release"]
units = "Net Share Proceeds"
price = "Price"
commodity = "{Plan}"

# All shares are as they are since the split, also those from before it.
[since_split]
'^GSU' = "20 for 1 after 2022-07-15"
""",
  'us.morgan-stanley.wires.toml': r"""
# Morgan Stanley StockPlan Connect: the "Withdrawal Wire Report", saved as CSV. It has the money of
# each sale on its way to the bank a day later, with the order number and the amount of the sale.
#
# A sale is read with its money, so these rows would count it twice.
id = "us.morgan-stanley.wires"
bank = "Morgan Stanley"
account = "Assets:MorganStanley"
currency = "USD"
not_needed = "This report only shows the money of sales being sent to your bank. The sales are in the Withdrawals Report, so import that one."

[match]
header = [
  "Date", "Order Number", "Symbol", "Type", "Order Status", "Price", "Quantity",
  "Net Cash Proceeds", "Net Share Proceeds", "Tax Payment Method",
]

[columns]
day = "Date"
text = ["Type", "Symbol"]
reference = "Order Number"
amount = "Net Cash Proceeds"

[read]
day = "%d-%b-%Y"

[expect]
"Type" = ["Wire"]
"Order Status" = ["Complete"]
""",
  'us.morgan-stanley.withdrawals.toml': r"""
# Morgan Stanley StockPlan Connect: shares that were sold, saved as CSV from the withdrawals report.
# The units are negative and "Net Amount" is the money they brought in. A "Dividend" row is a sale of
# shares that came from a dividend: its units are negative too, and the amount is units times price.
# No report says that those shares came.
#
# If the company split its shares, a note under the table says which rows are in units from before.
# It doesn't say how many new shares there are for an old one, so [new_units] does. The other reports
# give all shares as they are since the split, and say so in [since_split].
id = "us.morgan-stanley.withdrawals"
bank = "Morgan Stanley"
account = "Assets:MorganStanley"
currency = "USD"
note = "This report writes “$” without saying whose dollars, and some downloads have been in another currency than US dollars. It was read as US dollars, so compare a price in it with the one that day on Morgan Stanley’s website. If they differ, undo this import."

[match]
header = [
  "Execution Date", "Order Number", "Plan", "Type", "Order Status", "Price", "Quantity",
  "Net Amount", "Net Share Proceeds", "Tax Payment Method",
]

[columns]
day = "Execution Date"
text = ["Type", "Plan"]
reference = "Order Number"
amount = "Net Amount"

[read]
day = "%d-%b-%Y"
old_units_day = "%B %d,%Y"

[rows]
# The note is under every download. The day in it is the last one with units from before.
old_units = ['on or prior to (?:the )?(\w+ \d+,\d{4})', '^Please note .* split']

[expect]
"Order Status" = ["Complete"]

[trades]
action = "Type"
left = ["Sale"]
given_and_sold = ["Dividend"]
units = "Quantity"
price = "Price"
commodity = "{Plan}"

[new_units]
'Alphabet .*July 15,2022 stock split' = "20 for 1"
""",
  'wise.balance.toml': r"""
# Wise balance statement, saved as CSV. Each file is about one currency, and every row has the balance
# after it. Newer files have more columns after these, about investments.
id = "wise.balance"
bank = "Wise"
account = "Assets:Wise"

[match]
header = [
  "TransferWise ID", "Date", "Amount", "Currency", "Description", "Payment Reference",
  "Running Balance", "Exchange From", "Exchange To", "Exchange Rate", "Payer Name", "Payee Name",
  "Payee Account Number", "Merchant", "Card Last Four Digits", "Card Holder Full Name",
  "Attachment", "Note", "Total fees", "Exchange To Amount",
]
more_columns = true

[columns]
day = "Date"
text = ["Description", "Payment Reference", "Merchant", "Note"]
reference = "TransferWise ID"
amount = "Amount"
balance = "Running Balance"
currency = "Currency"
foreign_amount = "Exchange To Amount"
foreign_currency = "Exchange To"

[read]
day = "%d-%m-%Y"
""",
  'wise.balance.v2.toml': r"""
# Wise balance statement, saved as CSV, with the columns it has had since the end of 2026. Each file is
# about one currency, and every row has the balance after it. Accounts with investments have more
# columns after these.
#
# In the older layout, a fee had a row of its own. Here it's part of the amount of the row it is for.
id = "wise.balance.v2"
bank = "Wise"
account = "Assets:Wise"

[match]
header = [
  "TransferWise ID", "Date", "Date Time", "Amount", "Currency", "Description", "Payment Reference",
  "Running Balance", "Exchange From", "Exchange To", "Exchange Rate", "Payer Name", "Payee Name",
  "Payee Account Number", "Merchant", "Card Last Four Digits", "Card Holder Full Name",
  "Attachment", "Note", "Total fees", "Exchange To Amount", "Transaction Type",
  "Transaction Details Type",
]
more_columns = true

[columns]
day = "Date"
text = ["Description", "Payment Reference", "Merchant", "Note"]
reference = "TransferWise ID"
amount = "Amount"
balance = "Running Balance"
currency = "Currency"
foreign_amount = "Exchange To Amount"
foreign_currency = "Exchange To"

[fee]
column = "Total fees"
# A card refund names the fee of the purchase, which isn't paid back.
unless = [',CREDIT,CARD(,|$)']

[read]
day = "%d-%m-%Y"
""",
};
