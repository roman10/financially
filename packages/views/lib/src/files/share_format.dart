import 'package:importer/importer.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import 'held.dart';

/// The person's own format that read a file, with a made-up file that it reads, see [shareFormat].
/// Null if there is nothing to share.
///
/// The made-up file is another one each time this is asked. What is saved has to be the answer that
/// the person saw.
class ShareFormatQuery extends LedgerQuery<SharedFormat?> {
  const ShareFormatQuery(this.fileId, {this.without = const []});
  final String fileId;

  /// The words that the person leaves out.
  final List<String> without;

  @override
  Object? get given => (fileId, without.join('\u0000'));

  @override
  SharedFormat? answer(LedgerNow now) {
    final file = HeldFiles.of(now).byId[fileId], bytes = now.ledger.fileBytes(fileId);
    final format = now.formats().where((format) => format.id == file?.format).firstOrNull;
    if (format == null || bytes == null || !LedgerNow.isOwn(format)) return null;
    return shareFormat(format, bytes, without: {...without});
  }
}
