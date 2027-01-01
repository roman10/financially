import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'ask_for_files.dart';
import 'file_list.dart';
import 'file_view.dart';
import 'import_progress.dart';
import 'import_report.dart';
import 'label_screen.dart';
import 'not_in_list.dart';
import 'reread_view.dart';
import 'share_screen.dart';
import 'take_files.dart';

/// The files that were read, and each beside its rows. Also how an import goes, and what came of it.
class FilesScreen extends StatelessWidget {
  const FilesScreen(this.place, {super.key});
  final FilesPlace place;

  @override
  Widget build(BuildContext context) {
    final app = App.of(context), imports = Imports.of(context);
    // A file that no format fits isn't in the ledger, so it is labelled instead of shown.
    if (place.toLabel case final file?) {
      return LabelScreen(file, guessed: place.guessed);
    }
    if (place case FilesPlace(isToShare: true, :final fileId?)) return ShareScreen(fileId);
    return ListenableBuilder(
      listenable: imports,
      builder: (context, _) {
        // Files can still be looked at while others are read.
        if (place.fileId == null) {
          if (imports.progress case final progress?) {
            return ImportRunning(progress, onCancelled: imports.canCancel ? imports.cancel : null);
          }
          if (place.isNotIn) return NotInPage(instead: _files(app));
          if (place.isReread) return RereadPage(instead: _files(app));
          if (imports.isReportOpen) {
            return ImportResultPage(imports.report!, instead: _files(app));
          }
        }
        return _files(app);
      },
    );
  }

  Widget _files(App app) => LedgerBuilder(
    query: const FilesQuery(),
    builder: (context, files) {
      if (files.isEmpty) return const AskForFiles();
      // Without a choice, or if what was chosen was taken back.
      final shown = files.any((file) => file.id == place.fileId)
          ? place.fileId!
          : FileList.inOrder(files).first.id;
      return Column(
        children: [
          TopBar(
            'Files',
            hint: 'Drop files anywhere in this window',
            children: [
              Button('Import…', isQuiet: true, onPressed: () => unawaited(chooseFiles(app))),
            ],
          ),
          const RereadStrip(),
          Expanded(
            child: _Files(files, shown: shown, line: place.line),
          ),
        ],
      );
    },
  );
}

class _Files extends StatelessWidget {
  const _Files(this.files, {required this.shown, required this.line});
  final List<FileInList> files;

  /// The id of one of [files].
  final String shown;
  final int? line;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final isNarrow = box.maxWidth < 1040;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: isNarrow ? 196 : 224,
            child: FileList(files, chosen: shown, autofocus: line == null),
          ),
          const Rule.upright(),
          Expanded(
            child: LedgerBuilder(
              query: FileQuery(shown),
              builder: (context, file) => file == null
                  ? const SizedBox.shrink()
                  : FileView(
                      file,
                      key: PageStorageKey(file.id),
                      // The last file stays until the next one is there.
                      line: file.id == shown ? line : null,
                      isNarrow: isNarrow,
                    ),
            ),
          ),
        ],
      );
    },
  );
}
