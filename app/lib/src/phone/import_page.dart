import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/import_flow.dart';
import '../files/layout_question.dart';
import '../files/not_in_list.dart';
import '../files/password_question.dart';
import '../files/ribbon.dart';
import '../files/state_mark.dart';
import '../ledger/ledgers.dart';
import '../ledger/sorting.dart';
import '../review/question_page.dart';
import '../screen.dart';
import 'above_bar.dart';
import 'double_tap.dart';
import 'ledger_choice.dart';
import 'phone_imports.dart';
import 'phone_page.dart';
import 'phone_sheet.dart';

/// An import from the first file to the result: what is read, what only the person knows, and what came
/// of it. See [PhoneImports].
class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  late final _imports = PhoneImports.of(context);
  final _scroll = ScrollController(), _doubleTap = DoubleTap();

  /// What is on screen, so that whatever comes after it begins at its top.
  Object? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    _doubleTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PhonePage(
    title: 'Add a bank file',
    child: ListenableBuilder(
      listenable: Listenable.merge([_imports, App.of(context).places]),
      builder: (context, _) => _content(),
    ),
  );

  void _leaveOut(ToSay toSay) => _doubleTap.once(() => _imports.leaveOut(toSay));

  Future<bool> _open(PasswordToSay toSay, String password) async {
    final isOpen = await _imports.sayPassword(toSay, password);
    // “Cancel” is under the finger now.
    if (isOpen && mounted) _doubleTap.wait();
    return isOpen;
  }

  Widget _content() {
    final PhoneImports(:filesToSort, :toSay, :progress, :result) = _imports;
    final next = filesToSort ?? (progress == null ? toSay ?? result : null);
    if (next != null && next != _shown) {
      _shown = next;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    if (filesToSort != null) {
      return _WhichLedger(
        filesToSort,
        _imports.question!,
        scroll: _scroll,
        onSaid: (ledger) => _doubleTap.once(() => _imports.sayLedger(ledger)),
      );
    }
    if (progress != null) {
      return _Reading(
        progress,
        onCancelled: _imports.canCancel ? () => _doubleTap.once(_imports.cancel) : null,
      );
    }
    return switch (toSay) {
      AccountToSay() => _WhichAccount(
        toSay,
        scroll: _scroll,
        onSaid: (account) => _doubleTap.once(() => unawaited(_imports.sayAccount(toSay, account))),
        onLeftOut: () => _leaveOut(toSay),
      ),
      LayoutToSay() => _WhichLayout(
        toSay.asked,
        key: ObjectKey(toSay),
        scroll: _scroll,
        onSaid: (labels) => _doubleTap.once(() => unawaited(_imports.sayLayout(toSay, labels))),
        onLeftOut: () => _leaveOut(toSay),
      ),
      PasswordToSay() => _WhichPassword(
        toSay.files,
        key: ObjectKey(toSay),
        scroll: _scroll,
        open: (password) => _open(toSay, password),
        onLeftOut: () => _leaveOut(toSay),
      ),
      null when result == null => const SizedBox.shrink(),
      null => _Result(_imports, result!, _scroll),
    };
  }
}

/// The parts of every page here that has something to say.
class _Page extends StatelessWidget {
  const _Page({
    required this.scroll,
    required this.title,
    required this.about,
    required this.bar,
    required this.children,
    this.isTyping = false,
  });
  final ScrollController scroll;
  final String title, about;

  /// Whether something is typed on it.
  final bool isTyping;
  final List<Widget> bar, children;

  @override
  Widget build(BuildContext context) {
    // With a keyboard, a bar in large text would leave no room for what is typed.
    final isBarBelow = isTyping && hasLargeText(context);
    return AboveBar(
      showsToasts: _isOnScreen(context),
      bar: isBarBelow ? const [] : bar,
      isAboveKeyboard: isTyping,
      child: QuestionPage(
        scroll: scroll,
        question: title,
        explanation: about,
        children: [
          ...children,
          if (isBarBelow)
            for (final button in bar)
              Padding(padding: const EdgeInsets.only(top: 10), child: button),
        ],
      ),
    );
  }
}

