import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'toasts.dart';

/// Opens [link] in the person's browser. Only for a click on something that says so, and only for an
/// address that comes with the app: nothing of a ledger or a file may be in it.
Future<void> openLink(Uri link, Toasts toasts) async {
  var isOpen = false;
  try {
    isOpen = await launchUrl(link, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // There is no browser, or it may not be opened.
  }
  if (isOpen) return;
  toasts.show('Your browser didn’t open. Go to ${link.host} yourself.', [
    ('Copy the address', () => unawaited(Clipboard.setData(ClipboardData(text: '$link')))),
  ]);
}
