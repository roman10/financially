import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Says above the files that the app read some of them again by itself, until somebody has seen that.
class RereadStrip extends StatelessWidget {
  const RereadStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), tones = context.tones;
    return LedgerBuilder(
      query: const RereadQuery(),
      builder: (context, reread) => reread == null
          ? const SizedBox.shrink()
          : Column(
              children: [
                ColoredBox(
                  color: tones.sunk,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Sizes.edge, 8, Sizes.edge - 6, 8),
                    child: Row(
                      spacing: 16,
                      children: [
                        Expanded(child: Text(reread.text)),
                        TextLink(
                          'See what changed',
                          sign: Glyph.forward,
                          onPressed: () => app.places.open(const FilesPlace(isReread: true)),
                        ),
                        TextLink('Undo', onPressed: () => _undo(app, reread)),
                        Pressable(
                          onPressed: () => _dismiss(app, reread),
                          label: 'Dismiss',
                          builder: (context, state) => Padding(
                            padding: const EdgeInsets.all(6),
                            child: GlyphIcon(
                              Glyph.cross,
                              size: 13,
                              color: state.isHovered ? tones.ink : tones.ink2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Rule(),
              ],
            ),
    );
  }
}

void _undo(App app, Reread reread) => unawaited(app.ledger.change(TakeBack(reread.batchId)));
void _dismiss(App app, Reread reread) =>
    unawaited(app.ledger.change(DismissReread(reread.batchId)));

/// What is different in the files that the app read again by itself: each row as it was and as it is.
class RereadPage extends StatelessWidget {
  const RereadPage({required this.instead, super.key});

  /// Once somebody has seen it or took it back.
  final Widget instead;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const RereadQuery(),
    builder: (context, reread) {
      if (reread == null) return instead;
      return AmountsHere(what: 'page', builder: (context) => _changes(context, reread));
    },
  );

  Widget _changes(BuildContext context, Reread reread) {
    final app = App.of(context);
    // One for each line, because a new version can read thousands of rows in another way.
    final lines = <Widget Function()>[
      () => _Head(reread),
      for (final file in reread.files) ...[
        () => _FileHead(file),
        for (final row in file.rows) () => _RowLine(file, row),
      ],
    ];
    return Column(
      children: [
        TopBar(
          'What changed',
          children: [
            Button(
              'Undo',
              isQuiet: true,
              onPressed: () {
                app.places.replace(const FilesPlace());
                _undo(app, reread);
              },
            ),
            Button(
              'Done',
              autofocus: true,
              onPressed: () {
                app.places.replace(const FilesPlace());
                _dismiss(app, reread);
              },
            ),
          ],
        ),
        Expanded(
          child: ListView.builder(
            key: const PageStorageKey('reread'),
            padding: const EdgeInsets.fromLTRB(Sizes.edge - 8, 20, Sizes.edge - 8, 60),
            itemCount: lines.length,
            itemBuilder: (context, index) => lines[index](),
          ),
        ),
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.reread);
  final Reread reread;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(reread.text, style: TextStyle(color: context.tones.ink2)),
        const AmountsLink(padding: EdgeInsets.only(top: 8)),
      ],
    ),
  );
}

class _FileHead extends StatelessWidget {
  const _FileHead(this.file);
  final FileReread file;

  @override
  Widget build(BuildContext context) {
    final FileReread(:title, :name, :rows, :others) = file;
    final what = [
      if (title != name) name,
      if (!file.isThere) 'not in the ledger any more',
      if (file.addsUpNow) 'adds up now',
      if (others > 0)
        'other details of ${counted(others, 'row')} changed'
      else if (rows.isEmpty)
        'its rows are the same',
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 2),
      child: ListRow(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        label: [title, if (what.isNotEmpty) what].join(', '),
        onPressed: file.isThere
            ? () => App.of(context).places.open(FilesPlace(fileId: file.id))
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.heading),
            if (what.isNotEmpty) Text(what, style: Type.small.copyWith(color: context.tones.ink2)),
          ],
        ),
      ),
    );
  }
}

/// One row. It opens the file at its line, which is there too if no row is read from it any more.
class _RowLine extends StatelessWidget {
  const _RowLine(this.file, this.row);
  final FileReread file;
  final RowReread row;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final app = App.of(context), tones = context.tones, today = app.today;
    final (:before, :now) = row;
    final shown = (now ?? before)!;
    final kind = before == null
        ? 'New'
        : now == null
        ? 'Gone'
        : 'Changed';
    // Only what is different, so that it is seen at once.
    final was = before == null || now == null
        ? ''
        : [
            if (before.day != now.day) before.day.near(today),
            if (before.text != now.text)
              before.text.isEmpty ? 'without a text' : hideAmountsIn(before.text),
            if (before.money != now.money) before.money?.signed ?? 'without an amount',
          ].join(', ');
    final amount = shown.money?.signed ?? '', day = shown.day.near(today);
    return ListRow(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      label: [
        kind,
        day,
        hideAmountsIn(shown.text),
        amount,
        if (was.isNotEmpty) 'was $was',
      ].where((text) => text.isNotEmpty).join(', '),
      onPressed: file.isThere
          ? () => app.places.open(FilesPlace(fileId: file.id, line: shown.line))
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          SizedBox(
            width: 62,
            child: Text(kind, style: TextStyle(color: tones.ink2)),
          ),
          SizedBox(
            width: 84,
            child: Text(day, style: TextStyle(color: tones.ink3)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hideAmountsIn(shown.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: now == null ? Type.name.copyWith(color: tones.ink2) : Type.name,
                ),
                if (was.isNotEmpty)
                  Text(
                    'Was $was',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Type.small.copyWith(color: tones.ink2),
                  ),
              ],
            ),
          ),
          Text(amount, style: now == null ? Type.name.copyWith(color: tones.ink2) : Type.name),
        ],
      ),
    );
  }
}
