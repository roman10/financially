import 'dart:convert';
import 'dart:typed_data';

/// How wide the letters of Helvetica are, in thousandths of its size. The others are about 556.
final _widths = {
  for (final MapEntry(key: letters, value: width) in const {
    'ijl’': 222,
    ' ,.I/:ft': 278,
    'r()-': 333,
    'csvxykzJ': 500,
    'FTZL': 611,
    'ABEKPSVXY': 667,
    'CDHNRUw': 722,
    'GO': 778,
    'mM': 833,
  }.entries)
    for (final letter in letters.split('')) letter: width,
};

/// A page of a PDF being drawn. Places count from the top left, in points.
class PdfPage {
  final _content = StringBuffer();

  void text(
    String text,
    double x,
    double y, {
    double size = 9,
    bool isBold = false,
    bool toLeft = false,
  }) {
    final width = [for (final c in text.split('')) _widths[c] ?? 556].fold(0, (a, b) => a + b);
    final left = toLeft ? x - width * size / 1000 : x;
    final escaped = text.replaceAllMapped(RegExp(r'[\\()]'), (m) => '\\${m[0]}');
    _content.write(
      'BT /F${isBold ? 2 : 1} $size Tf ${left.toStringAsFixed(2)} ${842 - y} Td ($escaped) Tj ET\n',
    );
  }

  void line(double left, double right, double y) =>
      _content.write('0.6 w $left ${842 - y} m $right ${842 - y} l S\n');
}

/// A PDF of A4 pages.
Uint8List pdf(List<PdfPage> pages) {
  String font(String name) => '<< /Type /Font /Subtype /Type1 /BaseFont /$name >>';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${[for (var i = 0; i < pages.length; i++) '${5 + i * 2} 0 R'].join(' ')}] '
        '/Count ${pages.length} >>',
    font('Helvetica'),
    font('Helvetica-Bold'),
    for (final (i, PdfPage(:_content)) in pages.indexed) ...[
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
          '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${6 + i * 2} 0 R >>',
      '<< /Length ${_content.length} >>\nstream\n${_content}endstream',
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
