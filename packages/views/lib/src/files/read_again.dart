import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/words.dart';
import 'files_reader.dart';
import 'reread.dart';

/// Files to look at again, because this version of the app may read them better than the one that
/// imported them did.
///
/// [reading] tells how files are read now. A device looks once for each, see [ReadAgain].
typedef FilesToCheck = ({List<String> fileIds, String reading});

/// The files held here that may be read in another way now. None if that was looked at already.
class FilesToCheckQuery extends LedgerQuery<FilesToCheck> {
  const FilesToCheckQuery();

  @override
  FilesToCheck answer(LedgerNow now) {
    final reading = now.reading(), ledger = now.ledger;
    final isDone = ledger.local.get(_kind, _id)?['reading'] == reading;
    return (
      // Only a newer version can save anything then, and it looks for itself.
      fileIds: isDone || ledger.isOutdated
          ? const []
          : [
              for (final id in now.readings.fileIds)
                if (ledger.hasFile(id)) id,
            ],
      reading: reading,
    );
  }

  static const _kind = 'read-by', _id = 'files';
}

/// Whether a file held is read in another way now, and not a worse one. It is about one file, so that
/// others can ask something in between.
class IsReadBetterQuery extends LedgerQuery<bool> {
  const IsReadBetterQuery(this.fileId);
  final String fileId;

  @override
  Object get given => fileId;

  @override
  bool answer(LedgerNow now) => switch (_read(now, fileId)) {
    final file? => now.readings.isBetter(file, fileId: fileId),
    null => false,
  };
}

/// Reads [fileIds] again and saves what they say now, as one change that one undo takes back. What a
/// person said about their rows stays. After that, no file is looked at until files are read in
/// another way than [reading]. So undoing it lasts too.
///
/// Nobody asked for it, so it interrupts nobody: what is different waits in [RereadQuery]. Gives
/// whether anything is.
class ReadAgain extends LedgerChange<bool> {
  const ReadAgain(this.fileIds, {required this.reading});
  final List<String> fileIds;
  final String reading;

  @override
  bool make(LedgerNow now, void Function(Object) tell) {
    final ledger = now.ledger;
    final files = [
      for (final id in fileIds)
        if (_read(now, id) case final file? when now.readings.isBetter(file, fileId: id)) file,
    ];
    Batch? batch;
    if (files.isNotEmpty) {
      final before = BeforeReread(now), label = 'Read ${counted(files.length, 'file')} again';
      batch = ledger.importStatements(ledger.placeFiles(files).sure, label: label).batch;
      if (batch != null) before.keep(ledger, batch);
    }
    // From before a ledger had them itself, or changed by hand since.
    final used = {
      for (final id in now.readings.fileIds) ledger.changes.get('file', id)?.fields['format'],
    };
    now.keepFormats(now.formats().where((format) => used.contains(format.id)));
    ledger.local.put(FilesToCheckQuery._kind, {
      FilesToCheckQuery._id: {'reading': reading},
    }, isShown: false);
    return batch != null;
  }
}

/// Null if the file isn't here, or if nothing fits it any more. Then what it said stays.
StatementFile? _read(LedgerNow now, String fileId) {
  final Ledger(:changes, :fileBytes) = now.ledger;
  final item = changes.get('file', fileId), bytes = fileBytes(fileId);
  if (item == null || bytes == null) return null;
  final format = item.fields['format'];
  // Another device can have a format of the person's own that this one hasn't.
  if (format is String &&
      format.startsWith('own.') &&
      !now.formats().any((one) => one.id == format)) {
    return null;
  }
  try {
    return FilesReader(
      now,
      passwords: [?now.ledger.filePassword(fileId)],
    ).readAgain(item.fields['name'] as String? ?? '', bytes, format: format as String?);
  } on NotRecognised {
    return null;
  }
}
