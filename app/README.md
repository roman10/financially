# The app for the Mac, for Linux and for phones

The window or the phone's pages, and nothing about money: what a screen shows is worked out in `packages/views`.

## Run it

From the workspace, the folder above this one:

    dart run packages/views/tool/make_demo.dart /private/tmp/demo
    (cd app && flutter build macos --debug)
    PURSEFOLK_LEDGER=/private/tmp/demo/demo.fin \
      "app/build/macos/Build/Products/Debug/Debug Pursefolk.app/Contents/MacOS/Debug Pursefolk"

**Always give `PURSEFOLK_LEDGER` when you try something.** Without it the app opens the person’s own
ledger and makes a key in their Keychain. With it, it touches neither. Only debug builds know it, and
only files in `/private/tmp` can be opened that way. A path that doesn’t exist yet starts with an
empty ledger. That ledger isn’t encrypted, so `fin --ledger` opens it too.

The name and the icon say which build it is, on every device:

| Build | Name | Icon | App ID |
| --- | --- | --- | --- |
| `--debug` | Debug Pursefolk | Blue, with DEBUG on the purse | `com.roman10.pursefolk.dev` |
| `--profile`, for QA | QA Pursefolk | Teal, with QA on the purse | `com.roman10.pursefolk.dev` |
| `--release` | Pursefolk | Plum | `com.roman10.pursefolk` |

Debug and QA are one app to a device: they share their data, and on a phone each replaces the other.
Their icons are made from those of the release: run `python3 tool/badge_icons.py` in `app` after changing those.

On Linux, `flutter build linux --debug` needs `libgtk-3-dev`, `libsecret-1-dev` and a JDK as well as what Flutter
asks for:

    PURSEFOLK_LEDGER=/tmp/demo/demo.fin app/build/linux/x64/debug/bundle/pursefolk

`python3 tool/package_linux.py` in `app` makes the `.deb` and the `.tar.gz` of a release. Run it on Ubuntu 22.04.

On a phone, `flutter run -d <device>` from `app`. Debug and profile builds are another app
(`com.roman10.pursefolk.dev`) than a release, so they never touch the person's own ledger. It has to be
paired with a debug or profile build on the Mac, because a release has other names to find each other by.

Android builds run on Java 21, because lint crashes on Java 17 and stops a release. Gradle finds or downloads
it by itself, as `android/gradle/gradle-daemon-jvm.properties` says, whatever Java Flutter is set to.

### For the App Store and Google Play

The version is in `pubspec.yaml`, such as `0.1.0+1`. People see what is before the plus. The number after it
tells uploads apart: **raise it by one before each upload to either store,** also if the version stays the same, and
never start again at 1. Google Play refuses a number that it had before. Commit it, so that both stores have
the same number for the same code.

    FLUTTER_XCODE_DEVELOPMENT_TEAM=<team> flutter build ipa
    flutter build appbundle

Run both in `app`. The first makes `build/ios/ipa/*.ipa`, and the project names no team on purpose. The second makes
`build/app/outputs/bundle/release/app-release.aab`, signed with the upload key that `android/key.properties`
names. Without that file it isn't signed, and Google Play refuses it. That file never goes into Git.

What the app tells Apple about privacy is in `ios/Runner/PrivacyInfo.xcprivacy`. Change it when the app or
a library begins to use one of
[the calls that need a reason](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api),
or when anything is collected. `Info.plist` says that the app brings its own encryption, so App Store Connect
asks about that.

## Test it and make pictures

In `app`:

    flutter test
    flutter test tool/pictures.dart --dart-define=to=/private/tmp/pictures
    flutter test tool/phone_pictures.dart --dart-define=to=/private/tmp/phone-pictures

Pictures are 1336 × 846, light and dark, without a window. `only=review` makes those whose name starts
with that, and `width` and `height` change the size. Try 1000 × 680, the smallest window. Add yours to
`tool/scenes/<screen>.dart`. Don’t commit pictures. Those of the phone are
390 × 844. Also try `width=320`, `height=568` and `text=200`, the size of the text in percent.

