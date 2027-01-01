import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The address of a web page, and a button that copies it. The app doesn't go there itself.
class CopyAddress extends StatefulWidget {
  const CopyAddress(this.address, {super.key});
  final String address;

  @override
  State<CopyAddress> createState() => _CopyAddressState();
}

class _CopyAddressState extends State<CopyAddress> {
  bool _isCopied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.address));
    if (mounted) setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.address),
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