bool _isOnScreen(BuildContext context) => switch (App.of(context).places.current) {
  FilesPlace(:final isImport) => isImport,
  _ => false,
};

class _Reading extends StatelessWidget {
  const _Reading(this.progress, {required this.onCancelled});
  final ImportProgress progress;

  /// Null once it can't be cancelled any more.
  final VoidCallback? onCancelled;

  @override
  Widget build(BuildContext context) {
    final ImportProgress(:done, :count, :file) = progress;
    return AboveBar(
      showsToasts: _isOnScreen(context),
      bar: [
        if (onCancelled case final onCancelled?)
          Button('Cancel', isQuiet: true, onPressed: onCancelled),
      ],
      child: Semantics(
        liveRegion: true,
        child: EmptyState(
          title: count > 1 ? 'Reading ${counted(count, 'file')}…' : 'Reading the file…',
          text: count > 1 && done > 0 ? '$done of $count: $file' : null,
          picture: CircularProgressIndicator(color: context.tones.lead),
        ),
      ),
    );
  }
}

/// Names of files, as the thing that a question is about.
class _Names extends StatelessWidget {
  const _Names(this.names, {this.title});
  final List<String> names;

  /// What is known of them.
  final String? title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 14),
    child: Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?) Text(title, style: Type.strong),
            Text(
              listedUpTo(3, names),
              style: title == null ? Type.name : TextStyle(color: context.tones.ink2),
            ),
          ],
        ),
      ),
    ),
  );
}

String _dont(int files) => 'Don’t add ${files == 1 ? 'this file' : 'these files'}';

class _WhichLedger extends StatelessWidget {
  const _WhichLedger(this.files, this.sorting, {required this.scroll, required this.onSaid});
  final FilesTogether files;
  final Sorting sorting;
  final ScrollController scroll;
  final ValueChanged<NamedLedger?> onSaid;

  @override
  Widget build(BuildContext context) {
    final unseen = [for (final ledger in sorting.unseen) ledger.title];
    return _Page(
      scroll: scroll,
      title: 'Which ledger is this for?',
      about: files.hasNumber
          ? 'None of them has this account yet. You’ll be asked only once: its next files go to '
                'the same ledger by themselves.'
          : '${files.count == 1 ? 'The file doesn’t' : 'The files don’t'} say enough to tell.',
      bar: [Button(_dont(files.count), isQuiet: true, onPressed: () => onSaid(null))],
      children: [
        _Names(files.names, title: files.files.isEmpty ? null : files.title),
        for (final ledger in sorting.ledgers) LedgerChoice(ledger, onPressed: () => onSaid(ledger)),
        if (unseen.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              '${listed(unseen)} can’t be opened now.',
              style: TextStyle(color: context.tones.ink2),
            ),
          ),
      ],
    );
  }
}

class _WhichAccount extends StatelessWidget {
  const _WhichAccount(
    this.toSay, {
    required this.scroll,
    required this.onSaid,
    required this.onLeftOut,
  });
  final AccountToSay toSay;
  final ScrollController scroll;

  /// See [PhoneImports.sayAccount].
  final ValueChanged<String> onSaid;
  final VoidCallback onLeftOut;

  Future<void> _other(BuildContext context) async {
    final name = await showPhoneSheet<String>(context, (_) => _Naming(toSay.asked.bank));
    if (name != null) onSaid(name);
  }

  @override
  Widget build(BuildContext context) {
    final AccountToSay(:ledger, :asked) = toSay;
    final AccountAsked(:names, :known, :files) = asked;
    return _Page(
      scroll: scroll,
      title: ledger == null
          ? 'Which account is this?'
          : 'Which account of ${ledger.title} is this?',
      about: asked.why(App.of(context).today),
      bar: [Button(_dont(files.length), isQuiet: true, onPressed: onLeftOut)],
      children: [
        _Names(names),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            for (final (:label, :name) in known) Button(name, onPressed: () => onSaid(label)),
            Button('Another account…', isQuiet: true, onPressed: () => unawaited(_other(context))),
          ],
        ),
      ],
    );
  }
}

