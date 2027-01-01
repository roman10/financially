/// Files of invented banks in the ways that banks all over the world write theirs. No format fits them.
library;

/// Those that the app reads by itself. `rows` is how many it should find, `sum` what they come to for the
/// person, and `last` what the last of them says.
const otherLayouts = <String, ({String csv, int rows, String sum, String last})>{
  // A time beside two days, and a fee that is nothing.
  'time-product': (
    csv: '''
Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance
CARD_PAYMENT,Current,2030-03-01 09:12:44,2030-03-02 10:00:01,Kite Cafe,-4.50,0.00,EUR,COMPLETED,95.50
TOPUP,Current,2030-03-03 08:00:00,2030-03-03 08:00:09,Top-up,50.00,0.00,EUR,COMPLETED,145.50
CARD_PAYMENT,Current,2030-03-14 21:00:00,2030-03-15 07:00:00,Owl Books,-20.00,0.00,EUR,COMPLETED,125.50
''',
    rows: 3,
    sum: '25.50',
    last: 'Owl Books',
  ),
  // Days as computers write them.
  'time-iso': (
    csv: '''
Transaction ID,Date,Time,Type,Name,Amount,Currency
tx_1,2030-03-01T09:12:44Z,09:12:44,Card,Kite Cafe,-4.50,GBP
tx_2,2030-03-14T09:12:44Z,09:12:44,Card,Owl Books,-20.00,GBP
tx_3,2030-03-15T09:12:44Z,09:12:44,Transfer,Salary,900.00,GBP
''',
    rows: 3,
    sum: '875.50',
    last: 'Salary',
  ),
  // A time with AM and PM.
  'time-ampm': (
    csv: '''
Date,Merchant,Amount (USD)
03/14/2030 9:12 AM,Kite Cafe,-4.50
03/15/2030 11:12 PM,Owl Books,-20.00
03/16/2030 1:00 PM,Pay,30.00
''',
    rows: 3,
    sum: '5.50',
    last: 'Pay',
  ),
  // Days without anything between their digits, and words for in and out.
  'packed-nl': (
    csv: '''
Datum;Naam / Omschrijving;Rekening;Tegenrekening;Code;Af Bij;Bedrag (EUR);Mutatiesoort;Mededelingen
20300301;Kite Cafe;NL00EXAM0123456789;;BA;Af;4,50;Betaalautomaat;Pas 001
20300314;Owl Books;NL00EXAM0123456789;;BA;Af;20,00;Betaalautomaat;Pas 001
20300325;Werkgever;NL00EXAM0123456789;NL00EXAM0000000001;OV;Bij;2100,00;Overschrijving;Salaris
''',
    rows: 3,
    sum: '2075.50',
    last: 'Werkgever',
  ),
  // A comma for the point.
  'german': (
    csv: '''
Buchungstag;Valutadatum;Buchungstext;Verwendungszweck;Beguenstigter;Betrag;Waehrung
01.03.2030;01.03.2030;KARTENZAHLUNG;Danke;Kite Cafe;-4,50;EUR
14.03.2030;15.03.2030;KARTENZAHLUNG;Danke;Owl Books;-1.020,00;EUR
25.03.2030;25.03.2030;GEHALT;Lohn;Eule GmbH;2.100,00;EUR
''',
    rows: 3,
    sum: '1075.50',
    last: 'Eule GmbH',
  ),
  // Money in and out in German.
  'soll-haben': (
    csv: '''
Buchungstag;Text;Soll;Haben;Währung
01.03.2030;Kite Cafe;4,50;;EUR
14.03.2030;Owl Books;20,00;;EUR
25.03.2030;Lohn;;2.100,00;EUR
''',
    rows: 3,
    sum: '2075.50',
    last: 'Lohn',
  ),
  // Letters with accents in the names.
  'french': (
    csv: '''
Date;Libellé;Débit euros;Crédit euros
01/03/2030;KITE CAFE;4,50;
14/03/2030;OWL BOOKS;20,00;
25/03/2030;SALAIRE;;2100,00
''',
    rows: 3,
    sum: '2075.50',
    last: 'SALAIRE',
  ),
  // Money in and out in Spanish.
  'spanish': (
    csv: '''
Fecha;Concepto;Cargo;Abono;Saldo
01/03/2030;KITE CAFE;4,50;;95,50
14/03/2030;OWL BOOKS;20,00;;75,50
25/03/2030;NOMINA;;2100,00;2175,50
''',
    rows: 3,
    sum: '2075.50',
    last: 'NOMINA',
  ),
  // A column called Details that has no details.
  'us-details': (
    csv: '''
Details,Posting Date,Description,Amount,Type,Balance,Check or Slip #
DEBIT,03/14/2030,"KITE CAFE",-4.50,DEBIT_CARD,95.50,,
DEBIT,03/13/2030,"OWL BOOKS",-20.00,DEBIT_CARD,100.00,,
CREDIT,03/12/2030,"PAYROLL",120.00,ACH_CREDIT,120.00,,
''',
    rows: 3,
    sum: '95.50',
    last: 'KITE CAFE',
  ),
  // Two days, and a category as long as the text.
  'us-two-dates': (
    csv: '''
Transaction Date,Posted Date,Card No.,Description,Category,Debit,Credit
2030-03-01,2030-03-02,4444,KITE CAFE,Dining,4.50,
2030-03-14,2030-03-15,4444,OWL BOOKS,Merchandise,20.00,
2030-03-20,2030-03-20,4444,ONLINE PYMT,Payment/Credit,,100.00
''',
    rows: 3,
    sum: '75.50',
    last: 'ONLINE PYMT',
  ),
  // A summary above the table with a header of its own.
  'us-summary': (
    csv: '''
Description,,Summary Amt.
Beginning balance as of 03/01/2030,,"1,000.00"
Total credits,,"100.00"
Total debits,,"-24.50"
Ending balance as of 03/31/2030,,"1,075.50"

Date,Description,Amount,Running Bal.
03/01/2030,Beginning balance as of 03/01/2030,,"1,000.00"
03/14/2030,"KITE CAFE","-4.50","995.50"
03/15/2030,"OWL BOOKS","-20.00","975.50"
03/20/2030,"PAY","100.00","1,075.50"
''',
    rows: 3,
    sum: '75.50',
    last: 'PAY',
  ),
  // The balances before and after as lines with a day.
  'opening-closing': (
    csv: '''
Date,Particulars,Withdrawal,Deposit,Balance
01 Mar 2030,BALANCE B/F,,,100.00
03 Mar 2030,KITE CAFE,4.50,,95.50
14 Mar 2030,OWL BOOKS,20.00,,75.50
25 Mar 2030,SALARY,,900.00,975.50
31 Mar 2030,CLOSING BALANCE,,,975.50
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A total without a day.
  'totals': (
    csv: '''
Date,Description,Debit,Credit,Balance
03/03/2030,KITE CAFE,4.50,,95.50
14/03/2030,OWL BOOKS,20.00,,75.50
25/03/2030,SALARY,,900.00,975.50
,Total,24.50,900.00,
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // DR and CR behind every amount.
  'dr-cr-suffix': (
    csv: '''
Date,Narration,Amount
03-Mar-2030,KITE CAFE,4.50 DR
14-Mar-2030,OWL BOOKS,20.00 DR
25-Mar-2030,SALARY,900.00 CR
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A number for each cheque, and zeros for nothing.
  'two-digit-year': (
    csv: '''
Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance
03/03/30,KITE CAFE,0000001,03/03/30,4.50,0.00,95.50
14/03/30,OWL BOOKS,0000002,14/03/30,20.00,0.00,75.50
25/03/30,SALARY,0000003,25/03/30,0.00,900.00,975.50
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // No names at all.
  'no-header': (
    csv: '''
03/03/2030,"-4.50","KITE CAFE","+95.50"
14/03/2030,"-20.00","OWL BOOKS","+75.50"
25/03/2030,"+900.00","SALARY","+975.50"
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // Commas in a text without quotes.
  'unquoted': (
    csv: '''
Date,Reference,Debit,Credit,Details
03 Mar 2030,POS,4.50,,KITE CAFE, HARBOUR ST
14 Mar 2030,POS,20.00,,OWL BOOKS
25 Mar 2030,SAL,,900.00,SALARY, MARCH, OWL AND SONS
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY MARCH OWL AND SONS',
  ),
  // A text that goes on below.
  'multi-line': (
    csv: '''
Date,Description,Amount
03/03/2030,CARD PAYMENT,-4.50
,KITE CAFE,
14/03/2030,CARD PAYMENT,-20.00
,OWL BOOKS,
25/03/2030,SALARY,900.00
,OWL AND SONS,
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY OWL AND SONS',
  ),
  // A row that isn’t posted yet.
  'status': (
    csv: '''
Date,Description,Amount,Status
03/03/2030,KITE CAFE,-4.50,Posted
14/03/2030,OWL BOOKS,-20.00,Posted
25/03/2030,SALARY,900.00,Posted
26/03/2030,LAMP,-9.00,Pending
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // The letters of the currency before the amount.
  'currency-before': (
    csv: '''
Date,Description,Amount
03/03/2030,KITE CAFE,-SGD 4.50
14/03/2030,OWL BOOKS,-SGD 20.00
25/03/2030,SALARY,SGD 900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A space behind the sign.
  'sign-space': (
    csv: '''
Date,Description,Amount
03/03/2030,KITE CAFE,- 4.50
14/03/2030,OWL BOOKS,- 20.00
25/03/2030,SALARY,+ 900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // The sign of the currency.
  'pound': (
    csv: '''
Date,Description,Amount
03/03/2030,KITE CAFE,-£4.50
14/03/2030,OWL BOOKS,-£20.00
25/03/2030,SALARY,£900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A minus behind the amount.
  'minus-after': (
    csv: '''
Date,Description,Amount
03/03/2030,KITE CAFE,4.50-
14/03/2030,OWL BOOKS,20.00-
25/03/2030,SALARY,900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // Four letters for one month.
  'sept': (
    csv: '''
Date,Description,Amount
3 Sept 2030,KITE CAFE,-4.50
14 Sept 2030,OWL BOOKS,-20.00
25 Sept 2030,SALARY,900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A comma in the day.
  'comma-date': (
    csv: '''
Date,Description,Amount
"Mar 3, 2030",KITE CAFE,-4.50
"Mar 14, 2030",OWL BOOKS,-20.00
"Mar 25, 2030",SALARY,900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'SALARY',
  ),
  // A space between thousands.
  'space-thousands': (
    csv: '''
Date;Description;Amount
03.03.2030;KITE CAFE;-4,50
14.03.2030;OWL BOOKS;-1 020,00
25.03.2030;SALARY;2 900,00
''',
    rows: 3,
    sum: '1875.50',
    last: 'SALARY',
  ),
  // A month in which nothing came in.
  'empty-credit': (
    csv: '''
Date,Description,Debit,Credit,Balance
03/03/2030,KITE CAFE,4.50,,95.50
14/03/2030,OWL BOOKS,20.00,,75.50
25/03/2030,LAMP,5.00,,70.50
''',
    rows: 3,
    sum: '-29.50',
    last: 'LAMP',
  ),
  // A month in which nothing went out.
  'only-credit': (
    csv: '''
Date,Description,Debit,Credit,Balance
03/03/2030,PAY,,4.50,95.50
14/03/2030,PAY,,20.00,115.50
25/03/2030,PAY,,5.00,120.50
''',
    rows: 3,
    sum: '29.50',
    last: 'PAY',
  ),
  // The number of an account that looks like a day.
  'number-like-day': (
    csv: '''
Account,Date,Description,Amount
20120304,03/03/2030,KITE CAFE,-4.50
20120304,14/03/2030,OWL BOOKS,-20.00
20120304,25/03/2030,PAY,900.00
''',
    rows: 3,
    sum: '875.50',
    last: 'PAY',
  ),
  // A shop that is called like the last line.
  'total-shop': (
    csv: '''
Date,Description,Amount
03/03/2030,TOTAL ENERGIES,-4.50
14/03/2030,TOTAL,-20.00
25/03/2030,PAY,900.00
,TOTAL,875.50
''',
    rows: 3,
    sum: '875.50',
    last: 'PAY',
  ),
  // What a purchase was in another currency.
  'foreign': (
    csv: r'''
Date,Description,Foreign Amount,Amount
03/03/2030,KITE CAFE,€3.00,S$4.50
14/03/2030,OWL BOOKS,,S$20.00
25/03/2030,LAMP,€9.00,S$10.00
''',
    rows: 3,
    sum: '-34.50',
    last: 'LAMP',
  ),
  // CR on a card, for what was paid back.
  'cr-only': (
    csv: '''
Date,Description,Amount
03/03/2030,KITE CAFE,4.50
14/03/2030,OWL BOOKS,20.00
25/03/2030,PAYMENT,24.50 CR
''',
    rows: 3,
    sum: '0.00',
    last: 'PAYMENT',
  ),
  // A single row.
  'one-row': (
    csv: '''
Date,Description,Amount
13/03/2030,KITE CAFE,-4.50
''',
    rows: 1,
    sum: '-4.50',
    last: 'KITE CAFE',
  ),
  // An apostrophe between thousands.
  'swiss': (
    csv: '''
Datum;Text;Belastung;Gutschrift;Saldo
03.03.2030;KITE CAFE;4.50;;1'995.50
14.03.2030;OWL BOOKS;1'020.00;;975.50
25.03.2030;LOHN;;2'900.00;3'875.50
''',
    rows: 3,
    sum: '1875.50',
    last: 'LOHN',
  ),
  // The newest row first, with zeros and signs.
  'newest-first-zero': (
    csv: '''
Date;Details;Money In;Money Out;Balance
25/03/2030 09:00;PAY;£900.00;£0.00;£975.50
14/03/2030 09:00;OWL BOOKS;£0.00;£20.00;£75.50
03/03/2030 09:00;KITE CAFE;£0.00;£4.50;£95.50
''',
    rows: 3,
    sum: '875.50',
    last: 'PAY',
  ),
};

/// Those that it must not guess at, because it would get them wrong.
const unsureLayouts = <String, String>{
  // The name of the day before it can’t be read yet.
  'weekday': '''
Date,Description,Amount
"Sun, 3 Mar 2030",KITE CAFE,-4.50
"Thu, 14 Mar 2030",OWL BOOKS,-20.00
"Mon, 25 Mar 2030",SALARY,900.00
''',
  // Two accounts, which only a person can tell apart.
  'two-accounts': '''
Account 1111-2222-3333
Date,Description,Amount
03/03/2030,KITE CAFE,-4.50
14/03/2030,OWL BOOKS,-20.00
Account 1111-2222-4444
Date,Description,Amount
04/03/2030,LAMP,-5.00
''',
  // A time beside some of the days only.
  'some-times': '''
Date,Description,Amount
03/03/2030 10:00,KITE CAFE,-4.50
14/03/2030,OWL BOOKS,-20.00
25/03/2030 11:00,PAY,900.00
26/03/2030,LAMP,-5.00
''',
  // A fee that isn’t in the amount but in the balance.
  'fees': '''
Completed Date,Description,Amount,Fee,Currency,Balance
2030-03-02 10:00:01,Kite Cafe,-4.50,0.00,EUR,95.50
2030-03-03 08:00:09,Transfer,-50.00,1.00,EUR,44.50
2030-03-15 07:00:00,Owl Books,-20.00,0.00,EUR,24.50
''',
};