`test/support.dart` has `testApp`, `pumpApp`, `pressCommand`, `menus` and `demoLedger`. A `testApp` runs once
as on a Mac and once as on Linux. `--dart-define=system=linux` makes the pictures as on Linux, and `--dart-define=hidden=true` those with hidden amounts. The demo is an invented
person, always on 16 December 2030. Nothing is fetched in a test unless `pumpApp` gets a `web`.

## Where things are

| | |
| --- | --- |
| `lib/src/screen.dart` | The one import for a screen |
| `lib/src/<screen>/` | A folder for each screen |
| `lib/src/accounts/` | The accounts, all about each of them, and whose they are. The Mac and the phone share `account_about.dart` and `account_edit.dart` |
| `lib/src/files/take_files.dart` | Where every dropped or chosen file arrives, and which of them are copies to delete |
| `lib/src/files/import_flow.dart` | How an import goes on every device: read, ask which ledger, save, and cancel before that. `imports.dart` says where the Mac shows that, and `phone_imports.dart` where a phone does |
| `lib/src/agents/` | The AI apps that may ask about the ledger, what each may do, and the record of it. See “AI apps” below |
| `lib/src/phone/` | Everything that only the phone has |
| `lib/src/reports/` | Cash flow, income and net worth, which is a balance sheet for a company, and its profit and loss. The Mac and the phone share the chart and the words |
| `lib/src/reports/report_export.dart`, `report_pdf.dart` | Saving the report on the screen as an Excel workbook or a PDF file. Only computers have it. See “Files of a report and of transactions” below |
| `lib/src/year_end/` | What a financial year of a company still needs, and the files for its accountant. Only computers have it. What is in the files is worked out in `packages/views/lib/src/year_end`, with its own small writer of Excel and ZIP files |
| `lib/src/files/layout_question.dart` | The question about files whose layout is new: whose they are, and whether the app reads them right. The computer and the phone share it |
| `lib/src/files/label_screen.dart` | Labelling the columns of a file that no format fits, or whose columns the bank has changed |
| `lib/src/files/share_screen.dart` | Saving a person's own format with a made-up file, for others |
| `lib/src/files/reread_view.dart` | What changed in files that the app read again by itself. It waits in Files, with a dot in the sidebar, and isn’t a message |
| `lib/src/prices/price_updates.dart` | The only part that goes online. See `packages/prices`. AI apps never leave this computer to get here, but what they are told usually goes to the company behind them |
| `lib/src/parts/`, `theme/` | What screens are made of |
| `lib/src/safety/` | Who may see what on this device: the lock, and the question before a ledger can be copied |
| `lib/src/shell/`, `ledger/` | The window, the menus, opening the ledger. A screen doesn’t change these |
| `lib/src/shell/desktop_app.dart`, `phone/phone_app.dart` | The two apps, put together with what the system gives them. `main.dart` chooses one |
| `lib/src/shell/commands.dart` | What the menus offer, and their keys. `mac_menu_bar.dart` shows it on the Mac, and `window_menu.dart` on Linux |
| `lib/src/ledger/device_secrets.dart` | The only part that talks to the Keychain, the Keystore or the keyring |
| `lib/src/shell/window_layout.dart` | How the person arranged the window. The Mac keeps it (`UserDefaults`), not the ledger, which syncs |
| `lib/src/shell/with_sidebar.dart` | The sidebar beside a screen: its button, dragging its edge, and hiding it |

## Rules for a screen

- **Ask with a `LedgerBuilder`** and a `LedgerQuery` from `packages/views`. It asks again after every
  change and shows the last answer until the next is there. When the query changes, the answer on
  screen is still about the old one, so put what it is about into the answer.
- **Change with `App.of(context).ledger.change`** and a `LedgerChange<Message>`. The message with its
  Undo, and what went wrong, are shown by themselves. Null means it wasn’t done.
- Queries and changes run in another isolate and are copied there and back: plain objects, no
  closures, and `given` names every field of a query. All PDF reading happens there too: only one
  isolate can use PDFium at a time, and the others stand still meanwhile. A page of a scan takes a second
  or more, once each time the file is opened.
- **What is chosen is in the `Place`,** not in the screen. `places.open` goes somewhere else, and Back
  returns. `places.replace` chooses something else on this screen.
- **Keyboard:** give the main thing on the screen `autofocus: true`, also when there is nothing to
  show, and let it take the arrow keys. Everything to press is a `Pressable` or made of one. The
  search field gets `App.of(context).search`, so that ⌘F finds it.