class _WhichPassword extends StatefulWidget {
  const _WhichPassword(
    this.files, {
    required this.scroll,
    required this.open,
    required this.onLeftOut,
    super.key,
  });
  final List<LockedFile> files;
  final ScrollController scroll;

  /// See [PhoneImports.sayPassword].
  final Future<bool> Function(String password) open;
  final VoidCallback onLeftOut;

  @override
  State<_WhichPassword> createState() => _WhichPasswordState();
}

class _WhichPasswordState extends State<_WhichPassword> {
  final _typed = PasswordTyped();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _open() => unawaited(_typed.tryWith(widget.open));

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    return ListenableBuilder(
      listenable: _typed,
      builder: (context, _) => _Page(
        scroll: widget.scroll,
        isTyping: true,
        title: needPassword(files.length),
        about: PasswordField.about,
        bar: [
          Button('Open', onPressed: _typed.canTry ? _open : null),
          Button(_dont(files.length), isQuiet: true, onPressed: widget.onLeftOut),
        ],
        children: [
          _Names([for (final file in files) file.name]),
          PasswordField(_typed, onSubmitted: _open),
        ],
      ),
    );
  }
}

class _WhichLayout extends StatefulWidget {
  const _WhichLayout(
    this.asked, {
    required this.scroll,
    required this.onSaid,
    required this.onLeftOut,
    super.key,
  });
  final LayoutAsked asked;
  final ScrollController scroll;

  /// See [PhoneImports.sayLayout].
  final ValueChanged<Labels> onSaid;
  final VoidCallback onLeftOut;

  @override
  State<_WhichLayout> createState() => _WhichLayoutState();
}

class _WhichLayoutState extends State<_WhichLayout> {
  late final _said = LayoutSaid(widget.asked);

  @override
  void dispose() {
    _said.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _said,
    builder: (context, _) => AmountsHere(
      what: 'question',
      builder: (context) => LedgerBuilder(
        query: LayoutShownQuery(
          widget.asked,
          _said.answer,
          today: App.of(context).today,
          isExact: AmountsHere.areShown(context),
        ),
        builder: (context, shown) {
          final labels = _said.labelsOf(shown), asked = widget.asked;
          return _Page(
            scroll: widget.scroll,
            isTyping: true,
            title: asked.question,
            about: LayoutDetails.about,
            bar: [
              Button(
                addThem(asked),
                onPressed: labels == null ? null : () => widget.onSaid(labels),
              ),
              Button(
                'No',
                says: 'No, ${_dont(asked.files.length).toLowerCase()}',
                isQuiet: true,
                onPressed: widget.onLeftOut,
              ),
            ],
            children: [_Names(asked.names), LayoutDetails(_said, shown)],
          );
        },
      ),
    ),
  );
}

/// Asks what the person calls an account that isn't in the ledger yet.
class _Naming extends StatefulWidget {
  const _Naming(this.bank);
  final String bank;

  @override
  State<_Naming> createState() => _NamingState();
}

class _NamingState extends State<_Naming> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _done() {
    final name = _typed.text.trim();
    if (AccountAsked.isName(name)) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      phoneEdge,
      22,
      phoneEdge,
      18 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('What do you call this account?', style: Type.question),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Input(
            label: 'What you call this account',
            hint: 'Its name, such as Mei or Savings',
            controller: _typed,
            autofocus: true,
            corrects: false,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _done(),
          ),
        ),
        Button('Add to this account', onPressed: AccountAsked.isName(_typed.text) ? _done : null),
      ],
    ),
  );
}

