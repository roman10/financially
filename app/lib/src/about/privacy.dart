import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The privacy policy, which comes with the app, so that it can be read without a connection and says
/// what this version does.
class PrivacyText extends StatefulWidget {
  const PrivacyText({this.padding = EdgeInsets.zero, super.key});
  final EdgeInsets padding;

  @override
  State<PrivacyText> createState() => _PrivacyTextState();
}

class _PrivacyTextState extends State<PrivacyText> {
  late final _text = rootBundle.loadString('assets/privacy.md', cache: false);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _text,
    builder: (context, read) => switch (read.data) {
      null => Center(child: read.hasError ? const Text('It can’t be read.') : null),
      final text => SelectionArea(
        child: ListView(
          primary: false,
          padding: widget.padding,
          children: [for (final part in partsOf(text)) _build(context, part)],
        ),
      ),
    },
  );

  static Widget _build(BuildContext context, PolicyPart part) => switch (part) {
    PolicyHeading(:final text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Semantics(header: true, child: Text(text, style: Type.title)),
    ),
    PolicyText(:final text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text.rich(_rich(text)),
    ),
    PolicyPoint(:final text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const ExcludeSemantics(child: Text('•')),
          Expanded(child: Text.rich(_rich(text))),
        ],
      ),
    ),
    // Below each other, because columns would be too narrow on a phone.
    PolicyRow(:final cells) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (final (i, (title, text)) in cells.indexed)
              Text.rich(
                TextSpan(
                  children: [
                    if (i > 0)
                      TextSpan(
                        text: '$title: ',
                        style: TextStyle(color: context.tones.ink2),
                      ),
                    _rich(text),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  };

  /// With what is between two stars twice in bold.
  static TextSpan _rich(String text) => TextSpan(
    children: [
      for (final (i, part) in text.replaceAll('`', '').split('**').indexed)
        TextSpan(
          text: part,
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w600) : null,
        ),
    ],
  );
}

/// A piece of the privacy policy.
sealed class PolicyPart {
  const PolicyPart();
}

class PolicyHeading extends PolicyPart {
  const PolicyHeading(this.text);
  final String text;
}

class PolicyText extends PolicyPart {
  const PolicyText(this.text);
  final String text;
}

/// One of a list.
class PolicyPoint extends PolicyPart {
  const PolicyPoint(this.text);
  final String text;
}

/// A row of a table, with the name of each column.
class PolicyRow extends PolicyPart {
  const PolicyRow(this.cells);
  final List<(String title, String text)> cells;
}

/// Reads the little Markdown that the policy is written in. Its first heading is left out, because
/// whatever shows it has that as its title.
List<PolicyPart> partsOf(String text) {
  final parts = <PolicyPart>[];
  for (final block in text.split(RegExp(r'\n\s*\n'))) {
    final lines = [...block.split('\n').map((line) => line.trim()).where((it) => it.isNotEmpty)];
    if (lines.isEmpty || lines.first.startsWith('# ')) continue;
    if (lines.first.startsWith('## ')) {
      parts.add(PolicyHeading(lines.first.substring(3)));
      if (lines.length > 1) parts.add(PolicyText(lines.skip(1).join(' ')));
    } else if (lines.first.startsWith('|')) {
      List<String> cells(String line) => [
        ...line.substring(1, line.length - 1).split('|').map((cell) => cell.trim()),
      ];
      final titles = cells(lines.first);
      for (final line in lines.skip(2)) {
        parts.add(PolicyRow([for (final (i, cell) in cells(line).indexed) (titles[i], cell)]));
      }
    } else if (lines.first.startsWith('- ')) {
      final points = <String>[];
      for (final line in lines) {
        line.startsWith('- ')
            ? points.add(line.substring(2))
            : points.last = '${points.last} $line';
      }
      parts.addAll(points.map(PolicyPoint.new));
    } else {
      parts.add(PolicyText(lines.join(' ')));
    }
  }
  return parts;
}
