import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart' show Day;

/// A TrueType font that a PDF file can have in it. It has to be one of a single weight.
class PdfFont {
  PdfFont(this.bytes) : _data = ByteData.sublistView(bytes) {
    for (var i = 0; i < _data.getUint16(4); i++) {
      final at = 12 + 16 * i;
      _tables[String.fromCharCodes(bytes, at, at + 4)] = _data.getUint32(at + 8);
    }
    _readCharacters();
  }
  final Uint8List bytes;
  final ByteData _data;
  final _tables = <String, int>{}, _glyphs = <int, int>{};

  void _readCharacters() {
    final cmap = _tables['cmap']!;
    for (var i = 0; i < _data.getUint16(cmap + 2); i++) {
      final at = cmap + _data.getUint32(cmap + 8 + 8 * i);
      // The other formats are for older systems, or for characters that no text has.
      if (_data.getUint16(at) != 4) continue;
      final twice = _data.getUint16(at + 6);
      for (var j = 0; j < twice; j += 2) {
        final last = _data.getUint16(at + 14 + j), first = _data.getUint16(at + 16 + twice + j);
        final delta = _data.getUint16(at + 16 + 2 * twice + j);
        final rangeAt = at + 16 + 3 * twice + j, range = _data.getUint16(rangeAt);
        for (var rune = first; rune <= last && rune < 0xffff; rune++) {
          var glyph = range == 0 ? rune : _data.getUint16(rangeAt + range + 2 * (rune - first));
          if (glyph != 0 || range == 0) glyph = (glyph + delta) & 0xffff;
          if (glyph != 0) _glyphs[rune] = glyph;
        }
      }
    }
  }

  late final int _units = _data.getUint16(_tables['head']! + 18);
  late final int _wide = _data.getUint16(_tables['hhea']! + 34);

  /// In thousandths of the size, as PDF files count.
  int _thousandths(int units) => (units * 1000 / _units).round();
  int _widthOf(int glyph) =>
      _thousandths(_data.getUint16(_tables['hmtx']! + 4 * (glyph < _wide ? glyph : _wide - 1)));

  /// Whether it can write all of [text].
  bool writes(String text) => text.runes.every(_glyphs.containsKey);

  double widthOf(String text, double size) =>
      text.runes.fold(0, (sum, rune) => sum + _widthOf(_glyphs[rune] ?? 0)) * size / 1000;

  /// [text] in lines that are at most [width] wide. A longer word has a line of its own.
  List<String> lines(String text, double size, double width) {
    final lines = <String>[];
    var line = '';
    for (final word in text.split(' ')) {
      final longer = line.isEmpty ? word : '$line $word';
      if (line.isNotEmpty && widthOf(longer, size) > width) {
        lines.add(line);
        line = word;
      } else {
        line = longer;
      }
    }
    return lines..add(line);
  }
}

/// A picture without anything to see through: three bytes for each of its points, by row.
class PdfPicture {
  const PdfPicture(this.rgb, {required this.width, required this.height});
  final Uint8List rgb;
  final int width, height;
}

/// A page to draw on. Places are in points, from its upper left corner.
class PdfPage {
  PdfPage._(this._file, this.width, this.height);
  final PdfFile _file;
  final double width, height;
  final _drawn = StringBuffer();

  static String _number(double value) => value.toStringAsFixed(2);
  static String _color(int color) => [
    for (final shift in const [16, 8, 0]) ((color >> shift & 0xff) / 255).toStringAsFixed(3),
  ].join(' ');

  /// Writes [text] with its left edge at [x] and its foot at [y]. The [color] is `0xRRGGBB`.
  void text(
    String text,
    double x,
    double y, {
    required PdfFont font,
    required double size,
    int color = 0,
  }) {
    final written = StringBuffer(), used = _file._used[font]!;
    for (final rune in text.runes) {
      final glyph = font._glyphs[rune] ?? 0;
      used.putIfAbsent(glyph, () => rune);
      written.write(_hex(glyph));
    }
    _drawn.writeln(
      'BT ${_color(color)} rg /F${_file.fonts.indexOf(font)} ${_number(size)} Tf '
      '${_number(x)} ${_number(height - y)} Td <$written> Tj ET',
    );
  }

  /// A line from left to right.
  void rule(double x, double y, double length, {required int color, double thick = 0.5}) =>
      _drawn.writeln(
        '${_color(color)} RG ${_number(thick)} w ${_number(x)} ${_number(height - y)} m '
        '${_number(x + length)} ${_number(height - y)} l S',
      );

  /// Shows [picture] with its upper left corner at [x] and [y].
  void picture(
    PdfPicture picture,
    double x,
    double y, {
    required double width,
    required double height,
  }) {
    final pictures = _file._pictures;
    if (!pictures.contains(picture)) pictures.add(picture);
    _drawn.writeln(
      'q ${_number(width)} 0 0 ${_number(height)} ${_number(x)} ${_number(this.height - y - height)} '
      'cm /P${pictures.indexOf(picture)} Do Q',
    );
  }
}

String _hex(int value) => value.toRadixString(16).padLeft(4, '0');

/// Writes a PDF file whose text can be selected, searched for and copied.
///
/// It has just what a report needs: text, lines and pictures.
class PdfFile {
  PdfFile({required this.title, required this.on, required this.fonts});
  final String title;

  /// The day it says that it is from.
  final Day on;
  final List<PdfFont> fonts;
  late final Map<PdfFont, Map<int, int>> _used = {for (final font in fonts) font: {}};
  final _pictures = <PdfPicture>[];
  final List<PdfPage> pages = [];