- **What the device is called comes from `ThisDevice`,** and so does where its secrets are. Never write “this Mac”
  or “Keychain”. What a phone is paired with is “your computer”.
- **⌘ comes from `CommandKey`,** which makes shortcuts, knows whether it is pressed and writes it. Never
  use `meta` or “⌘” in a screen: on Linux it is Ctrl.
- **What the app is sure of can be taken in the list.** A `TransactionRow` has a `suggestion` only if the
  app is sure (`Proposed.sureFor`), and a guess stays a question in Review. `Suggested` draws it with a
  dashed edge, because nobody has said it yet. A click on it, ⌘ Return or the tick on a phone files it,
  with an Undo. `Accepting` shows that at once, and takes it back if it can't be saved.
- **A transaction leads to others like it,** by payee, category and account (`TransactionDetail.more`). The
  payee is that of `payeeIn`, as in Review, and `TransactionFilter.payeeOf` keeps the id of one of its
  transactions, because what a bank writes for one payee has several forms.
- **An account is opened with an `AccountsPlace`,** which also keeps the person and the month. It has all
  that there is about the account, so other screens lead there instead of showing it again.
- **What a home cost is a line for each part** (`CostLines`), such as the price and the stamp duty. They are
  the postings of its purchase that have a `cost-part`, and are only there if they add up to its cost. No
  form asks for them yet, so they come from a Beancount file.
- **What a person can say about an account** is behind “Edit” there: its name, whose it is and what it is
  still paid for with. A file and an asset ask whose it is too, with `OwnersLine`. A tap shows at
  once and is saved without a button, and goes back if it can't be saved. A query with `isQuick` is asked
  before the others after a change, so keep that to those that need little.
- **A `Tooltip` goes around a `Pressable` or an `ExcludeSemantics`,** never inside one. In there VoiceOver
  doesn’t know what it belongs to, and the Mac app can crash.
- **Every number leads to its line:** `places.open(FilesPlace(fileId: …, line: …))` shows a file with
  that line marked. `SourcesQuery(entryId)` has these places for an entry, and a query of your own gets
  them with `sourcesOf`.
- **Lists** have a `PageStorageKey`, so that they are where the person left them. Those without one share
  a single place on a screen, and start where another was left.
- **A list with all about the chosen row at its right** is a `ResizableSplit`, whose line can be dragged. Its
  width is the same on every screen, and the list gets as little as 440.
- **A screen has at least 792 of the width,** which is what the smallest window leaves beside the sidebar. The
  person can only make the sidebar wider than that if there is more.
- **The window's buttons are over the screen while the sidebar is hidden:** three on the Mac, that of the
  menu on Linux, and on both the one that shows the sidebar. A `TopBar` leaves room for them. A screen
  without one goes into a `BelowWindowButtons`, and whatever works out what fits into its bar takes
  `TopBar.startOf` into account.
- **A page that scrolls as a whole** is a `PageScroll`. In a `SingleChildScrollView` it jumps back at its end
  whenever a row under the pointer changes.
- **What can be pressed shows it without the pointer,** as a phone has none. Each kind has one look:
  - Words are a `TextLink`, in plum. Its `sign` is `Glyph.forward` if it opens another screen and `Glyph.down`
    if it shows more right here. One that does something, such as “Undo”, has none.
  - In a sentence, only the words that say what to do are plum, and the rest is its `said`. If the whole
    sentence leads somewhere, it is a `TextLink.fact`, where only the sign is.
  - A fact or a value that stands by itself is a `LinkChip`. Use it for a few on a screen.
  - A row that leads somewhere or opens ends with a grey `PressSign.ofRow`. The lists that fill a screen
    (transactions, accounts, questions) and the table of a report don't need one.
- What is chosen in a list or a menu has `tones.chosen` behind it. `ground` can’t be seen there in the dark.
- **On a phone, whatever stands by itself is 44 high and wide** for a finger. A `TextLink` is with `isAlone`,
  and one within a text isn’t. With large text, things go below each other and nothing is cut off.
- Colours come from `context.tones`, text from `Type` or `type(…)`, times from `motion(…)`. Don’t set
  `fontWeight`: the font only listens to `type`.
