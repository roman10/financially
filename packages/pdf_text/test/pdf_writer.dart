/// Draws PDFs with invented text, so that tests need no real ones.
library;

import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:pdf_text/pdf_text.dart' show PdfPicture, drawPage, pageSizes;

import 'letter_pictures.dart';

/// How wide a letter is that [drawn] draws, for each point of its size.
const letterWidth = 0.6;

/// A PDF whose [pages] are in the PDF's own language, as [typed] and [drawn] give it.
///
/// It opens only with [password], if there is one.
Uint8List pdf(
  List<String> pages, {
  int rotate = 0,
  List<num> mediaBox = const [0, 0, 595, 842],
  List<num>? cropBox,
  String? password,
}) {
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${[for (var i = 0; i < pages.length; i++) '${4 + i * 2} 0 R'].join(' ')}] '
        '/Count ${pages.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
    for (final (i, content) in pages.indexed) ...[
      '<< /Type /Page /Parent 2 0 R /MediaBox [${mediaBox.join(' ')}] '
          '${cropBox == null ? '' : '/CropBox [${cropBox.join(' ')}] '}/Rotate $rotate '
          '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + i * 2} 0 R >>',
      '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    ],
  ];
  final lock = password == null ? null : _Lock(password);
  final file = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final (i, object) in objects.indexed) {
    offsets.add(file.length);
    file.write('${i + 1} 0 obj\n${lock?.on(object, i + 1) ?? object}\nendobj\n');
  }
  final table = file.length;
  file.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    file.write('${'$offset'.padLeft(10, '0')} 00000 n \n');
  }
  file.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R ${lock ?? ''}>>\n'
    'startxref\n$table\n%%EOF\n',
  );
  return latin1.encode('$file');
}

/// The oldest lock that PDFs have, which is short to write.
class _Lock {
  factory _Lock(String password) {
    final padded = [...latin1.encode(password), ..._padding].take(32).toList();
    final owner = _rc4(md5.convert(padded).bytes.sublist(0, 5), padded);
    final key = md5
        .convert([...padded, ...owner, 0xfc, 0xff, 0xff, 0xff, ..._id])
        .bytes
        .sublist(0, 5);
    return _Lock._(owner, key);
  }
  const _Lock._(this.owner, this.key);
  final List<int> owner, key;

  static const _id = [0x5a, 0x5a];
  static final _padding = base64.decode('KL9OXk51ikFkAE5W//oBCC4uALbQaD6ALwyp/mRTaXo=');

  /// [object] with its stream locked.
  String on(String object, int number) =>
      object.replaceFirstMapped(RegExp(r'stream\n(.*)\nendstream$', dotAll: true), (match) {
        final own = md5.convert([...key, number & 0xff, number >> 8, 0, 0, 0]).bytes.sublist(0, 10);
        return 'stream\n${latin1.decode(_rc4(own, latin1.encode(match[1]!)))}\nendstream';
      });

  /// For the end of the file.
  @override
  String toString() =>
      '/Encrypt << /Filter /Standard /V 1 /R 2 /O ${_hex(owner)} /U ${_hex(_rc4(key, _padding))} '
      '/P -4 >> /ID [${_hex(_id)} ${_hex(_id)}] ';

  static String _hex(List<int> bytes) =>
      '<${[for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join()}>';

  static List<int> _rc4(List<int> key, List<int> text) {
    final state = [for (var i = 0; i < 256; i++) i];
    void swap(int i, int j) {
      final other = state[i];
      state[i] = state[j];
      state[j] = other;
    }

    for (var i = 0, j = 0; i < 256; i++) {
      j = (j + state[i] + key[i % key.length]) & 0xff;
      swap(i, j);
    }
    var i = 0, j = 0;
    return [
      for (final byte in text)
        () {
          i = (i + 1) & 0xff;
          j = (j + state[i]) & 0xff;
          swap(i, j);
          return byte ^ state[(state[i] + state[j]) & 0xff];
        }(),
    ];
  }
}

/// [text] from ([x], [y]) in the PDF's own space, which starts at the bottom left. [turn] is how the
/// PDF turns it.
String drawn(String text, num x, num y, {String turn = '1 0 0 1', num size = 10}) {
  final escaped = text.replaceAllMapped(RegExp(r'[\\()]'), (m) => '\\${m[0]}');
  return 'BT /F1 $size Tf $turn $x $y Tm ($escaped) Tj ET\n';
}