  PdfPage addPage({required double width, required double height}) {
    final page = PdfPage._(this, width, height);
    pages.add(page);
    return page;
  }

  static String _textOf(String text) =>
      '<feff${[for (final unit in text.codeUnits) _hex(unit)].join()}>';

  Uint8List get bytes {
    final out = BytesBuilder(copy: false), starts = <int>[];
    void write(String text) => out.add(latin1.encode(text));
    // Whatever is asked for before it is there gets its number first.
    var last = 2;
    int next() => ++last;
    final objects = <int, List<int>>{};
    void object(int number, String text) => objects[number] = latin1.encode(text);
    void stream(int number, List<int> data, [String more = '']) {
      final packed = zlib.encode(data);
      objects[number] = [
        ...latin1.encode('<</Length ${packed.length}/Filter/FlateDecode$more>>\nstream\n'),
        ...packed,
        ...latin1.encode('\nendstream'),
      ];
    }

    final fontList = StringBuffer();
    for (final (i, font) in fonts.indexed) {
      final number = next();
      fontList.write('/F$i $number 0 R');
      _addFont(font, 'Text$i', number, next: next, object: object, stream: stream);
    }
    final pictures = StringBuffer();
    for (final (i, picture) in _pictures.indexed) {
      final number = next();
      pictures.write('/P$i $number 0 R');
      stream(
        number,
        picture.rgb,
        '/Type/XObject/Subtype/Image/Width ${picture.width}/Height ${picture.height}'
        '/ColorSpace/DeviceRGB/BitsPerComponent 8',
      );
    }
    final kids = StringBuffer();
    for (final page in pages) {
      final number = next(), content = next();
      kids.write('$number 0 R ');
      object(
        number,
        '<</Type/Page/Parent 2 0 R/MediaBox[0 0 ${PdfPage._number(page.width)} '
        '${PdfPage._number(page.height)}]/Contents $content 0 R'
        '/Resources<</Font<<$fontList>>/XObject<<$pictures>>>>>>',
      );
      stream(content, latin1.encode('${page._drawn}'));
    }
    object(1, '<</Type/Catalog/Pages 2 0 R/Lang(en)/ViewerPreferences<</DisplayDocTitle true>>>>');
    object(2, '<</Type/Pages/Count ${pages.length}/Kids[$kids]>>');
    final about = next(), day = on.start;
    String two(int value) => '$value'.padLeft(2, '0');
    object(
      about,
      '<</Title${_textOf(title)}/Producer(Pursefolk)'
      '/CreationDate(D:${day.year}${two(day.month)}${two(day.day)})>>',
    );

    write('%PDF-1.7\n');
    // So that whatever sends the file knows that it isn't text.
    out.add([0x25, 0xe2, 0xe3, 0xcf, 0xd3, 0x0a]);
    for (var number = 1; number <= last; number++) {
      starts.add(out.length);
      write('$number 0 obj\n');
      out.add(objects[number]!);
      write('\nendobj\n');
    }
    final index = out.length;
    write('xref\n0 ${last + 1}\n0000000000 65535 f \n');
    for (final start in starts) {
      write('${'$start'.padLeft(10, '0')} 00000 n \n');
    }
    write('trailer\n<</Size ${last + 1}/Root 1 0 R/Info $about 0 R>>\nstartxref\n$index\n%%EOF\n');
    return out.takeBytes();
  }

  void _addFont(
    PdfFont font,
    String name,
    int number, {
    required int Function() next,
    required void Function(int, String) object,
    required void Function(int, List<int>, [String]) stream,
  }) {
    final glyphs = _used[font]!, inOrder = glyphs.keys.toList()..sort();
    final within = next(), describing = next(), file = next(), meaning = next();
    object(
      number,
      '<</Type/Font/Subtype/Type0/BaseFont/$name/Encoding/Identity-H'
      '/DescendantFonts[$within 0 R]/ToUnicode $meaning 0 R>>',
    );
    object(
      within,
      '<</Type/Font/Subtype/CIDFontType2/BaseFont/$name/CIDToGIDMap/Identity'
      '/CIDSystemInfo<</Registry(Adobe)/Ordering(Identity)/Supplement 0>>/FontDescriptor $describing 0 R'
      '/W[${[for (final glyph in inOrder) '$glyph[${font._widthOf(glyph)}]'].join()}]>>',
    );
    final head = font._tables['head']!, hhea = font._tables['hhea']!;
    int inside(int at) => font._thousandths(font._data.getInt16(at));
    final rise = inside(hhea + 4), fall = inside(hhea + 6);
    object(
      describing,
      '<</Type/FontDescriptor/FontName/$name/Flags 32/ItalicAngle 0/StemV 80'
      '/FontBBox[${[for (var i = 0; i < 4; i++) inside(head + 36 + 2 * i)].join(' ')}]'
      '/Ascent $rise/Descent $fall/CapHeight $rise/FontFile2 $file 0 R>>',
    );
    stream(file, font.bytes, '/Length1 ${font.bytes.length}');
    // What each glyph is, for whoever searches or copies. At most a hundred in one block.
    final map = StringBuffer(
      '/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n'
      '/CMapName /Meaning def\n/CMapType 2 def\n'
      '1 begincodespacerange\n<0000> <ffff>\nendcodespacerange\n',
    );
    for (var from = 0; from < inOrder.length; from += 100) {
      final some = inOrder.skip(from).take(100).toList();
      map.writeln('${some.length} beginbfchar');
      for (final glyph in some) {
        map.writeln('<${_hex(glyph)}> <${_hex(glyphs[glyph]!)}>');
      }
      map.writeln('endbfchar');
    }
    map.write('endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n');
    stream(meaning, latin1.encode('$map'));
  }
}