- Money, days and names are written with `Money`, `DayText`, `Month` and `Names` from `packages/views`.
  Never show an account like `Expenses:Food`.
- What a transaction is called comes from `LedgerNow.titleOf`, which takes away the capitals of banks
  (`calm`). Review, and the line of the file in the detail, quote the bank as it wrote.

## Who may see it

`Safety` keeps what the person chose on this device, beside the keys of the ledgers. Nothing of it syncs.

- **Whatever lets somebody copy a whole ledger asks the device first,** each time, with `mayGiveAway`: a code
  for a phone, another ledger for a phone, the recovery key, the entries as a file, a year for an accountant, a report, transactions,
  a backup, all entries for an AI app. A device that can't tell who it is only warns, so nobody is kept from
  their own ledger. A new way out of the app needs it too.
- **`LockGate` covers all of the app and leaves it running,** so that syncing goes on and what was typed
  stays. The menus of the Mac and files that are dropped get past a cover, so `Menus` and `DropArea` look at
  `Safety.isLocked` themselves. So must whatever else the system hands to the app and that shows something.
- **Amounts are written with `Money`, which knows whether they are hidden.** What isn't for reading is written
  with `Money.exactly` or `exactNumber`: what goes into a text field, into the ledger or into a search. A text
  that has amounts in it already goes through `hideAmountsIn`. A bank's file is covered as a whole
  (`CoveredFile`). `test/hidden_test.dart` looks for amounts on every screen.
- **A question that nobody can answer without its amounts can show them,** and only those: an `AmountsLink` in an
  `AmountsHere`, whose key is another one for each question, so that the next one begins hidden. What writes
  amounts there does it in `AmountsHere.write`. A query that writes them itself has to be asked with
  `isExact`, and a builder that is called later needs the texts from outside. `test/amounts_here_test.dart` tries
  each of them.
- **The eye that hides amounts is at the end of each `TopBar`,** so that it is at the same place on every
  screen. One without amounts, such as Devices, has `hasEye: false`.
- **The lock is off until the person turns it on,** and is offered once: after the first files on a computer,
  and when a phone has its ledger. It isn't offered on Linux, where `local_auth` has nothing to ask.
- **The question of the system makes a phone inactive, and on some it leaves the app.** So the app asks by
  itself only once each time it locks, or it would ask again after each cancel.
- The empty page among the open apps is native: `SceneDelegate.swift` and `MainActivity.kt`.
- Tests use `PretendedCheck`. Without a `safety`, a `Pursefolk` never locks, and gets a yes to every question.

## Files of a report and of transactions

- **`ReportPaper` in `packages/views` is a report as it is in a file:** its lines, and what a reader has to know. Both
  formats are made of it. A workbook has cents, and every sum there is that of the cents above it, with a line for
  what rounding leaves. A PDF file has the whole dollars of the screen.
- **A file is for somebody else,** so it never says “you”, and nothing in it says what to press in the app.
- **`PdfFile` in `packages/views` writes the PDF,** and only has text, lines and pictures. The chart in it is a picture
  of `ReportBarPainter`, the same as on the screen.
- **A PDF file can't use `Figtree.ttf`,** because it can't choose a weight. `tool/pdf_fonts.py` makes the two files
  that it has. A text with a character that they don't have, such as a Chinese name, goes in as a picture
  of what the system writes. It looks right, but can't be searched for.
- **Transactions are saved as the list shows them,** with the same filter, as CSV (`TransactionsFileQuery`). What moved
  between own accounts has a line for each side, so that the amounts add up. They are money, and never what units
  of an investment were worth. A text that a spreadsheet could take for
  a formula gets an apostrophe before it, because anybody who pays can choose what a bank writes.

## Sharing with phones

`lib/src/devices` lets phones reach the ledger over the local network. The ledger's own isolate does
the syncing (`packages/views/lib/src/sharing`), with sealed files in a folder beside the ledger;
`DesktopSharing` syncs the open ledger and shows the code, and `DesktopHost` runs the one host of this Mac for
as long as the app does. Every shared ledger has its own sealed files, key and part of the host, also
while another one is open. A phone sees only those that it was given (`packages/wifi/lib/src/areas.dart`),
which can be changed without another scan. An empty ledger can't be shared, so one that is made for a
phone is only promised to it (`DesktopHost.promise`), and `DesktopSharing` gives it once there is something in it.
Nothing is shared, and nothing listens, before the first code
is asked for.

