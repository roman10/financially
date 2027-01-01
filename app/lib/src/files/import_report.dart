import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../safety/allow.dart';
import '../screen.dart';
import '../shell/window.dart';
import 'account_question.dart';
import 'import_progress.dart';
import 'layout_question.dart';
import 'not_in_list.dart';
import 'password_question.dart';
import 'ribbon.dart';
import 'state_mark.dart';
import 'take_files.dart';

/// What came of an import: the accounts in the files and whether they add up, and what couldn’t be
/// read. It always has a way on, also if nothing was read and the sidebar is still empty.
class ImportResultPage extends StatelessWidget {
  const ImportResultPage(this.report, {required this.instead, super.key});
  final ImportReport report;

  /// Once the import was taken back.
  final Widget instead;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), imports = Imports.of(context);
    void leaveFor(Place place) {
      app.places.open(place);
      imports.closeReport();
    }

    Widget page(List<AccountInFiles> accounts, List<NotIn> waiting) {
      final missed = report.taken.isEmpty ? 0 : report.missedAmong(waiting);
      final left = [...report.left.where((file) => !file.isUnread)];
      // The others that are asked about are on this page already.
      final here = {for (final file in left) ?file.id};
      final notIn = [
        for (final of in waiting)
          if (of.why == WhyNotIn.unread || !report.isAsking) ?of.without(here),
      ];
      // What is asked for comes before looking at the rest.
      final isAsked = report.layouts.isNotEmpty || notIn.any((of) => of.instead != null);
      final about = [
        report.about,
        if (missed > 0) ...[untilAllAreIn(missed), 'Overview will remind you.'],
      ].join(' ').trim();
      return BelowWindowButtons(
        child: ListView(
          key: const PageStorageKey('import'),
          padding: const EdgeInsets.fromLTRB(40, 40, 40, 80),
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(report.title(accounts.length, missed: missed), style: Type.large),
            ),
            if (missed > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  // The title says it already.
                  child: ExcludeSemantics(
                    child: PartBar(1 - missed / (missed + report.taken.length + report.elsewhere)),
                  ),
                ),
              ),
            if (about.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(about, style: type(14, color: context.tones.ink2)),
              ),
            if (accounts.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 26), child: _Accounts(accounts)),
            if (report.locked.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: PasswordQuestion(
                  report.locked,
                  hasTitle: report.taken.isNotEmpty,
                  key: ObjectKey(report),
                ),
              ),
            if (report.asked.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: AccountQuestions(
                  report.asked,
                  hasTitle: report.taken.isNotEmpty || report.locked.isNotEmpty,
                  key: ObjectKey(report),
                ),
              ),
            for (final (i, layout) in report.layouts.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: LayoutQuestion(
                  layout,
                  hasTitle:
                      i > 0 ||
                      report.layouts.length > 1 ||
                      report.taken.isNotEmpty ||
                      report.locked.isNotEmpty ||
                      report.asked.isNotEmpty,
                  isFirst: i == 0 && report.locked.isEmpty && report.asked.isEmpty,
                  onColumns: (labels) =>
                      leaveFor(FilesPlace(toLabel: layout.tables[layout.from], guessed: labels)),
                  key: ObjectKey(layout),
                ),
              ),
            for (final file in report.taken)
              if (file.notes.isNotEmpty)
                _Left('To look at in ${file.name}', [
                  for (final note in file.notes)
                    (name: null, text: hideAmountsIn(note), action: null),
                ]),
            if (notIn.isNotEmpty) ...[
              const SizedBox(height: 30),
              Semantics(header: true, child: Text('Not in yet', style: Type.heading)),
              NotInList(notIn, onAdd: () => unawaited(chooseFiles(app))),
            ],
            if (left.isNotEmpty)
              _Left('${counted(left.length, 'file')} not read', [
                for (final file in left)
                  (
                    name: file.name,
                    text: file.why(canLabelHere: true),
                    action: file.canLabel
                        ? Button(
                            'Label the columns',
                            isQuiet: true,
                            onPressed: () => leaveFor(FilesPlace(toLabel: file.table)),
                          )
                        : null,
                  ),
              ]),
            const SizedBox(height: 28),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (report.taken.isEmpty && report.isAsking)
                  Button('Not now', isQuiet: true, onPressed: imports.closeReport)
                else if (report.taken.isEmpty) ...[
                  Button(
                    'Choose other files',
                    autofocus: true,
                    onPressed: () => unawaited(chooseFiles(app)),
                  ),
                  Button('Close', isQuiet: true, onPressed: imports.closeReport),
                ] else ...[
                  if (report.isFirst)
                    Button(
                      'Show my money',
                      isQuiet: isAsked,
                      autofocus: !isAsked,
                      onPressed: () => leaveFor(const OverviewPlace()),
                    )
                  else if (report.added > 0)
                    Button(
                      'Review what is new',
                      isQuiet: isAsked,
                      autofocus: !isAsked,
                      onPressed: () => leaveFor(const ReviewPlace()),
                    ),
                  Button('See the files', isQuiet: true, onPressed: imports.closeReport),
                  // From now on there is something to lose.
                  if (app.saveKey case final saveKey? when report.isFirst)
                    Button(
                      'Save recovery key…',
                      isQuiet: true,
                      onPressed: () => unawaited(saveKey()),
                    ),
                  if (report.isFirst && Safety.watch(context).mayOffer)
                    Button(
                      'Lock when I’m away…',
                      isQuiet: true,
                      onPressed: () =>
                          unawaited(changeLock(Safety.of(context), app.toasts, isOn: true)),
                    ),
                  if (report.batches.isNotEmpty)
                    Button(
                      'Take it back',
                      isQuiet: true,
                      onPressed: () => unawaited(imports.takeBack(report)),
                    ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    return LedgerBuilder(
      query: AccountsInFilesQuery(report.fileIds, today: app.today),
      builder: (context, accounts) => accounts == null
          ? instead
          : LedgerBuilder(
              query: const NotInQuery(),
              builder: (context, waiting) => page(accounts, waiting),
            ),
    );
  }
}

