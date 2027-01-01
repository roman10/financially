import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'contact.dart';
import 'copy_address.dart';

/// Adds the licences that Flutter doesn't find by itself: that of the app, and those of the fonts and of the
/// libraries that aren't written in Dart, which the packages bring along without theirs.
void addLicences() => LicenseRegistry.addLicense(() async* {
  for (final MapEntry(key: name, value: file) in _ours.entries) {
    // `loadString` would start an isolate for each long one, which takes longer than reading it.
    final bytes = await rootBundle.load(file);
    yield LicenseEntryWithLineBreaks([name], utf8.decode(Uint8List.sublistView(bytes)));
  }
});

const _ours = {
  'Figtree': 'fonts/Figtree-OFL.txt',
  'Fraunces': 'fonts/Fraunces-OFL.txt',
  'libsodium': 'assets/licenses/libsodium.txt',
  'ONNX Runtime': 'assets/licenses/ONNX Runtime.txt',
  'PDFium': 'assets/licenses/PDFium.txt',
  'PP-OCRv6': 'assets/licenses/PP-OCRv6.txt',
  'Pursefolk': 'assets/licenses/Pursefolk.txt',
  'SQLite3 Multiple Ciphers': 'assets/licenses/SQLite3 Multiple Ciphers.txt',
};

/// The licences of one thing that the app is made with, in paragraphs. An empty one is between two
/// licences.
typedef Licences = ({String name, List<LicenseParagraph> text});

/// All of them, by name.
Future<List<Licences>> readLicences() async {
  final texts = <String, List<LicenseParagraph>>{};
  await for (final entry in LicenseRegistry.licenses) {
    final paragraphs = [...entry.paragraphs];
    for (final name in entry.packages) {
      final text = texts[name] ??= [];
      if (text.isNotEmpty) text.add(const LicenseParagraph('', 0));
      text.addAll(paragraphs);
    }
  }
  return [for (final MapEntry(:key, :value) in texts.entries) (name: key, text: value)]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// What the app itself is under, and where its source is.
class OwnLicence extends StatelessWidget {
  const OwnLicence({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Copyright © 2026 roman10 and the Pursefolk contributors. Pursefolk is free software under version 3 '
        'of the GNU Affero General Public License, with an exception for app stores. You may share and change '
        'it under those terms. It comes without any warranty. Its source is here:',
        style: TextStyle(color: context.tones.ink2),
      ),
      const SizedBox(height: 10),
      const CopyAddress(sourceAddress),
    ],
  );
}

/// The licence of the app, and the names of all that it is made with. [onOpen] gets the one that was pressed.
class LicenceList extends StatefulWidget {
  const LicenceList({required this.onOpen, this.padding = EdgeInsets.zero, super.key});
  final ValueChanged<Licences> onOpen;
  final EdgeInsets padding;

  @override
  State<LicenceList> createState() => _LicenceListState();
}

class _LicenceListState extends State<LicenceList> {
  late final _licences = readLicences();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _licences,
    builder: (context, read) {
      final all = read.data;
      if (all == null) {
        return Center(child: read.hasError ? const Text('They can’t be read.') : null);
      }
      return ListView.builder(
        primary: false,
        padding: widget.padding,
        itemCount: all.length + 1,
        itemBuilder: (context, i) => i == 0
            ? Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OwnLicence(),
                    const SizedBox(height: 18),
                    Text(
                      'Pursefolk is made with the work of others. Each has a licence. Its own is in the list too.',
                      style: TextStyle(color: context.tones.ink2),
                    ),
                  ],
                ),
              )
            : _row(all[i - 1]),
      );
    },
  );

  Widget _row(Licences licences) => Pressable(
    onPressed: () => widget.onOpen(licences),
    label: licences.name,
    radius: 10,
    builder: (context, state) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: isPhone(context) ? 44 : 30),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          spacing: 10,
          children: [
            Expanded(child: Text(licences.name, style: Type.name)),
            PressSign.ofRow(context, state),
          ],
        ),
      ),
    ),
  );
}

/// All of the text of [licences].
class LicenceText extends StatelessWidget {
  const LicenceText(this.licences, {this.padding = EdgeInsets.zero, super.key});
  final Licences licences;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListView.builder(
    primary: false,
    padding: padding,
    itemCount: licences.text.length,
    itemBuilder: (context, i) {
      final LicenseParagraph(:text, :indent) = licences.text[i];
      if (text.isEmpty) {
        return const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Rule());
      }
      final isCentred = indent == LicenseParagraph.centeredIndent;
      return Padding(
        padding: EdgeInsets.only(bottom: 10, left: isCentred ? 0 : 12.0 * indent.clamp(0, 4)),
        child: Text(text, textAlign: isCentred ? TextAlign.center : null, style: Type.small),
      );
    },
  );
}
