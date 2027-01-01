import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The file at [url], which has to have this SHA-256 [hash].
///
/// A server can stop sending without closing the connection, and a build would wait for that for ever. So
/// it begins again once nothing came for as long as [stall], and gives up after some [tries]. A large file
/// can still take as long as it needs.
Future<Uint8List> download(
  String url, {
  required String hash,
  Duration stall = const Duration(seconds: 30),
  Duration pause = const Duration(seconds: 2),
  int tries = 3,
}) async {
  for (var left = tries - 1; ; left--) {
    try {
      final file = await _once(Uri.parse(url), stall);
      if ('${sha256.convert(file)}' != hash) throw StateError('$url isn’t the file expected.');
      return file;
    } on TimeoutException {
      if (left == 0) {
        throw HttpException('Nothing came for ${stall.inSeconds} s', uri: Uri.parse(url));
      }
    } on IOException {
      if (left == 0) rethrow;
    }
    await Future<void>.delayed(pause);
  }
}

Future<Uint8List> _once(Uri url, Duration stall) async {
  final client = HttpClient()..connectionTimeout = stall;
  try {
    final request = await client.getUrl(url).timeout(stall);
    final response = await request.close().timeout(stall);
    final status = response.statusCode;
    // Asking again doesn't help with a file that isn't there.
    if (status >= 400 && status < 500) throw StateError('$url can’t be had: $status');
    if (status != 200) throw HttpException('$status', uri: url);
    final bytes = BytesBuilder(copy: false);
    await response.timeout(stall).forEach(bytes.add);
    return bytes.takeBytes();
  } finally {
    // Also what is still on its way.
    client.close(force: true);
  }
}
