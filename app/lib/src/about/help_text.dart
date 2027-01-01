import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'contact.dart';

/// Where to ask for help, and what not to write there.
class HelpText extends StatefulWidget {
  const HelpText({super.key});

  @override
  State<HelpText> createState() => _HelpTextState();
}

class _HelpTextState extends State<HelpText> {
  bool _isCopied = false;

  Future<void> _copy() async {
    await Clipboard.setData(const ClipboardData(text: contactAddress));
    if (mounted) setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Questions and problems go to GitHub. Anybody can read what you write there, so leave out '
        'names, account numbers and bank files.',
        style: TextStyle(color: context.tones.ink2),
      ),
      const SizedBox(height: 10),
      const Text(contactAddress),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Button(
          _isCopied ? 'Copied' : 'Copy the address',
          isQuiet: true,
          onPressed: () => unawaited(_copy()),
        ),
      ),
    ],
  );
}