/// A row for each account. Each opens the file that needs a look, or the newest.
class _Accounts extends StatelessWidget {
  const _Accounts(this.accounts);
  final List<AccountInFiles> accounts;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, head = Type.group.copyWith(color: tones.ink3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: _Cells(
            title: Text('Account', style: head),
            files: Text('Files', style: head),
            months: Text(_period, style: head),
            result: Text('Result', style: head),
          ),
        ),
        const Rule(),
        for (final account in accounts) ...[
          ListRow(
            padding: EdgeInsets.zero,
            label:
                '${account.title}, ${counted(account.files, 'file')}, '
                '${account.rows.isEmpty ? '' : '${account.rows}, '}${account.result}'
                '${account.needsYou ? '. Opens the file to look at' : ''}',
            onPressed: () => App.of(context).places.open(FilesPlace(fileId: account.toLookAt)),
            child: _Cells(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Type.label,
                  ),
                  if (account.rows.isNotEmpty)
                    Text(
                      account.rows,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Type.small.copyWith(color: tones.ink2),
                    ),
                ],
              ),
              files: Text('${account.files}', style: TextStyle(color: tones.ink2)),
              months: Ribbon(account.months),
              result: Row(
                spacing: 8,
                children: [
                  StateMark(
                    account.needsYou
                        ? FileState.missing
                        : account.result == 'All proven'
                        ? FileState.proven
                        : FileState.unproven,
                    size: 16,
                  ),
                  Expanded(
                    child: Text(
                      account.result,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: account.needsYou ? tones.gap : tones.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Rule(),
        ],
      ],
    );
  }

  /// `Jan to Dec 2030`
  String get _period {
    if (accounts.first.months case [(final first, _), ..., (final last, _)]) {
      final year = first.first.start.year == last.first.start.year
          ? ''
          : ' ${first.first.start.year}';
      return '${first.short}$year to ${last.short} ${last.first.start.year}';
    }
    return 'Months';
  }
}

class _Cells extends StatelessWidget {
  const _Cells({
    required this.title,
    required this.files,
    required this.months,
    required this.result,
  });
  final Widget title, files, months, result;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    child: Row(
      spacing: 16,
      children: [
        Expanded(flex: 5, child: title),
        SizedBox(width: 44, child: files),
        Expanded(flex: 6, child: months),
        Expanded(flex: 5, child: result),
      ],
    ),
  );
}

/// Files or lines that something is said about.
class _Left extends StatelessWidget {
  const _Left(this.title, this.lines);
  final String title;

  /// [action] is a way to do something about it, such as labelling the columns of a file that no
  /// format fits.
  final List<({String? name, String text, Widget? action})> lines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 30),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: Type.heading)),
        const SizedBox(height: 6),
        for (final (:name, :text, :action) in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (name != null)
                        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Type.name),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Text(text, style: TextStyle(color: context.tones.ink2)),
                      ),
                    ],
                  ),
                ),
                if (action case final action?)
                  Padding(padding: const EdgeInsets.only(top: 8), child: action),
              ],
            ),
          ),
      ],
    ),
  );
}