/// [text] as [drawn] places it, but with a small picture for every letter, as some programs do. A □ is
/// a picture that nobody knows.
String pictured(String text, num x, num y, {String unknown = '5555 aaaa 5555 aaaa'}) {
  const pixel = 0.24, space = 9;
  // Such programs round every place and size.
  String rounded(num value) => value.toStringAsFixed(1);
  final page = StringBuffer();
  var at = x.toDouble();
  for (final letter in text.split('')) {
    if (letter == ' ') {
      at += space * pixel;
      continue;
    }
    final (width, height, advance, drop, pixels) = letter == '□'
        ? (16, 4, 17, -1, unknown.replaceAll(' ', ''))
        : _letters[letter]!;
    page.write(
      'q ${rounded(width * pixel)} 0 0 ${rounded(height * pixel)} ${rounded(at)} '
      '${rounded(y + drop * pixel)} cm BI /W $width /H $height /BPC 1 /IM true /D [1 0] /F /AHx '
      'ID $pixels> EI Q\n',
    );
    at += advance * pixel;
  }
  return '$page';
}

final _letters = {
  for (final line in letterPictures.trim().split('\n'))
    if (line.split(' ') case [
      final letter,
      final width,
      final height,
      final advance,
      final drop,
      final pixels,
    ])
      letter: (
        int.parse(width),
        int.parse(height),
        int.parse(advance),
        int.parse(drop),
        [for (final byte in base64.decode(pixels)) byte.toRadixString(16).padLeft(2, '0')].join(),
      ),
};

/// A page that looks like [text] from a typewriter. Text after two spaces or more is drawn on its
/// own, as in a table. [draw] draws it.
String typed(String text, {String Function(String text, num x, num y) draw = drawn}) => [
  for (final (i, line) in text.split('\n').indexed)
    for (final piece in RegExp(r'\S+( \S+)*').allMatches(line))
      draw(piece[0]!, 20 + piece.start * 10 * letterWidth, 810 - i * 14),
].join();

/// Something on a page that isn't text.
const picture = '0 0 0 rg 60 600 300 40 re f\n';

/// A page of a PDF that has only a picture on it, as a scanner makes it.
class Scan {
  const Scan(this.width, this.height, this.greys);
  final int width, height;

  /// A byte for each pixel, from the top left.
  final Uint8List greys;
}

/// A PDF of A4 pages with a picture on each. [on] is what is drawn on top of the first.
Uint8List pdfOfScans(List<Scan> scans, {String on = ''}) {
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${[for (var i = 0; i < scans.length; i++) '${4 + i * 3} 0 R'].join(' ')}] '
        '/Count ${scans.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
    for (final (i, Scan(:width, :height, :greys)) in scans.indexed) ...[
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> '
          '/XObject << /I ${6 + i * 3} 0 R >> >> /Contents ${5 + i * 3} 0 R >>',
      _stream('', latin1.encode('q 595 0 0 842 0 0 cm /I Do Q\n${i == 0 ? on : ''}')),
      _stream(
        '/Type /XObject /Subtype /Image /Width $width /Height $height /ColorSpace /DeviceGray '
        '/BitsPerComponent 8 /Filter /FlateDecode ',
        zlib.encode(greys),
      ),
    ],
  ];
  final file = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final (i, object) in objects.indexed) {
    offsets.add(file.length);
    file.write('${i + 1} 0 obj\n$object\nendobj\n');
  }
  final table = file.length;
  file.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    file.write('${'$offset'.padLeft(10, '0')} 00000 n \n');
  }
  file.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$table\n%%EOF\n');
  return latin1.encode('$file');
}

String _stream(String about, List<int> bytes) =>
    '<< $about/Length ${bytes.length} >>\nstream\n${latin1.decode(bytes)}\nendstream';

/// The pages of [file] as a scanner would see them, with 200 dots to the inch: turned by [tilt], in
/// radians, a bit uneven, and grey. It comes out the same every time.
List<Scan> scansOf(Uint8List file, {double tilt = 0.008, int across = 1654}) {
  final chance = Random(1);
  return [
    for (var i = 0; i < pageSizes(file).length; i++)
      () {
        final PdfPicture(:width, :height, :pixels) = drawPage(file, i, width: across);
        final greys = Uint8List(width * height), c = cos(tilt), s = sin(tilt);
        int at(int x, int y) =>
            x < 0 || y < 0 || x >= width || y >= height ? 255 : pixels[(y * width + x) * 4];
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final dx = x - width / 2, dy = y - height / 2;
            final fx = width / 2 + dx * c + dy * s, fy = height / 2 + dy * c - dx * s;
            final left = fx.floor(), top = fy.floor(), a = fx - left, b = fy - top;
            final grey =
                (at(left, top) * (1 - a) + at(left + 1, top) * a) * (1 - b) +
                (at(left, top + 1) * (1 - a) + at(left + 1, top + 1) * a) * b;
            greys[y * width + x] = (14 + grey * 0.88 + chance.nextInt(16)).round();
          }
        }
        return Scan(width, height, greys);
      }(),
  ];
}