Many phones say no more of themselves than “iPhone”, so the Mac keeps a name that the person gave one, and
the day it was paired (`DesktopHost.rename`). A phone uses up the code before it finds that it can't have the
ledger. It then gives up and says why, and the Mac says that it wasn't paired (`Sharing.notJoined`).

Whoever loses a ledger, because the phone was removed or the ledger was taken away from it, still has the
key of what was shared. So `DesktopHost.sync` then replaces that key, and the other phones hear of the new
one the next time they connect. If changes from another device are missing, the old key stays until they
are here or the person says so on the Devices screen.

The names that devices find each other by are in `lib/src/devices/names.dart`. **Never change those of a
release:** phones that are paired already would be lost. The service of each is also in the `Info.plist`
of `ios/Runner` and `macos/Runner`, because the systems let the app use no other.

A trial ledger keeps what it shares in `<ledger>-sharing`, its secrets included, so use only made-up
data there.

## Help, privacy and licences

`lib/src/about` has them for every device: in the menus of a computer, and on the Sync page of a phone. A new phone also
leads to the privacy policy before anything else.

- **The privacy policy is `assets/privacy.md`,** a copy that a script makes, so never change it by hand. The app shows only the
  little Markdown that `partsOf` reads.
- **Flutter finds the licences of all Dart packages by itself.** Those of the fonts and of the libraries that aren't
  Dart are in `addLicences`. Whoever adds such a library, or takes a newer PDFium or ONNX Runtime, brings its licences up to date there.
- **The app's own licence is above the others,** in `OwnLicence`, with the address of the source, as its app store exception
  asks. `assets/licenses/Pursefolk.txt` is `LICENSE-EXCEPTION.md` without its Markdown, and `LICENSE`: a test checks that. The Mac's own About
  window has the same in `AppInfo.xcconfig`.
- **None of these pages opens a web page.** They show `contactAddress` and `sourceAddress` for the person to copy.

## AI apps

`lib/src/agents` lets AI apps on this computer ask about the open ledger, as `packages/agents` does over MCP. The AI
app starts `pursefolk-mcp`, which is beside the app and can't open a ledger. That asks `AgentHost` here, on a port that
only this computer reaches, and shows that it knows the secret of its connection. `DesktopAgents` runs that host for the
ledger that is open. Each ledger has its own connections and its own record, on this device only.

- **Nothing listens before the first AI app is connected,** and nothing any more once the last is gone.
- **What an agent may have is decided in one place,** `AnswerAgent` in `packages/views`, which writes it down first.
  A screen never decides that, and `DesktopAgents` only says what the ledger can't know: whether the app is
  locked, and whether the person agreed to give away all of it.
- **What a person wants help with decides what an agent may do** (`AgentUse` in `packages/views`). Several add up, and
  none is chosen for them. Bank files, the time while the app is locked and the whole ledger never come with one.
  What the connect sheet says about it is `AccessInWords`, and a test compares that with what `AnswerAgent` gives.
- **An agent that only sorts doesn't see what is sorted,** and gets no proposal of the app either, because that says
  what the person did before (`Sight.seesSorted`).
- **A suggestion files nothing.** It is kept on this device (`Suggested`), and Review asks about those of each agent
  together. It takes the place of a guess, but never of what the app is sure of. Once a person accepts it, the
  change is theirs.
- **An agent never changes what a person filed,** and the app doesn't learn from what an agent filed until a person says the
  same. `TakeBackAll` undoes all that is still as the agent made it.
- **Giving more asks the device first,** and so does connecting, with `mayGiveAway`. On the Agents screen a yes counts
  for two minutes. Giving less never asks (`Agent.isMoreThan`). The whole ledger is asked about by the app itself,
  never over another sheet or while it is locked. That yes counts for ten minutes, because an agent gets it in parts,
  and after a no nobody is asked for two.
- **Hidden amounts hide the screen, and not what agents get.** The eye and the Agents screen say so. In the record and in
  messages they are hidden like everywhere else, see `hideAskedIn`.
