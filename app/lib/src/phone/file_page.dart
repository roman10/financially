import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/pages_view.dart';
import '../files/table_view.dart';
import '../screen.dart';
import 'phone_page.dart';
import 'trouble.dart';

/// A bank file with one line marked. It comes from the Mac when somebody opens it here for the first
/// time, and then it stays.
class FilePage extends StatefulWidget {
  const FilePage(this.place, {super.key});
  final FilesPlace place;

  @override
  State<FilePage> createState() => _FilePageState();
}

class _FilePageState extends State<FilePage> {
  FileShown? _file;
  Trouble? _trouble;
  bool _isWaiting = true;

  /// The rows that [_file] was read as, which the views want to be the same each time.
  List<FileRow> _rows = const [];

  /// Whether the amounts in [_rows] are hidden. Null before the first question.
  bool? _areHidden;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final areHidden = Safety.watch(context).hidesAmounts;
    if (areHidden == _areHidden) return;
    _areHidden = areHidden;
    unawaited(_open());
  }

  Future<void> _open() async {
    final App(:ledger, :sync) = App.of(context);
    final id = widget.place.fileId!;
    setState(() {
      _isWaiting = true;
      _trouble = null;
    });
    Trouble? trouble;
    FileShown? file;
    try {
      file = await ledger.ask(FileQuery(id));
      if (file?.source is NoSource) {
        // Its name can be shown meanwhile.
        if (mounted) setState(() => _file = file);
        trouble = await sync?.fetchFile(id) ?? (sync == null ? noFileTrouble : null);
        if (trouble == null) file = await ledger.ask(FileQuery(id));
      }
    } on LedgerTrouble catch (e) {
      trouble = (text: e.message, fix: null);
    }
    if (!mounted) return;
    setState(() {
      _file = file ?? _file;
      _rows = [...?_file?.rows];
      _trouble = trouble;
      _isWaiting = false;
    });
  }

  void _choose(int line) {
    final entry = _rows
        .where((row) => row.line <= line && line <= row.endLine && row.entryId != null)
        .firstOrNull;
    if (entry != null) App.of(context).places.open(TransactionsPlace(entryId: entry.entryId));
  }

  @override
  Widget build(BuildContext context) =>
      PhonePage(title: _file?.title ?? '', child: _content(context));

  Widget _content(BuildContext context) {
    final file = _file, line = widget.place.line;
    if (_trouble case final trouble?) {
      return EmptyState(
        title: 'This file isn’t on this phone yet',
        text: trouble.text,
        action: Button('Try again', onPressed: () => unawaited(_open())),
      );
    }
    if (_isWaiting) {
      return file?.source is NoSource
          ? const EmptyState(title: 'Getting the file from your computer…')
          : const SizedBox.shrink();
    }
    if (file == null) return const EmptyState(title: 'This file isn’t in the ledger any more');
    final row = _rows
        .where((row) => line != null && row.line <= line && line <= row.endLine)
        .firstOrNull;
    final chosen = row != null
        ? (row.line, row.endLine)
        : line != null
        ? (line, line)
        : null;
    return ColoredBox(
      color: context.tones.ground,
      child: switch (file.source) {
        NoSource() => EmptyState(title: 'This file can’t be shown', text: file.name),
        // Fingers can make a page larger.
        final PagesSource source => CoveredFile(
          child: InteractiveViewer(
            maxScale: 5,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: PagesView(
                source,
                fileId: file.id,
                rows: _rows,
                chosen: chosen,
                toLookAt: const {},
                isEnlarged: false,
                onChoose: _choose,
              ),
            ),
          ),
        ),
        final source => CoveredFile(
          child: Padding(
            padding: const EdgeInsets.all(12),
            // Its lines are all of one height.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: LinesView(
                source,
                rows: _rows,
                chosen: chosen,
                toLookAt: const {},
                isEnlarged: true,
                onChoose: _choose,
              ),
            ),
          ),
        ),
      },
    );
  }
}
