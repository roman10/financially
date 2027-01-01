# Privacy in Pursefolk

Pursefolk keeps your finances on your own devices. We have no server, you need no account, and we get
nothing from the app: no statistics, no reports of crashes, no advertising. No AI app gets anything unless you
connect it yourself.
Apple or Google may collect reports of crashes themselves, and pass them on to the makers of apps, if you
allowed that in the settings of your device.

## Where your ledger is

Your ledger is a file on your computer, a Mac or one with Linux. It is encrypted, with the bank files that you
imported on any of your devices. The key is in the Keychain of your Mac, or in the keyring of your Linux
desktop. A phone that you pair has an encrypted copy, with a key of
its own in the phone's Keychain or Keystore.

Your ledger can also begin on a phone. Then it is only there, encrypted in the same way, until you put it on a
computer yourself or save a backup.

A backup is a file with your whole ledger and its bank files, encrypted with a password that you choose. You also
choose where it goes. If that is a service such as iCloud Drive or Google Drive, that service gets the encrypted
file, and can see its name, its size and when you saved it. We never get the file or the password. Whoever has both can
read everything in it, so choose a password that nobody can guess. If you forget it, nobody can open the backup,
and we can't help. The app doesn't delete backups that you saved.

If a bank file needs a password, the app keeps it in your encrypted ledger, so your paired devices can open
the file too.

Some things beside the ledger aren't encrypted. If you label the columns of a bank's file on a computer, or
confirm there that the app reads it right, the app keeps a small file that says how to read others like it.
It has the name of the bank and of the columns, and the words beside the account number, beside the balance,
beside the currency and at the start of lines that you left out. If the bank writes your name there, it is in
that file too. The account number, the balance and your transactions aren't. If you confirm it on a phone,
all of this is only kept in your encrypted ledger. Files for syncing show how much was written and when, but
nothing of what is in your ledger. Apart from a backup, what you save yourself isn't encrypted either: the ledger as
text, your recovery key, reports, lists of transactions, and the files for an accountant, which can have your bank
files in them.

When you share a bank file to Pursefolk on your phone, the phone makes a copy for the app, which isn’t
encrypted. The app deletes it as soon as it has read it, or the next time it starts if it was closed before
that. The file in the app you shared it from stays there.

## Your recovery key

Whoever has your recovery key and a copy of your ledger can read all of it. The key also opens what
your computer shares with your phones, and whoever has it can shut your phones out. Keep it away from copies of
the ledger.

## Who can see the screen

Your ledger is always encrypted, but whoever has your device open can read what the app shows. Some things
help against that, and they use what your device already has, so there is no new password. We never get your
fingerprint, your face or your passcode, and neither does the app: the device only says yes or no.

- **You can hide the amounts,** with the eye at the top of each main screen. They stay hidden on that
  device until you show them. AI apps that you connected still get them. A bank file is covered until you ask
  for it. The names of shops, people and accounts, dates, percentages, exchange rates and the shapes of charts
  can still be seen, and so can an amount that a bank wrote into the text of a payment without cents.
- **You can lock the app when you're away.** This is off until you turn it on. A phone then asks who you are
  after a minute outside of the app, and a Mac when its screen locks or after 15 minutes without a touch.
- **A phone doesn't show your ledger among the open apps.**
- **The device asks who you are before a ledger can be copied:** before it shows a code for a phone, gives a
  phone another ledger, puts a phone's ledger on a computer, saves a backup, or saves your recovery key,
  your entries as text, a report, transactions or the files for an accountant.

The lock covers the screen. It adds no encryption, and syncing goes on behind it. It doesn't help against
somebody who knows the passcode of your device, or against other programs that run under your account on a
computer. A phone or a Mac without a passcode can't check who you are, and Pursefolk can't on Linux. There you can't turn the lock
on, and a computer only warns you before a ledger can be copied. So lock the screen of your computer when you
leave it.

## If you connect an AI app

You can let an AI app on your computer, such as Claude Desktop or Codex, ask about your ledger. **This is off
until you connect one.** Each app has a connection of its own, to one ledger, on this computer only.

- **The company behind the app usually sees each answer.** Pursefolk gives answers only to programs on your
  computer. But most AI apps send what they get over the internet to a service, and then the rules of that company
  say how long it is kept and what it is used for. Pursefolk can't know or change that, and can't take
  back what an app was given. So connect only an app that you would tell the same yourself.
- **With an app that runs models on your computer,** such as LM Studio or Jan, answers can stay there. If you choose
  a cloud model in it, the company behind that model sees each answer. Pursefolk can't tell which one you use.
- **You choose what each app gets.** You say what you want help with, and the app gets only what that needs. Nothing is
  chosen for you, and Pursefolk shows what the app will see, won't see and can change before you connect it.
  For questions about the big picture it gets totals: balances, net worth, investments, and spending by category, with
  the names of your accounts and categories. To help you sort, it gets only the transactions that aren't sorted yet, with
  their days, payees, amounts and accounts, and the names of your categories. To look into details it gets all
  transactions and the totals. To add entries it gets the names of your accounts and categories. At first it sees the last 12
  months. You choose which accounts, and whether it ends after a day, 30 days or a year.
- **You can turn each of these on or off later,** and also allow the rows of your bank files, or the whole ledger as
  text. For that, Pursefolk also asks you on your screen first, and a yes counts for 10 minutes. You can change
  which accounts it sees, how far back and until when, and disconnect it at any time.
- **An app can only suggest** how to sort transactions, unless you let it file them. Its suggestions wait in Review on
  this computer, and nothing is filed until you accept. If you let it file, it can only file what isn't sorted
  yet or what it filed itself, never change what you sorted. You can undo all that it changed at once.