- **A question that only reads changes nothing on other screens.** What shows agents takes `DesktopAgents.seen` into its
  query to be asked again.
- **Never change the ports in `lib/src/agents/names.dart`:** they are in the settings of every AI app that is connected.
- What an AI app is given when it is connected (`setups.dart`) has its secret, and is shown only once. If the command of
  one changes, try it with the real program: Claude Code takes several values after `--env`, so `--` has to end them.
- Phones have none of this, but a transaction says there too what an agent changed about it.

In tests, `pumpApp` has a `PretendedAgents`, through which the test asks as an AI app would.

## The phone

`PhoneStart` opens the ledger that was on screen last, then shows `BeginScreen`, `ScanScreen` or `PhoneFrame`, whose pages are
the trail of `Places`. The Mac's screens and the phone's pages use the same queries, changes and parts.

- **The dock (`phone_dock.dart`) is over the pages,** not below them. A page ends its list with
  `pageEnd(context)`, so that its last line can be scrolled above the dock. It folds on the way down, and
  a page can keep a bar beside it with `DockScope`, as the months of the reports are. A new entry, a bank
  file and Review have no dock.
- **Holding the dock's `+` offers what was typed lately,** and so does a new entry while nothing is typed.
  Choosing one only fills in its line (`TransactionsPlace.line`), and never adds it. `RecentQuery` leaves out
  what no line can say, because it understands each line first and compares.
- **Each tab keeps its pages as they were left,** in a `Navigator` of its own with its own trail. It begins
  again when the person it is about was changed in another tab. The same tab again goes back to its first
  page, then to the top, and then has nothing chosen.
- **A ledger can begin on the phone,** without a computer (`PhoneSync.beginHere`). While `isOwn` is true it is only
  there: nothing syncs, nothing is wrong, and no words may speak of a computer that has it too. The Sync page says that
  it is lost with the phone, unless the person saved a backup. An empty computer can take it over like any other, and it is then an ordinary paired
  ledger. A computer that has a ledger already never gets the two mixed: its own comes beside this one, or in its
  place if nothing is in it yet. Such a ledger only comes back from a backup that the person saved, so removing it says that all is lost without one.
- **A backup is one file that the person saves where they want** (`PhoneLedgers.saveBackup`), from the Sync page
  while `isOwn` is true. It has all of the ledger with its bank files, sealed with a password of its own, and never
  the key or the recovery key of the ledger on the phone. The format is in `packages/sync/lib/src/backup.dart`. It counts
  as saved only once the phone says that the file is there.
- **A backup is only restored where there is nothing yet** (`PhoneLedgers.restoreBackup`), from the first screen. It
  becomes a ledger with a new key, and goes on as a new device before anything opens it, because the phone it is from
  may still be in use. All that is needed meanwhile is in the folder `backup` in `unsaved`, encrypted, and goes when it
  is done or at the next start.
- **A phone can have several ledgers,** each with a file, a key and a `PhoneSync` of its own.
  `PhoneLedgers` has one on screen, and opens the others beside it for a moment, one at a time, to sync
  them or to add an entry. Which come from the Mac and what they are called is decided there, so they come
  and change with the first sync that hears of it. One that isn't given any more stays until the person
  removes it on its Sync page. While there is only one, nothing on screen speaks of ledgers, except a
  line on the Sync page that says how to get another. With several, the sheet that switches says it.
- **The top of a main page is one line:** the title, the eye that hides amounts and a round `PageButton`, in the
  same place on all four, so nothing else goes there. With large text the two are below the title. The button
  shows whose money the page is about, and the mark of the ledger if there are several. Its sheet has the
  ledgers, the people and the way to the Sync page. With nothing to choose it leads there at once.
- **Whoever is chosen is also in the first words of a main page,** such as “Mei’s net worth”, because the
  button only has an initial (`initialsOf`). A page that another one led to has `WhoseNames` instead, where the
  names are beside each other. Whatever doesn't fit there opens a sheet (`WhoseButton`), never a menu.
- **The top says nothing of syncing while all is well.** VoiceOver hears from the button when it last was, and
  the sheet says it. While it syncs there is a thin line that moves nothing (`SyncProgress`). Only what needs the
  person takes room, in words and with a dot on the button (`SyncTrouble`).
