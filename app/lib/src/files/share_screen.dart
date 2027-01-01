import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../about/contact.dart';
import '../screen.dart';
import '../shell/open_link.dart';

/// The format that a person made for the file [fileId], with a made-up file to try it on. All of both
/// can be read before they are saved. The app sends nothing: the person does, if they want to.
///
/// Both are shown while amounts are hidden too, because every amount in them is made up.
///
/// The privacy policy says all this. The form on GitHub opens empty, in the browser. If the app sent
/// the files, or opened a page with them filled in, that wouldn't be true any more.
class ShareScreen extends StatelessWidget {
  const ShareScreen(this.fileId, {super.key});
  final String fileId;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TopBar(
        'Share this format',
        hint: 'The app sends nothing itself',
        hasEye: false,
        children: [
          Button(
            'Done',
            isQuiet: true,
            onPressed: () {
              final places = App.of(context).places;
              places.canGoBack ? places.back() : places.replace(FilesPlace(fileId: fileId));
            },
          ),
        ],
      ),
      Expanded(child: _Sharing(fileId, key: ValueKey(fileId))),
    ],
  );
}

class _Sharing extends StatefulWidget {
  const _Sharing(this.fileId, {super.key});
  final String fileId;

  @override
  State<_Sharing> createState() => _SharingState();
}

class _SharingState extends State<_Sharing> {
  /// The words that the person leaves out.
  final _without = <String>[];

  /// The folder that both files were saved in.
  String? _savedIn;

  void _turn(String word) => setState(() {
    if (!_without.remove(word)) _without.add(word);
    _savedIn = null;
  });

  /// Saves [shared] as it is on screen: made again, the sample would be another one.
  Future<void> _save(SharedFormat shared) async {
    final toasts = App.of(context).toasts;
    try {
      final folder = await getDirectoryPath(confirmButtonText: 'Save here');
      if (folder == null) return;
      final name = _freeName(folder, shared.name);
      File(p.join(folder, '$name.toml')).writeAsStringSync(shared.format);
      File(p.join(folder, '$name.csv')).writeAsStringSync(shared.sample);
      if (mounted) setState(() => _savedIn = folder);
      toasts.show('$name.toml and $name.csv are saved');
    } on Exception catch (e) {
      toasts.trouble(
        LedgerTrouble('The files weren’t saved. Choose another folder.', details: '$e'),
      );
    }
  }

  /// [name], with a number if there is such a file already, so that none is written over.
  static String _freeName(String folder, String name) {
    bool isFree(String name) => ['.toml', '.csv'].every(
      (end) =>
          FileSystemEntity.typeSync(p.join(folder, '$name$end')) == FileSystemEntityType.notFound,
    );
    if (isFree(name)) return name;
    for (var n = 2; ; n++) {
      if (isFree('$name-$n')) return '$name-$n';
    }
  }

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: ShareFormatQuery(widget.fileId, without: [..._without]),
    builder: (context, shared) {
      if (shared == null) {
        return const EmptyState(
          title: 'There is nothing to share',
          text: 'Only a format of your own for a CSV or Excel file can be shared.',
        );
      }
      final files = ColoredBox(
        color: context.tones.ground,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Expanded(child: _TextOf('The format', shared.format)),
              Expanded(child: _TextOf('The made-up file', shared.sample)),
            ],
          ),
        ),
      );
      final beside = _Beside(
        shared,
        without: _without,
        savedIn: _savedIn,
        onTurn: _turn,
        onSave: () => unawaited(_save(shared)),
      );
      return LayoutBuilder(
        builder: (context, box) => box.maxWidth < 900
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: files),
                  const Rule(),
                  Expanded(child: beside),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: files),
                  const Rule.upright(),
                  SizedBox(width: 420, child: beside),
                ],
              ),
      );
    },
  );
}

/// All of one of the files.
class _TextOf extends StatelessWidget {
  const _TextOf(this.title, this.text);
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final lines = text.trimRight().split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Semantics(header: true, child: Text(title, style: Type.label)),
        Expanded(
          child: BankPaper(
            child: ListView.builder(
              primary: false,
              itemCount: lines.length,
              itemBuilder: (context, i) =>
                  Text(lines[i], style: Type.code.copyWith(color: Tones.light.ink)),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the person has to know and to look at before they save the files.
class _Beside extends StatelessWidget {
  const _Beside(
    this.shared, {
    required this.without,
    required this.savedIn,
    required this.onTurn,
    required this.onSave,
  });
  final SharedFormat shared;
  final List<String> without;
  final String? savedIn;
  final ValueChanged<String> onTurn;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: context.tones.ink2, height: 1.35);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            children: [
              Semantics(header: true, child: Text('Read both files first', style: Type.heading)),
              const SizedBox(height: 6),
              Text(
                'The format says how to read a file from this bank. The made-up file has the same '
                'layout. Its amounts, account numbers, dates and words are replaced, but for the '
                'names of the columns, words that any bank uses and those in the format. It still '
                'shows how many rows there are, how many days are between them, and how long each '
                'word and amount is.',
                style: style,
              ),
              if (shared.words.isNotEmpty) ...[
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text('Is one of these a name?', style: Type.heading),
                ),
                const SizedBox(height: 6),
                Text(
                  'These words are from your bank’s file, and not every bank uses them. Leave out '
                  'any that says who you are. The others help to know the file again.',
                  style: style,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final word in shared.words)
                      Button(
                        without.contains(word) ? 'Put back “$word”' : 'Leave out “$word”',
                        isQuiet: true,
                        onPressed: () => onTurn(word),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text('What you send becomes public', style: Type.heading),
              ),
              const SizedBox(height: 6),
              Text(
                'Send both files with a form on GitHub, where anybody can see them with the name of '
                'your account there. Copies that others have made can’t be taken back. The form opens '
                'empty in your browser, and you paste both files into it.',
                style: style,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Button(
                    'Open the form',
                    isQuiet: true,
                    onPressed: () => unawaited(openLink(formatForm, App.of(context).toasts)),
                  ),
                  Button(
                    'Copy the address',
                    isQuiet: true,
                    onPressed: () {
                      unawaited(Clipboard.setData(ClipboardData(text: '$formatForm')));
                      App.of(context).toasts.show('The address is copied');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const Rule(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(switch ((shared.problem, savedIn)) {
                  (_?, _) when without.isNotEmpty =>
                    'Without these words the format can’t read the file. Put one back.',
                  (final problem?, _) => problem,
                  (null, final folder?) => 'Both files are in $folder.',
                  _ =>
                    'The format reads ${counted(shared.rows, 'row')} from the made-up file. '
                        'Nothing is sent when you save them.',
                }, style: Type.small.copyWith(color: context.tones.ink2, height: 1.35)),
              ),
              Button(
                'Save both files…',
                // What is on screen can still have a word that was just left out.
                onPressed: shared.problem == null && setEquals(shared.without, {...without})
                    ? onSave
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