/// What came of it, for the ledger on screen and for others.
class _Result extends StatelessWidget {
  const _Result(this.imports, this.result, this.scroll);
  final PhoneImports imports;
  final ImportEnded result;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), report = result.report;
    return LedgerBuilder(
      query: AccountsInFilesQuery(report?.fileIds ?? const [], today: app.today),
      builder: (context, accounts) => LedgerBuilder(
        query: const NotInQuery(),
        builder: (context, notIn) => LedgerBuilder(
          query: QuestionsInFilesQuery(report?.fileIds ?? const []),
          // It takes a moment longer in a long ledger.
          waiting: _page(context, accounts, notIn, null),
          builder: (context, questions) => _page(context, accounts, notIn, questions),
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    List<AccountInFiles>? accounts,
    List<NotIn> notIn,
    QuestionsAbout? questions,
  ) {
    final ImportEnded(:report, :troubles) = result;
    // Nothing went there if its account wasn't said.
    final saved = [
      for (final of in result.saved)
        if (!of.report.isEmpty) of,
    ];
    final places = App.of(context).places;
    final (:title, :about) = switch ((report, saved)) {
      _ when accounts == null => (title: 'It was taken back', about: 'Nothing of it is left here.'),
      // Then the others are what it is about.
      (null || ImportReport(taken: []), [final only]) => (
        title: 'Added to ${only.ledger.title}',
        about: _inOneLine(only),
      ),
      (null || ImportReport(taken: []), [_, ...]) => (
        title: 'Added to ${counted(saved.length, 'ledger')}',
        about: '',
      ),
      (null, _) => (title: 'Nothing was added', about: troubles.isEmpty ? '' : 'Try it again.'),
      (final report?, _) => importInShort(report, accounts, missed: report.missedAmong(notIn)),
    };
    final isRead = accounts != null && (report?.taken.isNotEmpty ?? false);
    final count = questions?.count ?? 0;
    // Those of the import before too, because they are still missing.
    final unread = [
      for (final of in notIn)
        if (accounts != null && of.why == WhyNotIn.unread) of,
    ];
    final canTakeBack =
        accounts != null &&
        ((report?.batches.isNotEmpty ?? false) || saved.any((of) => of.report.batches.isNotEmpty));
    final isNothing = !isRead && saved.isEmpty && accounts != null;
    return _Page(
      scroll: scroll,
      title: title,
      about: about,
      bar: [
        if (isNothing)
          Button('Choose other files', onPressed: () => unawaited(imports.choose()))
        else if (isRead && count > 0)
          Button(
            'Review ${counted(count, 'question')}',
            onPressed: () => places.replace(questions!.place!),
          )
        // Nothing may move under a finger once the questions are known.
        else if (isRead && questions == null)
          const SizedBox.shrink(),
        Button(
          'Done',
          isQuiet: isNothing || isRead && (questions == null || count > 0),
          onPressed: imports.done,
        ),
      ],
      children: [
        if (isRead) ...[
          const SizedBox(height: 18),
          for (final account in _worstFirst(accounts))
            _Account(account, isOnly: accounts.length == 1),
          for (final FileTaken(:name, :notes) in report!.taken)
            if (notes.isNotEmpty) _Said('To look at in $name', [notes.join('\n')]),
        ],
        for (final only in saved)
          if (isRead || saved.length > 1)
            _Said('Added to ${only.ledger.title}', [_inOneLine(only)], child: _open(context, only))
          else
            Padding(padding: const EdgeInsets.only(top: 14), child: _open(context, only)),
        if (troubles.isNotEmpty) _Said('Not added', troubles),
        if (imports.failed > 0)
          _Said(counted(imports.failed, 'more file'), const [
            'The other app didn’t hand it over. Save it on your phone, and choose it from there.',
          ], isTrouble: true),
        if (report != null)
          for (final file in report.left)
            if (!file.isUnread) _Said(file.name, [file.why(canLabelHere: false)], isTrouble: true),
        if (unread.isNotEmpty) ...[
          const SizedBox(height: 18),
          Semantics(header: true, child: Text('Not in yet', style: Type.heading)),
          NotInList(unread, onAdd: () => unawaited(imports.choose())),
        ],
        for (final SavedBeside(:report) in saved)
          for (final file in report.left)
            _Said(file.name, [file.why(canLabelHere: false)], isTrouble: true),
        if (isRead || saved.isNotEmpty) _ToTheComputer(isElsewhere: saved.isNotEmpty),
        if (canTakeBack)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextLink(
              'Take it back',
              isAlone: true,
              onPressed: () => unawaited(imports.takeBack()),
            ),
          ),
      ],
    );
  }

  static List<AccountInFiles> _worstFirst(List<AccountInFiles> accounts) => [
    ...accounts.where((account) => account.needsYou),
    ...accounts.where((account) => !account.needsYou),
  ];

  static String _inOneLine(SavedBeside saved) {
    final (:title, :about) = importInShort(saved.report, saved.accounts);
    return '$title. $about';
  }

  Widget _open(BuildContext context, SavedBeside saved) => Align(
    alignment: Alignment.centerLeft,
    child: TextLink(
      'Open ${saved.ledger.title}',
      sign: Glyph.forward,
      isAlone: true,
      onPressed: () => unawaited(_switch(context, saved.ledger)),
    ),
  );

  static Future<void> _switch(BuildContext context, NamedLedger ledger) async {
    final App(:phones, :toasts) = App.of(context);
    try {
      await phones!.switchTo(ledger.id);
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    }
  }
}