- **The Overview goes from what matters now to how it came to that:** the net worth, the month and what needs
  the person, then the line of all months and the categories. Its parts are those of the Mac's
  (`net_worth.dart`, `spending_list.dart`), in another order. What each person has is in two columns
  (`WorthByPerson`), with the amount below the name if it doesn't fit beside it. Only a name or an amount too
  long for a column takes a line of its own.
- **What a category comes to is an `AmountRow`,** on the Overview and in the reports. What isn't sorted yet is
  among them where its size puts it, with a dashed bar. A report has no card for what a row says already
  (`ReportLines.says`), and nothing above its chart changes its height with the month, so that the chart
  stays under the finger (`PhoneAnswer`).
- **Accounts says what moved and what is wrong.** Each row has its change since the month before, or none if
  that isn’t known. A card above the list says how many accounts need a look and leads to only those. That
  is for now and not in the `Place`, and ends by itself once none is left.
- **What the transactions are filtered by is in one sheet** (`filter_sheet.dart`), where each choice counts at
  once. Each thing chosen is a chip above the list, also what another page led here with. What is searched for
  and whose money it is don't count as filters. The questions and suggestions to review are everyone's, so they are only offered
  while the list is about everyone. The two are never added up, as one can be part of the other.
- **`PhoneSync` decides when to sync:** when the app opens or comes back, after a change, every so
  often while it is open, and when somebody pulls down or presses Sync now. The ledger's isolate does the syncing. It has
  no network, so the main isolate lends it the connection (`packages/views/lib/src/sharing`).
- **The Mac being away is normal.** It isn't shown as something wrong, and only who asked for a sync
  hears of it. `trouble.dart` has the words for everything else.
- **Never ask for a recovery key.** A ledger that can't be opened is put aside in a folder of its own,
  and the phone gets everything from the Mac again.
- **What must stay out of backups** is in the folder that `PhoneDevice.folders` calls `unsaved`. The
  Keychain or Keystore has the ledger's key and the pairing, on this device only.
- **Every bank file comes to the phone,** so that none is lost with the Mac: a few at a time after each
  sync, the newest first, while the app is open. One that somebody opens comes at once. The Sync page
  says how many are here.
- **A new Mac gets its ledger back from a phone.** `DesktopSharing.getLedger` waits for one, and
  `PhoneSync.pair` asks the person first.
- **Exchange rates are fetched by the phone itself,** as on every device. Whether they are is decided on each
  device, for each ledger, and doesn’t sync. The phone’s switch is on its Prices page, which the Sync page
  leads to. A person’s own key for a source stays on the Mac, so the phone doesn’t know prices that need
  one, such as those of shares.
- **Review asks one question at a time (`review_page.dart`).** `ReviewFlow` has what comes after each answer
  and is the Mac’s too, so a rule about questions belongs there. On a phone one tap answers without a
  button to confirm, so nothing there is chosen beforehand, every answer has an Undo, and `_once` ignores
  the second tap of a double tap, which would answer the next question.
- **Review can ask about all months at once** (`askedEverywhere` in `views`), and the overview and a phone's
  import begin there if more than three months have questions. A payee is then one question, whichever of the
  accounts paid it, the ones with the most rows first. It says how many rows, in how many accounts and
  from which days an answer is for, and one Undo takes it back. People, services such as PayPal and rows
  where the bank named nobody stay apart by month and account (`Alike.isOnePurpose`), because each payment
  can be for something else. Money that came in, such as a refund, is asked about apart from what was paid.
  Pairs come last.
- **A company begins with other categories than a household** (`packages/views/lib/src/shared/names.dart`), and
  its guesses are others too. The list of ledgers says which kind one is, and each ledger is told when it is opened
  (`packages/views/lib/src/ledger/kind.dart`). Only a company can file a refund under Sales, or money as put in by or
  paid to its owner, which counts as neither income nor spending.
- **What a company has to pay back to its owner is an account, “Loan from owner”** (`loanFromOwner`), and not a
  category. It is offered beside the owner's money, also before anything is in it, and is a liability.
- **A company has a profit and loss instead of an income report**, with its costs too (`Report.isOfKept`), and **its cash
  flow is how much its cash changed** (`Report.isOfCash`, `cash_change.dart`): by the business, by its owner and by
  everything else. The parts have to add up to the change, as those of a net worth do.
