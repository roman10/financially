import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'key_list.dart';
import 'state_mark.dart';

/// All files: first those that need somebody, and then the rest by month.
class FileList extends StatelessWidget {
  const FileList(this.files, {required this.chosen, required this.autofocus, super.key});
  final List<FileInList> files;

  /// The id of the file on screen.
  final String? chosen;
  final bool autofocus;

  /// The id of the row that stands for what the last import couldn't read.
  static const _notRead = 'not read';

  /// The same for what the person left out.
  static const _leftOut = 'left out';

  /// In the order of the list.
  static List<FileInList> inOrder(List<FileInList> files) => [
    ...files.where((file) => file.state.needsYou),
    ...files.where((file) => !file.state.needsYou),
  ];

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), imports = Imports.of(context);
    return LedgerBuilder(
      query: const NotInQuery(),
      builder: (context, waiting) {
        final notIn = countOfFiles(waiting);
        return LedgerBuilder(
          query: const LeftOutQuery(),
          builder: (context, leftOut) => ListenableBuilder(
            listenable: imports,
            builder: (context, _) {
              final left = _leftIn(imports.report, waiting);
              return KeyList(
                key: const PageStorageKey('files'),
                label: 'Files',
                autofocus: autofocus,
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
                chosen: chosen,
                items: _items(
                  context,
                  app.today,
                  left > 0 ? left : notIn,
                  isLast: left > 0,
                  leftOut: countOfFiles(leftOut),
                ),
                onChoose: (id) {
                  if (id == _leftOut) {
                    app.places.open(const FilesPlace(isNotIn: true));
                  } else if (id == _notRead) {
                    // The page about the last import has the others too.
                    if (left > 0) imports.openReport();
                    app.places.open(FilesPlace(isNotIn: left == 0));
                  } else {
                    app.places.replace(FilesPlace(fileId: id));
                  }
                },
              );
            },
          ),
        );
      },
    );
  }

  /// How many files of [report] nothing was taken from. Those that were left out don't count, nor those
  /// that are in by now.
  static int _leftIn(ImportReport? report, List<NotIn> waiting) => report == null
      ? 0
      : report.left.where((file) => !file.isMissed).length + report.missedAmong(waiting);

  /// [notRead] is how many files nothing was taken from, in the last import or in any before it.
  List<KeyItem> _items(
    BuildContext context,
    Day today,
    int notRead, {
    required bool isLast,
    required int leftOut,
  }) {
    final why = isLast
        ? 'couldn’t be read'
        : notRead == 1
        ? 'isn’t in yet'
        : 'aren’t in yet';
    final needsYou = [
      if (notRead > 0)
        _row(
          _notRead,
          state: null,
          title: counted(notRead, 'file'),
          detail: why,
          label: '${counted(notRead, 'file')} $why',
        ),
      for (final file in files)
        if (file.state.needsYou) _file(file, today),
    ];
    final items = <KeyItem>[
      if (needsYou.isNotEmpty) ...[_heading('Needs you', isFirst: true), ...needsYou],
    ];
    String? group;
    for (final file in files) {
      if (file.state.needsYou) continue;
      final month = file.month?.near(today) ?? 'Without a date';
      if (month != group) items.add(_heading(month, isFirst: items.isEmpty));
      group = month;
      items.add(_file(file, today));
    }
    if (leftOut > 0) {
      items.addAll([
        _heading('Not counted', isFirst: items.isEmpty),
        _row(
          _leftOut,
          state: FileState.unproven,
          title: counted(leftOut, 'file'),
          detail: 'left out',
          label: '${counted(leftOut, 'file')} left out',
        ),
      ]);
    }
    return items;
  }

  static KeyHeading _heading(String text, {required bool isFirst}) => KeyHeading(
    isFirst ? 28 : 40,
    Align(alignment: Alignment.bottomLeft, child: GroupLabel(text)),
  );

  static KeyRow _file(FileInList file, Day today) => _row(
    file.id,
    state: file.state,
    title: file.title,
    detail: file.detail(today),
    label: file.said(today),
  );

  static KeyRow _row(
    String id, {
    required FileState? state,
    required String title,
    required String detail,
    required String label,
  }) => KeyRow(
    52,
    id: id,
    label: label,
    builder: (context, isChosen) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Row(
        spacing: 9,
        children: [
          StateMark(state),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.label),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.small.copyWith(
                    color: state?.needsYou ?? true ? context.tones.gap : context.tones.ink2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