/// An account in the files, with its months. It opens the file that needs a look, or the newest.
class _Account extends StatelessWidget {
  const _Account(this.account, {required this.isOnly});
  final AccountInFiles account;

  /// Then the page is about it, and its name is there already.
  final bool isOnly;

  @override
  Widget build(BuildContext context) {
    final AccountInFiles(:title, :result, :months, :needsYou, :toLookAt) = account;
    final tones = context.tones;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onPressed: () => App.of(context).places.open(FilesPlace(fileId: toLookAt)),
        label: '$title, $result. Opens the file',
        radius: 12,
        builder: (context, _) => Panel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                spacing: 10,
                children: [
                  StateMark(
                    needsYou
                        ? FileState.missing
                        : result == 'All proven'
                        ? FileState.proven
                        : FileState.unproven,
                    size: 22,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isOnly) Text(title, style: Type.strong),
                        Text(
                          result,
                          style: isOnly
                              ? Type.name
                              : TextStyle(color: needsYou ? tones.gap : tones.ink2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              LabelledRibbon(months),
            ],
          ),
        ),
      ),
    );
  }
}

/// Something about a file or a ledger, under a name of its own.
class _Said extends StatelessWidget {
  const _Said(this.title, this.texts, {this.child, this.isTrouble = false});
  final String title;
  final List<String> texts;
  final Widget? child;
  final bool isTrouble;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isTrouble) Text('Not read', style: Type.small.copyWith(color: context.tones.gap)),
              Text(title, style: Type.strong),
              for (final text in texts) Text(text, style: TextStyle(color: context.tones.ink2)),
            ],
          ),
        ),
        ?child,
      ],
    ),
  );
}

/// Whether the Mac has the files too, which is where they were always imported.
class _ToTheComputer extends StatelessWidget {
  const _ToTheComputer({required this.isElsewhere});

  /// Whether some went to a ledger that isn't on screen. How far that is can't be seen from here.
  final bool isElsewhere;

  @override
  Widget build(BuildContext context) {
    final sync = App.of(context).sync;
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => !sync.isPaired || sync.isRemoved || sync.trouble != null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                isElsewhere
                    ? 'It goes to your computer with the next sync.'
                    : !sync.sendsFiles
                    ? 'Your computer has it too.'
                    : sync.isAway
                    ? 'Your computer gets it the next time Pursefolk is open there and both are on '
                          'the same Wi-Fi.'
                    : 'It is on its way to your computer.',
                style: TextStyle(color: context.tones.ink2),
              ),
            ),
    );
  }
}