- **A company has a balance sheet instead of a net worth report.** It is the same report with the same numbers, but
  with total assets, total liabilities and net assets, and what was kept is called its profit. The words are in
  `Report.titleOf`, `worthName` and `keptName`. A household has none of this.
- **A company has its screens in another order** (`lib/src/shell/sections.dart`): Reports is second, Investments
  is only there once it has some, and Prices is called “Rates and assets” and is at the bottom. Only it
  has Year end, below Files. ⌘1 to ⌘9 follow that order. It isn’t asked whose an account is.
- **A company can choose its reporting currency and when its financial year ends** (`company_settings.dart`). Both
  sync and are in the export, as `operating_currency` and as Fava’s `fiscal-year-end`. Totals use
  `LedgerNow.mainCurrency`. What a file is in when it doesn’t say so is `usualCurrency`.
- **A transaction can be split between categories** (`split_form.dart`), on every device. The first part
  always has what the others leave, so that the parts can't come to something else. A transfer, a trade or
  money that went to another own account can't be split.
- **One of many that are asked together can be changed first.** Pressing its row opens a menu on the Mac
  (`change_menu.dart`) and a sheet on the phone. `ReviewFlow` keeps the change with the list it was made in,
  and the ledger hears nothing of it until all of the list is filed as one change. It is forgotten once the
  row has an answer, isn't asked any more, or has another proposal. While that menu is open, all keys are its
  own: Return there must never file the list.
- **An answer only counts for what is still asked** once it gets to the ledger. A sync can settle a question
  while it is on the screen, and that stays (`answers.dart` in `views`). Of two answers that two devices gave
  before they synced, the later one counts, and taking it back brings the other.
- **An import is one page on a phone** (`import_page.dart`), from reading to what came of it, and
  `PhoneImports` says what it shows. It saves at once and offers “Take it back”. It only asks what nobody
  else can know, one thing at a time, and leaving the page is an answer too. Files that come meanwhile
  wait. A file goes to the ledger that has its account, also if that isn’t on screen.
- **An import can be cancelled until it saves,** on every device, on the Mac and Linux also with Escape. It
  stops after the file that is being read: nothing was saved by then, the copies go, a format that was made
  for the file is forgotten, and the person is back where they were. A question that was being answered
  stays. `ImportFlow.canCancel` says whether Cancel is offered. It ends before the first change to any
  ledger, so that an import is never saved by half. After that, “Take it back” is for it, and takes back
  all of its changes.
- **The password of a PDF is kept in the ledger with the file,** so that every device can show it, and is
  tried on the next ones. Files that need one, or whose account only a person knows, are questions of an
  import and not failures: `ImportReport.locked` and `asked` have them, and nothing of them is saved
  before they are answered.
- **A layout that is new is one question, however many files have it.** `LayoutAsked.among` in `views` puts
  CSV and Excel files with the same columns together, reads them by a guess, and suggests the bank from the
  lines above the table or the name of the file. It is always asked, also if every file adds up, because a
  balance says nothing about whose file it is. If none has a balance, the person is asked about one payment
  that they may remember, which tells which way money went. The answer makes a format like the ones that
  come from labelling, so the next file is read without asking. A file that doesn’t look like a statement
  is said to be left alone, and nobody is asked to do anything about it.
- **Bank files that were added here go to the Mac** with the next syncs, also after a restart. Whatever saves
  some does it inside `PhoneSync.addingFiles`, which remembers that the Mac still lacks them.
- **Other apps share bank files with this one.** `SharedFiles` on each phone keeps them until the app asks,
  because they can be what opened it, and `PhoneStart` until there is a ledger. On Android they come to
  `ShareActivity`, so that a second app never runs within the other one.
- **What another app gives the phone is a copy that nothing encrypts.** It goes as soon as it was read, see
  `TakenFiles`, or at the next start.
- Labelling the columns of a file and changing prices is only on computers so far, so whoever says No to the
  question about a new layout is sent there. A format goes to the other devices with the ledger, once a file
  was read with it, also one that came from an answer on the phone.

`test/phone` pairs and syncs with real files and connections. Only Bonjour, the permission and the
camera are pretended.
