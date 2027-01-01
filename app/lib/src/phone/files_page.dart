import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/file_list.dart';
import '../files/not_in_list.dart';
import '../files/ribbon.dart';
import '../files/state_mark.dart';
import '../screen.dart';
import 'phone_imports.dart';
import 'phone_page.dart';
import 'sync_line.dart';

/// The bank files in the ledger: which aren't in yet, which are missing, and then those that are here.
/// More can be added at the top.
class FilesPage extends StatelessWidget {
  const FilesPage({super.key});

  static const _edge = EdgeInsets.symmetric(horizontal: phoneEdge);

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return PhonePage(
      title: 'Files',
      child: PullToSync(
        child: LedgerBuilder(
          query: MissingFilesQuery(today: today),
          builder: (context, missing) => LedgerBuilder(
            query: const NotInQuery(),
            builder: (context, notIn) => LedgerBuilder(
              query: const FilesQuery(),
              builder: (context, files) => LedgerBuilder(
                query: const LeftOutQuery(),
                builder: (context, leftOut) =>
                    _list(context, notIn, leftOut, missing, files, today),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    List<NotIn> notIn,
    List<NotIn> leftOut,
    List<MissingFiles> missing,
    List<FileInList> files,
    Day today,
  ) {
    // Only those in sight are made, because there can be hundreds.
    final rows = <Widget Function()>[
      () => const _Add(),
      if (notIn.isNotEmpty) ...[
        () => const _Heading('Not in yet'),
        () => Padding(
          padding: _edge,
          child: NotInList(notIn, onAdd: () => unawaited(PhoneImports.of(context).choose())),
        ),
      ],
      if (missing.isNotEmpty) () => const _Heading('Missing'),
      for (final of in missing) () => _Missing(of),
    ];
    String? group;
    for (final file in FileList.inOrder(files)) {
      final of = file.state.needsYou ? 'Needs you' : file.month?.near(today) ?? 'Without a date';
      if (of != group) rows.add(() => _Heading(of));
      group = of;
      rows.add(() => _File(file, today));
    }
    if (leftOut.isNotEmpty) {
      rows.addAll([
        () => const _Heading('Left out'),
        () => Padding(padding: _edge, child: LeftOutList(leftOut)),
      ]);
    }
    return ListView.builder(
      key: const PageStorageKey('files'),
      physics: pullable,
      padding: EdgeInsets.only(top: 6, bottom: pageEnd(context)),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i](),
    );
  }
}

class _Add extends StatelessWidget {
  const _Add();

  @override
  Widget build(BuildContext context) => Padding(
    padding: FilesPage._edge,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Button('Choose files', onPressed: () => unawaited(PhoneImports.of(context).choose())),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'PDF, CSV or Excel files from your bank, several at once if you like. Or tap Share in your '
            'bank’s app and choose Pursefolk.',
            style: TextStyle(color: context.tones.ink2),
          ),
        ),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: FilesPage._edge.copyWith(top: 24, bottom: 4),
    child: Semantics(header: true, child: Text(text, style: Type.heading)),
  );
}

/// An account with months that no file is about. It opens the account.
class _Missing extends StatelessWidget {
  const _Missing(this.missing);
  final MissingFiles missing;

  @override
  Widget build(BuildContext context) {
    final MissingFiles(:account, :title, :months, :span) = missing;
    return _Row(
      onPressed: () => App.of(context).places.open(AccountsPlace(account: account)),
      label: '$title, no file $span',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Type.name),
          Text('No file $span', style: Type.small.copyWith(color: context.tones.ink2)),
          Padding(padding: const EdgeInsets.only(top: 7), child: LabelledRibbon(months)),
        ],
      ),
    );
  }
}

class _File extends StatelessWidget {
  const _File(this.file, this.today);
  final FileInList file;
  final Day today;

  @override
  Widget build(BuildContext context) => _Row(
    onPressed: () => App.of(context).places.open(FilesPlace(fileId: file.id)),
    label: file.said(today),
    child: Row(
      spacing: 12,
      children: [
        StateMark(file.state, size: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(file.title, style: Type.name),
              Text(
                file.detail(today),
                style: Type.small.copyWith(
                  color: file.state.needsYou ? context.tones.gap : context.tones.ink2,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.onPressed, required this.label, required this.child});
  final VoidCallback onPressed;
  final String label;
  final Widget child;

  static const _inner = 10.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: phoneEdge - _inner),
    child: ListRow(
      padding: const EdgeInsets.symmetric(horizontal: _inner, vertical: 10),
      onPressed: onPressed,
      label: label,
      child: child,
    ),
  );
}