- **No app gets** your recovery key, the passwords of your bank files, a code for a phone, or the record
  below, and none can allow itself more.
- **Hidden amounts are hidden only on your screen.** The app still gets them.
- **While Pursefolk is closed, apps get nothing.** They get nothing while it is locked either, unless you allow
  one that.
- **There is a record** of what each app asked for, what it got or changed, and what it was refused. It is
  written before the app gets anything. It is in your encrypted ledger, only on this computer, and you can clear it.
  If it gets very long, the oldest questions go, and it says so. What an app changed, what you allowed, and that
  an app got the whole ledger always stay. It says what an app was given, and not what became of that.
- **What an app changes says so,** with the name that you gave the app, on all your devices. You can undo it.

An app shows who it is with a secret key, which you copy into its settings once. **Other programs that run under
your account can read those settings,** and whoever has the key can ask for whatever you allowed that app, on this
computer. Pursefolk can't tell whether it is really that app. It can't protect you against programs under your
account anyway, so keep to apps that you trust. If a key got into the wrong hands, for example in a copy of the
settings, disconnect that app and connect it again.

Payees and notes are written by banks, shops and strangers, and an AI app could take such a text for an
instruction. Pursefolk tells it not to, but can't be sure that it listens. That is one more reason to allow only what
you need.

## Sharing with your phones

Nothing is shared until you ask for a code to pair a phone. After that your computer and your phones talk to
each other directly, over the local network and encrypted.

- **A paired phone can read everything in the ledgers that you gave it.** Pair only phones of people who
  may see that.
- **Removing a phone doesn't take back what it already holds.** Your computer stops answering it, and gives
  what comes later another key. If changes from another phone are missing, that key waits until they are
  here or you say so. The app tells you.
- **Others on the same network can see that your computer runs Pursefolk,** while the app is open and a ledger
  is shared, also if no phone is near. Your computer announces itself as `Pursefolk-` and an id made by chance.
  The id stays the same, so somebody who sees it on two networks can tell that it is the same one. It
  doesn't say who you are or what you have, and without a code from your computer nobody can read anything.

## Sharing a format

If you label a bank's file, or confirm that the app reads it right, you can help others who use that bank.
Nothing is shared unless you press “Share this format”, and the app doesn't send anything itself. It makes
two files and shows you all that is in them. You choose where to save them, and whether to send them to us.
“Open the form” opens an empty form on GitHub in your browser, with nothing of either file in it.

- **The format** says how to read a file from that bank, with the words described above.
- **The sample** is a made-up file with the same layout. Every amount, account number and date is replaced,
  and so is every word except the names of the columns, currencies, common words such as “Statement” or
  “Balance”, and the words that the format looks for.

**Read both before you send them.** The app can't tell whether a bank put your name in the name of a column
or beside your account number. The sample also still shows how the real file was built: how many rows it has,
how many days are between them, which words come back, and about how long each word and amount is. The file
from your bank is never part of what you share.

**What you send us becomes public.** You send it on GitHub, where anybody can see it, with the name of your
account there. If we use it, it becomes part of Pursefolk, which others can copy. You can ask us to remove
it, but we can't take back copies that others have. We may use an AI service to check or improve a format that
you sent. The app itself still sends nothing to one.

## What goes over the internet

From Pursefolk itself, only questions about prices do. What an AI app that you connected sends is described
above. None of these questions has an amount in it, or how many you have, or the name of an
account. Whoever is asked sees the internet address of your device, as every website does.

| Who is asked | When | What they are told |
| --- | --- | --- |
| **Frankfurter** (frankfurter.dev), for exchange rates | By itself, about once a day, if your ledger has more than one currency | The same list of currencies for everybody, and from which day on. That shows the year in which you first had another currency. |
| **Currency API** (files at jsdelivr.net or pages.dev), for exchange rates | If Frankfurter doesn't answer, or lacks a currency | Which months are wanted, not which currencies |
| **Twelve Data** (twelvedata.com), for shares | Only if you add a key of your own and say what the ticker of a share is | The ticker, from which day on, and your key, so they know that it is you |
| **data.gov.sg**, for HDB flats | Only when you press “Look it up” | The town and the type of the flat, not its size |

You can turn exchange rates off on the Prices screen, for each ledger. **That counts only for the device
you do it on.** Your phones fetch exchange rates themselves, so turn them off on each phone too: tap when it
last synced, then “Prices and exchange rates”. A phone that has just got a ledger can ask once before you
do.

A button such as “Open Wise” opens a page of your bank in your browser. Nothing from your ledger goes with it, and the
bank sees your visit like any other.

Your key for Twelve Data stays in the Keychain of your Mac, or in the keyring on Linux. It isn't in your
ledger and never goes to a phone.

## Backups

If you back up your computer, the encrypted ledger is in the backup. On an iPhone it can be in the phone's
backup too, but its key is only for that phone, so the copy can't be opened on another. The Android app
asks to be left out of backups.

So if your ledger is only on your phone, no backup of the phone brings it back once that phone is lost. Put it on a
computer too, or save a backup from the Sync page. It has what was in your ledger when you saved it, and you can
restore it with its password on a phone where Pursefolk has no ledger yet. The app never saves one by itself.

## Our website

pursefolk.com only tells you about the app, and never sees your ledger. We put no cookies or advertising on it.
Cloudflare delivers it for us, so Cloudflare handles your internet address and which page you ask for.

A small script from Cloudflare also counts visits to the website and measures how fast its pages load. We see totals, such as
how often a page was opened, from which countries, from which other sites and with which browsers, but not who you are. Cloudflare says that
the script uses no cookies, and that it removes your internet address from these statistics. The app has no such script.

## Questions

Ask us on GitHub, at https://github.com/roman10/financially/issues. Anybody can read what you write there, so leave
out names, account numbers and bank files.
