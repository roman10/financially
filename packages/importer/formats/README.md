# Bank formats

Each file here explains how one bank lays out one kind of CSV, Excel or PDF file. With it, the app can turn that file into transactions. A format holds nothing personal: no names, no account numbers and no amounts.

You can add your bank without changing any code and without waiting for a new version.

## Add a bank

1. Download a file from your bank, as CSV. If it only has Excel files, XLS or XLSX, that works too. If your bank only has PDFs, see [PDF files](#pdf-files).
2. Make a folder for your own formats. Copy the example below into it, or the format here that looks most like your file. Give it a name that ends in `.toml`.
3. Give it a new `id`, and change the rest until it fits your file.
4. Try it with `fin formats --formats FOLDER FILE`. You see the first rows as they would be read. If something in the format is wrong, one sentence says which key and why. If a line of your file can't be read, you are told which line.
5. Import the file with `fin import --formats FOLDER FILE`. To leave out `--formats` from then on, set `FIN_FORMATS` to your folder.

If your format has the same `id` as a built-in one, yours is used in its place.

To share a format with everyone, send us the file with [the form on GitHub](https://github.com/roman10/financially/issues/new?template=bank-format.yml), along with a made-up CSV that has the same layout, also if your bank gives an Excel file. In the app, “Share this format” above a file that your own format read saves both, and shows you all that is in them. `fin sample FILE --to made-up.csv` makes only the second, from a CSV or Excel file: it replaces every name, number, amount and day, and keeps the names of the columns and words that any bank uses. Read it before you send it. For a PDF, send the text of its pages with everything made up. Never send a real one.

### With the help of an AI assistant

An assistant can write a format from such a sample. It never needs the file from the bank, so don't give it that, or a folder that has it.

1. Make a sample with `fin sample`, and read it.
2. Give the assistant the sample and this page, and say which bank it is from and what kind of account it is about.
3. Have it try the format on the sample with `fin formats --formats FOLDER made-up.csv`, until every line is understood and the rows add up.
4. Try the format on the real file yourself with the same command, and compare a few rows and the balance with what the bank says. A sample can't show everything: a word that only this bank uses is made up in it, so a pattern in `[find]` or `[rows]` can need the real one.

### Add it to this package

`dart run tool/add_format.dart my-bank.toml made-up.csv --id xx.my-bank.account`, in `packages/importer`, checks a format with its made-up file: that the app can't read the file yet, that the format does, and that it fits none of the files of the other formats. It then adds both, with what the test expects, and shows what it read. Compare that with the file, above all whether money in and out are the right way round. With `--check` it writes nothing. It only takes simple tables in CSV files. A format for anything else is added by hand.

The `id` starts with the country of the bank, if it is in one. A newer layout of the same file ends in `.v2`.

## Formats the app writes

If no format fits a CSV or Excel file, the app guesses what its columns are, and asks whether it reads the file right and which bank it is from. A person who says no can label the columns on a computer. Either way the app writes a format from the labels and keeps it. On a computer, those formats are files like the ones here, in a `formats` folder next to the ledger, and can be read and changed by hand. Their `id` starts with `own.`, which no built-in format uses, so one never quietly takes the place of a format that comes with the app. It is only tried on a file that none of those fits. A ledger keeps a copy of each that one of its files was read with, so that your other devices can read such files too. The one in the folder counts on your computer, if you change it. A phone has no such folder, and only keeps the copy in the ledger.

Only what a person can point at ends up in such a format: `[match] header` or `shape`, the columns, `[direction]` for a column of words such as `CR` and `DR`, how the days and numbers read, `owed_is_positive`, where the number of the account, the currency and the balance are above the table, which lines to skip, and whether a line without a day goes on with the row above it. Rows in which a cell says `Pending` are always left out. So are lines that say nothing but `Opening balance`, `Total` and the like, and the format then has a pattern for them with just those words. A file that needs `[pdf]`, `[trades]`, `[fee]` or `[expect]` still needs a format written by hand.

If a bank changes the columns of a file that a format read before, the app starts from that format instead. The person looks at the columns that are new, and what only the old format says stays: where the number of the account is, `[rows]`, `[fee]`, `[expect]` and `[continued]`. So the files go on in the same account. This isn't done for a PDF, or for a format with `[trades]`, `[[accounts]]` or `[split]`, or if a column is gone that the format needs to check rows.

## Example

This invented bank writes:

```csv
Example Bank account activity
Account:,000-11111-2
Balance on 31 Mar 2030:,"1,170.00"

Date,Details,Paid out,Paid in
28 Mar 2030,EXAMPLE CAFE,30.00,
,TABLE 4,,
01 Mar 2030,SALARY,,"1,200.00"
End of list,,,
```

And this format reads it:

```toml
id = "xx.example.account"
bank = "Example Bank"
account = "Assets:ExampleBank"
currency = "SGD"

[match]
header = ["Date", "Details", "Paid out", "Paid in"]

[find]
account = 'Account:,([\d -]+)'
balance = 'Balance on .*?:,(-?[\d.,]+)'
balance_day = 'Balance on (\d+ \w+ \d+):'

[columns]
day = "Date"
text = "Details"
money_out = "Paid out"
money_in = "Paid in"

[read]
day = "%d %b %Y"

[rows]
skip = ['^End of list']

[continued]
text = "Details"
```

The files are written in [TOML](https://toml.io). Two things in it matter here:

- Put patterns in single quotes, so that backslashes stay as they are.
- Keys that belong to a table, such as `[match]`, come below its name. Keys that belong to none, such as `id`, come first.

## Naming columns and writing patterns

A **column** is written as its name in the header, such as `"Paid in"`. Spaces and capitals don't matter. If the file has no header, or two columns have the same name, use the column's number instead. The first column is `1`.

A **pattern** is a regular expression. It is looked for in one line at a time, after the quotes have been removed. The line `"Account:","000-11111-2"` is seen as `Account:,000-11111-2`. `^` is the start of a line and `$` is its end. A repeat inside a repeat, such as `(.*,)*`, isn't allowed, because it can take for ever.

## Excel files

A format doesn't say whether the file is CSV, XLS or XLSX. The rows of the sheet are read as if they were in a CSV, so one format fits both. The number of a line is that of the row in the sheet.

- A number is written as the sheet shows its cents, such as `1234.50`, but with a minus sign if it's below zero and without commas between the digits. With `read.decimal_comma` it's `1234,50`.
- A day that the sheet stores as a day is written as `read.day` says. In patterns for lines, use that way too.
- Letters and signs of currencies that the sheet shows beside a number stay there, so `20.00 DR` is reported like any other amount that isn't understood.
- Only one sheet can have something in it. If more have, the file isn't read, and you are told which. The exception is a file with two sheets and a format that names the first in `match.sheet_above`. The rows of the first are then read as if they were above those of the second.
- A file that needs another file, or that has formulas without what they come to, isn't read.

## PDF files

A format is for PDFs if it has the table `[pdf]`. All other formats are for CSV and Excel files. A scan is read like any other PDF, with the same format, except on an iPhone and on a Mac older than macOS 13.3.

The words of a scan are read from its picture, so a letter can be taken for another one. In amounts and days, one that the reader isn’t sure of is shown as `�`. An amount is then never guessed: the row is reported and left out. Where only a digit can be, such as in the year of `31DEC30`, an `O` is a zero. If the days have a year, one that isn’t clear is worked out from the rows before and after it. If several days are possible between them, the likeliest one is used, and the person is asked to check it. If the names of the columns are right on one page, a few wrong letters in them on another page don't matter. The person is also told whether the amounts of a scan add up to the bank’s balances. So a format with balances is worth much more for scans.

Some banks draw a small picture for every letter in place of text. Such a page is read like any other if the app knows the pictures, and the format is no different. A picture that isn’t known is shown as `�`. A row that has one is reported and never guessed.

A PDF doesn't say where its rows and cells are, so they are worked out from where the words are on the page:

- A table starts below the line that has all the names in `match.header` and nothing else. If the names can take several lines, say how many at most in `pdf.header_lines`. You can also use the first and put the others in `rows.skip`. The table can start again on every page.
- If something else stands to the right of the table, set `pdf.beside`. What starts to the right of the last name is then outside the table.
- What is below the name of a column belongs to that column. What is below none belongs to the last column that starts to the left of it.
- A table ends above the first line that fits `pdf.end`, or below the one that fits `rows.closing_balance`. Every page with a table needs one of them, or you are told. If nothing is ever below the table, use `pdf.ends_with_page`.
- If the day and the amounts are beside the middle of a text of several lines, the lines above them belong to the row too. The app sees that by itself if there is clearly more room between two rows than between the lines of one, and the format needs nothing for it. It never does it if a row would get two days, or if the day is beside the middle of only some of the rows. Lines in which the format looks for something else, such as the opening balance, never become part of a row.
- Outside the tables, a line is cut where the room between two words is wider than about two spaces. A pattern sees a comma there. `Statement Date      31 MAR 2030` is seen as `Statement Date,31 MAR 2030`.

These also differ from other files:

- The patterns in `[find]` and `match.contains` are looked for in all lines outside the tables, also below them.
- One file can be about several accounts. The account of a table is the one that `find.account` finds in the nearest line above it, up to the table before. If it finds none there, it looks at the lines in the table that have no day. Without any, the table carries on the one before it, even in the middle of a row. It can't if the one before it has had its closing balance, if both start with an opening balance, or, with `[[accounts]]`, if it says another currency. Then its rows are left out, and you are told.
- If those accounts belong in different places in the ledger, such as savings and a loan, use `[[accounts]]` in place of `account`, and of `find.account` if each has its own number.
- If the file only says how much is in an account, use `[[balances]]` for that line.
- `find.currency` is looked for in the same lines as `find.account`, so each table can have its own currency. It is looked for in the names of the columns first, such as `Balance (SGD)`.
- If `find.account` finds the account again on the next page, the table there can start with an opening balance of its own. It has to be what the account held after the rows so far.
- All of the file has to be one statement. If `find.balance_day` finds two different days, the file isn't read.
- Days in the rows of a statement often have no year. Then leave it out of `read.day`, and give a day that has one with `find.balance_day` and `read.balance_day`. Each row gets the year that brings it closest to that day, so in a statement of January a row from December is from the year before.

This is what a format for a card has that one for a CSV file doesn't:

```toml
[pdf]
end = '^(End of list|Page \d+)'

[find]
account = '^Card ([\d-]+)$'
balance_day = '^Statement Date,(\d+ \w+ \d+)$'

[read]
day = "%d %b"
balance_day = "%d %b %Y"
minus = "CR"

[rows]
opening_balance = '^,Previous balance,'
closing_balance = '^,Total,.*\d$'
```

## Every key

### At the top

| Key | Needed | What it is |
| --- | --- | --- |
| `id` | yes | A name for this format that no other format has, such as `sg.uob.card`. |
| `bank` | yes | The name of the bank. Write it the same way in every format of one bank, because it is part of what identifies an account. |
| `account` | yes, or `[[accounts]]` | Where these accounts belong in the ledger. It starts with `Assets` or `Liabilities`, such as `Liabilities:UOB:Card`. The app adds the last four characters of the account number. |
| `currency` | one of these | The currency, such as `"SGD"`, if every file of this kind is in the same one. |
| `currency_in_name` | one of these | A list of currencies to look for in the name of the file, if nothing inside it says which one it is in. Put the most likely one first: a file without any is not read, and the person is told what to call it if it's in that one. |
| `note` | no | One or two sentences that everyone who imports such a file is told, about something they have to check, such as what the file doesn't say. It is shown with the things to look at. |
| `not_needed` | no | Use this if everything in these files also comes in another file. Write a sentence that says which one that is. The rows are left out, so that they don't count twice, and the person is told this sentence. The format still has to explain them, so that a line with something new in it is reported. |

The currency has to come from exactly one place: `currency`, `currency_in_name`, `find.currency`, `columns.currency` or `continued.currency`.

### `[currencies]`: other names for currencies

Use this if the bank writes something other than the three letters. Each key is what the file says, and its value is the currency:

```toml
[currencies]
"US Dollar" = "USD"
```

Without this, the three letters can also be small in the file, as in `usd`.

### `[words]`: plain words for codes

Use this if the bank writes a code where others say what a row is about. Each key is all that a cell in `columns.text` says, and its value is what a person sees instead. Anything else stays as the bank wrote it:

```toml
[words]
stripe_fee = "Stripe fee"
```

### `[match]`: which files this format is for

A file is read only if exactly one format fits it.

| Key | Needed | What it is |
| --- | --- | --- |
| `header` | this or `shape` | The names of all the columns, in order. Use a list for one that can have several names, such as `["Amount (SGD)", "Amount (USD)"]`. Other tables can then use any of them. In a PDF, `""` in that list means that the column can be missing. A PDF that only has the tables of `[holdings]` needs neither this nor `shape`, but `contains`. |
| `more_columns` | no | `true` if the file can have more columns after these. They are ignored. |
| `sheet_above` | no | The name of the first of two sheets in an Excel file, such as `"Account Summary"`. Its rows are read above the header, so that `[find]` finds what they say. Without it or `sheet`, a file with rows in two sheets isn't read. |
| `sheet` | no | The name of the sheet with the table, if an Excel file has several with rows. `match.contains` and the patterns in `[find]` also look at the others, and nothing else in them is read. If `find.account` finds more than one number in them, the file isn't read. |
| `contains` | no | A pattern that must fit a line above the header. Use it when two kinds of file have the same header. |
| `shape` | this or `header` | For a file without a header: a list with a pattern for each column. Each pattern has to fit the whole cell. |

### `[pdf]`: that the files are PDFs

| Key | Needed | What it is |
| --- | --- | --- |
| `end` | this or the next | A pattern for the first line below the table on a page, such as a line of dashes or the start of the small print. |
| `ends_with_page` | this or `end` | `true` if nothing is below the table on its page. Whatever is there anyway is read as a row. |
| `header_lines` | no | How many lines the names of the columns take at most, if more than one. Each name in `match.header` is then what is written in its column, from top to bottom, such as `"Ordinary Account ($)"`. |
| `centred` | no | `true` if a text of several lines is beside the middle of its row, so that a part of it is above the line with the amount. Lines that overlap are then one row. Only needed if there isn’t clearly more room between two rows. |
| `close_columns` | no | `true` if there can be as little room between two columns as between two words, so that `Trade Date Amount` can be two names. The words of a line are then put together in the way that gives the names in the header, and each cell goes to the column whose name it is below. |
| `page` | no | A pattern for a line outside the tables that says which page it is on, with round brackets around that number and around how many pages there are, such as `'Page (\d+) of (\d+)$'`. You are told if a page is missing. |
| `not_read` | no | A list of patterns for lines outside the tables about something the app can't read yet, such as the total of fixed deposits. You are told once for each file what they say. Without it, those that have a day and a number are reported as rows that should have been in a table. |
| `skip` | no | A list of patterns for such lines that need no report, because a table says the same. |
| `beside` | no | `true` if something else can stand to the right of the table, such as a box with a summary. |

It can't be used with `match.shape`, `match.more_columns`, `match.sheet_above`, `match.sheet` or `read.separator`, and with `find.balance` only if there is a `find.opening_balance` too.

### `[[accounts]]`: several kinds of account in one PDF

Use this if one PDF has tables about accounts that belong in different places in the ledger. Write it once for each kind. The nearest line above a table that fits one of them says what the table is about.

```toml
[[accounts]]
above = '^Everyday Account,([\d-]+)$'
account = "Assets:ExampleBank"

[[accounts]]
above = '^Home Loan,([\d-]+)$'
account = "Liabilities:ExampleBank:Loan"
```

| Key | Needed | What it is |
| --- | --- | --- |
| `above` | this or `column` | A pattern for the line above the table, with round brackets around the number of the account. Leave out the brackets if other files of the bank don't have the number, because an account has to look the same in all of them. |
| `column` | this or `above` | The column with what each row changes in this account, if one table is about several. A row can then move money from one of them to another. Such a file has no `columns.amount`, and both balances have to be on lines in the table. |
| `worth` | no | A pattern for a line outside the tables that says what all of the account was worth, with round brackets around that before the rows, and around that after them. If several lines fit, they are added up. What isn't in the investments of `[holdings]` is the account's money, and the rows are checked with that. |
| `sums` | no | For rows without an amount. See below. |
| `account` | yes | Where accounts of this kind belong in the ledger. |

If all of them share one number, find it with `find.account` and leave the brackets out of `above`. The name of the kind then goes before it, so that `Assets:CPF:Special` has the number `SpecialS0000000X`.

A bank can leave the amounts out of the rows, with only a `-` there. If there is a `worth`, the app then looks for them elsewhere in the file:

- What a trade came to is its units times its price. If `holdings.arrived` or `left` says what all trades in that investment came to, any cent that rounding made goes to the largest of them.
- What the investments paid into the account is in `holdings.income`.
- For any other kind of row, such as a fee, `sums` has a pattern for the line outside the tables that says what they come to, with round brackets around that. It is only used if there is one such row, because nothing says how to divide it. Its key is what `direction.column` says in that row, and has to be in `direction.money_in` or `direction.money_out`:

```toml
[[accounts]]
above = '^Example Fund$'
worth = '^Example Fund,([$\d,.]+),.*,([$\d,.]+)$'
account = "Assets:ExampleBank:Fund"

[accounts.sums]
"Fee" = '^Example Fund,.*,(-?[$\d,.]+),[$\d,.]+$'
```

The amounts only count if all rows then lead exactly from the money before them to the money after them, and you are told that they were worked out. If they don't, or if one can't be found, every row without an amount is reported as before.

### `[[balances]]`: accounts with only a balance

Use this if a line of a PDF says how much is in an account, but no table that the app can read has its rows, such as for a fixed deposit. It needs `find.balance_day`. Write it once for each kind of line. Every line outside the tables that fits is about an account of its own.

```toml
[[balances]]
line = '^Fixed Deposit,([\d-]+),([A-Z]{3}),([\d,.]+)$'
account = "Assets:ExampleBank:Deposit"
```

If the file does have a table with the rows of that account, the line is only used if the table has no closing balance.

A statement can say what is still owed for a loan, but not what came of each payment. Then use `loan`:

```toml
[[balances]]
line = '^Home Loan,([\d-]+),([\d,.]+)$'
currency = "SGD"
account = "Liabilities:ExampleBank:Loan"
loan = true
total = '^Total loans,([\d,.]+)$'
```

| Key | Needed | What it is |
| --- | --- | --- |
| `line` | yes | A pattern for the line, with round brackets around the number of the account, around the currency, and around the balance, in that order. |
| `currency` | no | The currency, if the line doesn't say it. The pattern then has no brackets for it. |
| `account` | yes | Where these accounts belong in the ledger. |
| `loan` | no | `true` if the line says what is owed for a loan, as a number above zero. It is below zero in the ledger, and it counts from the end of that day. If more is owed on a later statement than the payments in the ledger lead to, the ledger adds the difference as interest, as long as that is not more than 12% a year. |
| `total` | no | A pattern for the line with the total of all these accounts, with round brackets around it. You are told if the lines add up to something else, because the file then has an account that wasn't read. It needs `currency`. |

### `[split]`: one column with several facts

Use this if a PDF or a file without a header has more than one fact in a column, such as `EXAMPLE CAFE 28/03/2030`. The pieces become columns after the last one: if the file has 3 columns, the first piece is column 4. If the pattern doesn't fit a cell, its pieces are empty.

| Key | Needed | What it is |
| --- | --- | --- |
| `column` | yes | The column to cut. |
| `pattern` | yes | A pattern that has to fit the whole cell, with round brackets around each piece to keep, such as `'(.+) (\d\d/\d\d/\d{4})'`. |

### `[find]`: facts written above the header

Each is a pattern with round brackets around the part to keep. The first line it fits is used.

The part to keep has to be all of what is left of its cell, unless the pattern says what comes after it. So `Balance:,([\d,.]+)` finds nothing in `Balance:,80.00 DR`, instead of taking 80.00 for money you have. If the account or currency isn't found, the file isn't read. If the balance isn't found, you are told.

These lines are looked for below the header too. If one there names another account or currency, the file isn't read, because it holds more than one account.

| Key | Needed | What it is |
| --- | --- | --- |
| `account` | no | The account number. |
| `currency` | no | The currency, as three capital letters. |
| `opening_balance` | no | The balance before the first row, if the file is about one account. It needs `balance`, and with both a file whose rows don't add up is always noticed. |
| `balance` | no | The bank's balance. It is used to check the rows. If it is on a line in the table, use `rows.closing_balance` instead. |
| `balance_day` | no | The day of that balance. Leave it out unless the file says it. On many accounts the balance is from the day of the download, which can be weeks after the newest row. Without a day, the balance still helps: once three files or more agree on what the account held before its first row, the app uses that. |

### `[columns]`: where each fact is in a row

| Key | Needed | What it is |
| --- | --- | --- |
| `day` | yes | The day the bank counts the row from. If the file has both a purchase date and a posting date, this is the posting date. |
| `purchased` | no | The day of the purchase, if the file has that as well. |
| `text` | yes | A column, or a list of columns, that describe the row. |
| `reference` | no | The bank's own reference for the row. |
| `amount` | this or the next two | The amount, if money in and money out share a column. It can be a list of columns if only one of them is ever filled in. |
| `money_in`, `money_out` | these or `amount` | The two amounts, if they have a column each. |
| `balance` | no | The balance after the row. It is used to check every row. |
| `foreign_amount`, `foreign_currency` | no | The amount in the currency of the purchase, and that currency. |
| `account` | no | The account number, if it is in every row. |
| `currency` | no | The currency, if it is in every row. |

A cell that is empty or holds `-` or `N/A` counts as empty.

An amount can be written as `1234.5`, `1,234.50`, `-3`, `- 3`, `+3`, `$12.00` or `-$12.00`. With `read.decimal_comma` it is `1.234,50`. It can have the letters of the account's currency before or behind it, such as `SGD 20.00`, `-SGD 20.00` or `20.00 SGD`. Other ways have to be said in `[read]`, or their lines are reported: brackets such as `(20.00)`, letters or a sign after the number such as `20.00 DR` or `20.00-`, other currency signs, and spaces between the digits.

### `[direction]`: a column that says which way money went

Use this if `columns.amount` is always positive, and another column has a word such as `DR` or `CR`. A row with anything else there is reported.

| Key | Needed | What it is |
| --- | --- | --- |
| `column` | yes | The column that says it. |
| `money_in` | yes | What it says when money came in, such as `["CR"]`. |
| `money_out` | yes | What it says when money went out, such as `["DR"]`. |

### `[read]`: how values are written

| Key | Needed | What it is |
| --- | --- | --- |
| `day` | yes | How days are written. `%d` is the day, `%m` the month as a number, `%b` a short month such as `Jan`, `%B` a full month such as `January`, `%Y` a year such as `2030`, and `%y` a year such as `30`. `%t` is a time beside the day, such as `14:05`, `2:05 PM` or `14:05:09Z`, as in `"%Y-%m-%d %t"`. It is left out: the day is the one that the bank wrote, also if that is of another time zone. The year can only be missing if `balance_day` has one. |
| `balance_day` | no | How the day that `find.balance_day` finds is written, if that isn't the same as `day`. |
| `old_units_day` | no | How the day that a pattern in `rows.old_units` finds is written, if that isn't the same as `day`. |
| `separator` | no | The character between cells. It is `,` if you leave this out. |
| `decimal_comma` | no | `true` if numbers are written like `1.234,50`. |
| `minus` | no | What the bank writes after a number instead of a minus sign before it. With `"CR"`, `20.00 CR` is read as `-20.00`. With `"()"`, a number in brackets such as `(20.00)` is. With `"-"`, `20.00-` is. |
| `plus` | no | What the bank writes after a number that isn't below zero, if it writes something after both. With `"CR"` here and `"DR"` for `minus`, `20.00 CR` is read as `20.00`, and `20.00 DR` as `-20.00`. |
| `symbol` | no | What the bank writes for the currency before or behind a number, such as `"£"` or `"S$"`. It can be missing in a cell. The letters of the account's currency and `$` before a number are understood without it. |
| `thousands` | no | What separates thousands, if that isn't the comma, or the point with `decimal_comma`. It is `" "` for `1 234.50`, and `"'"` for `1'234.50`. |
| `owed_is_positive` | no | `true` for a card where a purchase is positive and a payment is negative. |
| `ends_on_balance_day` | no | `true` if no row is later than the day from `find.balance_day`. A day without a year then gets the last year that doesn't bring it after that one, also if the statement is about a whole year. |

### `[rows]`: lines that aren't transactions

Every line below the header has to be understood, or it is reported. Blank lines and repeated headers are skipped without a rule. Runs of spaces are made single before these patterns are used. A pattern that fits an empty line isn't allowed, because it fits every line.

| Key | Needed | What it is |
| --- | --- | --- |
| `skip` | no | A list of patterns. A line that fits one of them is left out. Make them as narrow as you can. You are told about lines that are left out but have a day and an amount. |
| `pending` | no | A list of patterns for rows that the bank hasn't posted yet. They can still change, so they are left out, and you are told. |
| `old_units` | no | A list of patterns for a line in which the bank says that some rows are in units from before a share split. If `[new_units]` doesn't know that split, you are told that what the account shows is wrong until you add the split yourself. If the line names the last day with such units, put round brackets around it. You are then told only if a row is from that day or before. A bank can write the same line under every download. |
| `opening_balance` | no | A pattern for the line that gives the balance before the rows that follow it, even if the newest of them comes first. It has no brackets, because the balance is taken from the `balance` column, or from the `amount` column if there is no such column. A file about several statements can have one for each, if it has no `find.balance` and no `closing_balance`. |
| `closing_balance` | no | A pattern for the line that gives the balance after all rows of the account. It works like `opening_balance`. Its day is the one from `find.balance_day`. With both balances, a statement whose rows don't add up is always noticed. If the two lines look the same, give both the same pattern. The first is then the opening balance, and the next the closing one. |
| `days_overlap` | no | `true` if the last rows of one statement can have later days than the first rows of the next. That happens where a row has the day of a purchase, and the bank posts it days later. The balances then still check the rows of each statement, but the ledger only gets what the account held a week before the day of the closing balance, and only if the rows add up. It needs that balance and `find.balance_day`. |
| `balance_optional` | no | `true` if a row can have nothing in the `balance` column, such as where the bank only gives the balance at the end of each day. Without it, such a row is reported. |
| `not_in_balance` | no | A pattern for two rows, one each way, about an amount that was paid too much and paid back. Use it if the bank left that amount out of the balance of an earlier row. The row that takes it out of the account is then read, and the other one is left out, so that it counts once. This only happens if an earlier balance is off by exactly that amount. |

### `[fee]`: a fee that is part of the amount

Use this if the bank adds its fee to the amount of a row and also gives the fee in a column. The row is then read as two: the amount without the fee, and the fee. In a row with `-10.10` and a fee of `0.10`, they are `-10.00` and `-0.10`. When money came in, a row with `49.50` and a fee of `0.50` is read as `50.00` and `-0.50`. The fee in the column is never below zero.

| Key | Needed | What it is |
| --- | --- | --- |
| `column` | yes | The column that has the fee. |
| `unless` | no | A list of patterns, like those in `[rows]`, for lines that name a fee that isn't in their amount. |

### `[foreign]`: another currency in the text

Use this if the text of a row names what its money was in another currency, and no column does. Two rows of a bank that name each other's amount, such as when money is changed, are then taken for one transfer.

| Key | Needed | What it is |
| --- | --- | --- |
| `pattern` | yes | A pattern for the text of a row, with round brackets around the three letters of the currency, and then around the amount. Rows it doesn't fit stay as they are. It can't be used with `columns.foreign_amount`. |

### `[own_money]`: money that stays with the same owner

Use this if the bank says of a row that the money went to another account of the same person or business, or came from one. A payment service does that for what it pays out to a bank. Such a row is neither income nor spending, and nobody is asked about it. If the files of the other bank are there too, the two rows are taken for one transfer. A payout that failed belongs here as well, so that it cancels the payout.

Only use it for rows that can't be anything else. A transfer that may be to somebody else isn't one.

| Key | Needed | What it is |
| --- | --- | --- |
| `rows` | yes | A list of patterns, like those in `[rows]`, for the lines with such rows. |

### `[expect]`: values that must be there

Each key is a column, and its value is a list of what that column may hold. A row with anything else is reported instead of read. Use it for things like a status, where only `"Completed"` is safe to import:

```toml
[expect]
"Order Status" = ["Completed"]
```

### `[continued]`: rows that take more than one line

With this table, a line without a day carries on the row above it.

| Key | Needed | What it is |
| --- | --- | --- |
| `text` | yes | The columns that have more of the row's text. |
| `amount` | no | `true` if the amount and the balance can be on such a line, because the bank puts them on the last line of a row. The first line that has any counts. |
| `account` | no | The column that has the account number. |
| `currency` | no | The column that has the currency of the amount. |
| `price_currency` | no | The column that has the currency of the price. |

### `[trades]`: investments

With this table, every row is units of an investment that arrived in the account or left it. `columns.amount` is then the money that was paid or received. Leave it out if no money moves.

| Key | Needed | What it is |
| --- | --- | --- |
| `action` | yes | The column that says what happened. |
| `arrived` | this, `vested` or `left` | What that column says when units came in, such as `["Buy"]`. |
| `vested` | this, `arrived` or `left` | What it says when an employer gave units to the person, such as `["Release"]`. What they were worth is then their income. |
| `left` | this, `arrived` or `vested` | What it says when units went out, such as `["Sell"]`. |
| `given_and_sold` | no | What it says when units came as a dividend and were sold on the same day, if no other row says that they came in. Each such row is read as two: the units coming in, and the sale. |
| `moved` | no | What it says when units came or went without money, such as in a rights issue. These rows are left out, and you are told how many there are and what they are about. You aren't told about those that cancel out on the same day, such as a move to another part of the account. With `signed`, money in such a row is read as a row about that money. |
| `units` | yes | The column that has the number of units. |
| `price` | no | The column that has the price of one unit. It can be in per cent, as that of a bond, or in pence. The amount shows which it is. |
| `commodity` | yes | How to name the investment in the ledger. Put columns in braces, such as `"SGX-{Code}"`. If the name starts with a digit, such as the CUSIP of a bond, the name of the bank is put in front of it. |
| `name` | no | The column that has the name of the investment, if a person wouldn't know it by the `commodity`. |
| `cash` | no | `true` if the account also has the money that investments are bought with. What is paid for them is then taken from it. Rows with something else in the `action` column are about that money alone, and `[direction]` says which way it went. Without `[direction]` or `signed`, such rows are reported.<br><br>If another file has that money too and names the `columns.reference` of a trade in its text, the app puts the two together, so that it counts once. The reference needs at least six digits for that. |
| `signed` | no | `true` if the sign of the amount says which way the money went in rows that aren't trades. It needs `cash`, and is used in place of `[direction]`. A row with units and an action that the format doesn't name is reported. |
| `place` | with `[places]` | The column that says where the units are held, if that can be another account than the one that the file is about. |

### `[places]`: where the units are

A broker can buy for accounts that others keep, such as one at a central depository. Each key is what the column in `trades.place` says, and its value is the ledger account for it, without a number:

```toml
[places]
CDP = "Assets:CDP"
SRS = "Assets:OCBC:SRS"
```

A household can have several such accounts. The units go to the one that paid for most of these trades, by its bank rows with exactly their money. If that doesn't tell, they go to the one with the same owners as the broker's account. Until it is clear, and for a value that isn't a key here, they are in the account that the file is about.

### `[new_units]`: share splits

The ledger has every trade in the units of its day, and a split as an entry of its own. Use this if a line under the table tells of the split. Each key is a pattern for the line that `rows.old_units` finds, and its value is how many units there are now for how many before. It should fit only that split, so put the company and the day in it:

```toml
[new_units]
'Example Company .*March 10,2030' = "20 for 1"
```

The split is then added on the day after the one in that line, if a row is from before it. `rows.old_units` needs round brackets around the day, because the split isn't added without it.

### `[since_split]`: units that are already new

Use this if a bank gives all trades as they are since a share split, also those from before it, and no line says so. Each key is a pattern for the code of the investment as `trades.commodity` gives it, and its value has the last day before the split:

```toml
[since_split]
'^EXAMPLE' = "20 for 1 after 2030-03-10"
```

Rows until that day are then put back in the units of their day. Files of the same account can differ in this.

### `[holdings]`: what an account holds

Use this if a PDF has tables with the investments in each account. It needs `find.balance_day`. The tables are found and end like the others, and each is in the currency that `find.currency` finds for it. What the units were worth at the end becomes a price of the investment on the day of the balance, and you are told if an account doesn't have the units that they say.

If the file has rows as well, they are about the account's money. If their balances are what all of it is worth, use `accounts.worth`. You are then also told if the trades differ from what the tables say was paid or received for an investment. If the file has no rows, leave out `match.header` and every table that is about rows.

| Key | Needed | What it is |
| --- | --- | --- |
| `header` | yes | The names of the columns, in order. Use a list for one that can have several names, such as `["Bought", "Investment"]`. The first can be `""` if it has none. Any other can be missing if `""` is in its list. |
| `header_lines` | no | How many lines these names take at most, if more than one. It works like `pdf.header_lines`. |
| `name` | yes | The column with the name of the investment. It can go on on the next lines. With `pdf.centred`, lines that are less than a line apart are one row. |
| `commodity` | yes, unless there is `code` | A pattern that finds in that name what `[trades]` calls the investment, with round brackets around it. The rest of the name is what a person sees. |
| `code` | no | The column that has what `[trades]` calls the investment, if it isn't in the name. `commodity` is then only needed if that is a part of what is in this column. Not with `own_code`. |
| `marks` | no | A pattern for what can stand before a name and isn't a part of it, such as the number of a footnote. |
| `opening` | with `accounts.worth` | What the units were worth before the rows. |
| `closing` | yes | What they were worth after them, or on the day of `find.balance_day`. Use a list if that can be empty. The first of these columns with something in it then counts, such as `["Market Value", "Cost"]`. If it says `N/A` or `-`, the bank doesn't know, and the investment gets no price. |
| `arrived`, `left` | no | What was paid for units in the rows, and what was received for them. Only with `accounts.worth`. |
| `units` | yes | How many units there are after the rows. |
| `skip` | no | A list of patterns for names that aren't investments, such as `'^Total$'`. What is on the lines between a sum and the next investment is a heading, and no part of a name. |
| `total` | no | A pattern for lines outside the tables that say what some of the investments are worth together, with round brackets around the amount. If all these lines together differ from the tables, you are told. It can't be used with `accounts.worth`. |
| `cost` | no | The column with what was paid for all units that are there, with every fee. If it is more than what the ledger knows of, something is missing. The app then adds units that no trade brought, such as those of a rights issue, and finds the rows that paid for them. |
| `total_cost` | no | Like `total`, for what is in the `cost` column. |
| `own_code` | no | A pattern like `commodity`, for investments that only have a name of the bank's own. It is tried if `commodity` doesn't fit. The app finds out from the trades which investment that is: from the text of a row that paid for one, or because only one of them cost as much. |
| `lines` | no | How many lines each investment has, if more than one, with its name on the first. The names of the columns then take as many. A line without units is a heading or a sum, and isn't read. Not with `accounts.worth`. |
| `closing_line` | with `lines` | On which of these lines `closing` is, such as `2`. All other numbers are on the first. |
| `income`, `income_rows` | no | For rows without an amount: the column with what each investment paid into the account, and a list of what `direction.column` says in the rows with those payments. The rows get them in the order of the table, because nothing says which is which. Only with `accounts.worth`. |
| `sum` | no | A pattern for the name of the line with the sum of all investments, such as `'^Total$'`. An investment that is gone has no line, but what it still paid is in that sum. It needs `income`. |

## Changing a built-in format

The files here are copied into the app's code, so run this in `packages/importer` after changing one:

```sh
dart run tool/embed_formats.dart
dart test
```

Run it too after changing the code that reads files, here or in `packages/pdf_text`. The app then sees that it reads files in another way than before, and reads those it holds once more.

Each format has a made-up CSV with the same name in `test/fixtures`. Add one for a new format, with every oddity you know of, and add what it should be read as to `test/formats_test.dart`. For a PDF, draw one in `test/pdf_test.dart` or a test like it. For an Excel file with several sheets, `test/xlsx_test.dart` and `test/saxo_test.dart` write some.
