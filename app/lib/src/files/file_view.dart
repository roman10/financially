import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../accounts/debts_line.dart';
import '../accounts/owners_line.dart';
import '../screen.dart';
import 'pages_view.dart';
import 'proof_view.dart';
import 'row_list.dart';
import 'table_view.dart';

/// A file beside the rows that were read from it, and whether they add up.
class FileView extends StatefulWidget {
  const FileView(this.file, {required this.line, required this.isNarrow, super.key});
  final FileShown file;

  /// What is chosen, see [FilesPlace.line].
  final int? line;

  /// Whether the rows have to go below the file, and not beside it.
  final bool isNarrow;

  @override
  State<FileView> createState() => _FileViewState();
}

class _FileViewState extends State<FileView> {
  /// Which of several rows on the chosen line.
  String? _rowId;
  bool _isEnlarged = false;

  FileRow? get _row {
    final line = widget.line;
    if (line == null) return null;
    final fits = widget.file.rows.where((row) => row.line <= line && line <= row.endLine);
    return fits.where((row) => row.id == _rowId).firstOrNull ?? fits.firstOrNull;
  }

  void _choose(int line, [String? rowId]) {
    setState(() => _rowId = rowId);
    App.of(context).places.replace(FilesPlace(fileId: widget.file.id, line: line));
  }

  /// The account that the proof is for: that of the chosen row, or the one to look at first.
  FilePart? _partOf(FileRow? row) {
    final parts = widget.file.parts;
    if (parts.isEmpty || widget.file.kind == 'Beancount') return null;
    if (row != null) return parts.firstWhere((part) => part.rows.contains(row));
    return parts.reduce((a, b) => b.state.index > a.state.index ? b : a);
  }

  @override
  Widget build(BuildContext context) {
    final FileView(:file, :line, :isNarrow) = widget;
    final row = _row;
    final chosen = row != null
        ? (row.line, row.endLine)
        : line != null
        ? (line, line)
        : null;
    final toLookAt = {
      for (final note in file.notes)
        if (note.isUnread) ?note.line,
      for (final part in file.parts) ?part.missingLine?.line,
    };
    final source = ColoredBox(
      color: context.tones.ground,
      child: Column(
        children: [
          _About(
            file,
            isEnlarged: _isEnlarged,
            onEnlarge: switch (file.source) {
              PagesSource() || TableSource() => () => setState(() => _isEnlarged = !_isEnlarged),
              TextSource() || NoSource() => null,
            },
          ),
          Expanded(
            child: switch (file.source) {
              final PagesSource source => CoveredFile(
                key: ValueKey(file.id),
                child: PagesView(
                  source,
                  fileId: file.id,
                  rows: [...file.rows],
                  chosen: chosen,
                  toLookAt: toLookAt,
                  isEnlarged: _isEnlarged,
                  onChoose: _choose,
                ),
              ),
              NoSource() => EmptyState(
                title: 'This file isn’t on this ${ThisDevice.name}',
                text: 'Another device imported it. Import it here too to see it beside its rows.',
              ),
              final source => CoveredFile(
                key: ValueKey(file.id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      boxShadow: [
                        BoxShadow(color: Tones.shadow, offset: Offset(0, 1), blurRadius: 3),
                      ],
                    ),
                    child: LinesView(
                      source,
                      rows: [...file.rows],
                      chosen: chosen,
                      toLookAt: toLookAt,
                      isEnlarged: _isEnlarged,
                      onChoose: _choose,
                    ),
                  ),
                ),
              ),
            },
          ),
        ],
      ),
    );
    final part = _partOf(row);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RowsHead(file, row: row),
        if (part != null)
          if (part.account case final account?) _Owned(account, name: part.title),
        Expanded(
          child: RowList(
            file,
            chosen: row?.id,
            // Whoever comes to see one line goes on from there.
            autofocus: line != null,
            onChoose: (row) => _choose(row.line, row.id),
          ),
        ),
        if (file.notes.isNotEmpty) _Notes(file.notes, onChoose: _choose),
        if (part != null) ...[
          const Rule(),
          if (file.parts.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: Text(part.title, style: Type.label),
            ),
          if (part.account case final account?) ...[
            DebtsLine(account, padding: const EdgeInsets.fromLTRB(18, 12, 18, 0)),
          ],
          ProofView(part, unread: file.notes.where((note) => note.isUnread).length),
        ],
      ],
    );
    return isNarrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: source),
              const Rule(),
              Expanded(flex: 6, child: rows),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: source),
              const Rule.upright(),
              SizedBox(width: 440, child: rows),
            ],
          );
  }
}

/// Above the file, and above its rows beside it.
const _headHeight = 42.0;

/// The name of the file, and what can be done with it.
class _About extends StatelessWidget {
  const _About(this.file, {required this.isEnlarged, required this.onEnlarge});
  final FileShown file;
  final bool isEnlarged;
  final VoidCallback? onEnlarge;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Container(
      height: _headHeight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        spacing: 16,
        children: [
          Expanded(
            child: Tooltip(
              message: file.name,
              excludeFromSemantics: true,
              child: Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Type.small.copyWith(color: tones.ink2),
              ),
            ),
          ),
          if (onEnlarge != null)
            TextLink(
              isEnlarged ? 'Fit' : 'Enlarge',
              label: isEnlarged ? 'Make the file fit' : 'Enlarge the file',
              style: Type.small,
              onPressed: onEnlarge,
            ),
          if (file.canShare)
            TextLink(
              'Share this format',
              sign: Glyph.forward,
              style: Type.small,
              onPressed: () =>
                  App.of(context).places.open(FilesPlace(fileId: file.id, isToShare: true)),
            ),
          // It can have brought other files too.
          if (file.imported case (:final batchId, label: final made))
            Tooltip(
              message: 'Takes back “${hideAmountsIn(made)}”',
              excludeFromSemantics: true,
              child: TextLink(
                'Take back import',
                label: 'Take back “${hideAmountsIn(made)}”',
                style: Type.small,
                onPressed: () => unawaited(App.of(context).ledger.change(TakeBack(batchId))),
              ),
            ),
        ],
      ),
    );
  }
}

class _RowsHead extends StatelessWidget {
  const _RowsHead(this.file, {required this.row});
  final FileShown file;
  final FileRow? row;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), entry = row?.entryId;
    return Container(
      height: _headHeight,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(counted(file.rows.length, 'row'), style: Type.heading),
          ),
          Expanded(
            child: Text(
              file.elsewhere == 0
                  ? ''
                  : '${counted(file.elsewhere, 'is', 'are')} in another file too',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Type.small.copyWith(color: context.tones.ink3),
            ),
          ),
          if (entry != null)
            TextLink(
              'Show in Transactions',
              sign: Glyph.forward,
              onPressed: () => app.places.open(TransactionsPlace(entryId: entry)),
            ),
        ],
      ),
    );
  }
}

/// The account that the rows are of, and whose it is. In a file about several it is that of the
/// chosen row.
class _Owned extends StatelessWidget {
  const _Owned(this.account, {required this.name});
  final String account, name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: Type.label),
        OwnersLine(account),
      ],
    ),
  );
}

/// What the reader of the file has to say. A line that wasn't read can be chosen, to see it there.
class _Notes extends StatelessWidget {
  const _Notes(this.notes, {required this.onChoose});
  final List<FileNote> notes;
  final void Function(int line) onChoose;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Rule(),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 112),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            children: [
              for (final (:line, :message, :isUnread) in [
                ...notes.where((note) => note.isUnread),
                ...notes.where((note) => !note.isUnread),
              ])
                if (line == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(hideAmountsIn(message), style: TextStyle(color: tones.ink2)),
                  )
                else
                  ListRow(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    onPressed: () => onChoose(line),
                    child: Text(
                      message.startsWith('On page')
                          ? hideAmountsIn(message)
                          : 'Line $line: ${hideAmountsIn(message)}',
                      style: TextStyle(color: isUnread ? tones.gap : tones.ink2),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
