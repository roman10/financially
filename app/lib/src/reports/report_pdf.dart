import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'report_bars.dart';
import 'report_chart.dart';

/// Makes a PDF file of a report, on A4 across: what it says, its chart, its lines, and what to know about
/// them.
Future<Uint8List> pdfOf(ReportPaper paper, {AssetBundle? from}) async {
  final bundle = from ?? rootBundle;
  Future<PdfFont> font(String weight) async =>
      PdfFont(Uint8List.sublistView(await bundle.load('fonts/Figtree-$weight.ttf')));
  final plain = await font('Regular'), strong = await font('SemiBold');
  final file = PdfFile(title: paper.fileName, on: paper.today, fonts: [plain, strong]);
  await _Writer(paper, file, plain, strong).write();
  return file.bytes;
}

class _Writer {
  _Writer(this.paper, this.file, this.plain, this.strong);
  final ReportPaper paper;
  final PdfFile file;
  final PdfFont plain, strong;

  static const _wide = 842.0, _high = 595.0, _edge = 36.0, _all = _wide - 2 * _edge;
  static const _foot = _high - _edge - 14, _row = 16.5, _chart = 150.0;
  static const _tones = Tones.light;

  /// How much smaller a point of the screen is here.
  static const _scale = 0.75;

  /// How many points a picture has for each of the page, so that it is sharp when it is printed.
  static const _sharp = 4.0;

  late PdfPage _page;
  double _y = 0;

  static int _rgb(Color color) => color.toARGB32() & 0xffffff;
  static final _ink = _rgb(_tones.ink), _ink2 = _rgb(_tones.ink2), _ink3 = _rgb(_tones.ink3);

  // ---- The columns

  int get _months => paper.report.months.length;
  late final List<PaperLine> _lines = [
    for (final row in paper.rows)
      if (row is PaperLine && !row.isRounding) row,
  ];
  late final double _size = _fitting();
  late final double _end = max(
    58,
    8 +
        _widest([
          paper.totalName,
          if (paper.isCompared) 'Year before',
          for (final line in _lines)
            for (final amount in [line.total, ?line.before]) _last(line, amount),
        ], _size),
  );
  double get _ends => _end * (paper.isCompared ? 2 : 1);
  late final double _step = min(84, (_all - _ends - _least) / _months);
  double get _name => _all - _ends - _step * _months;

  /// What names have at least.
  static const _least = 118.0;

  double _widest(Iterable<String> texts, double size) =>
      texts.fold(0, (most, text) => max(most, strong.widthOf(text, size)));

  /// The size of the amounts, which gets smaller if the largest wouldn't fit.
  double _fitting() {
    final texts = [
      for (final line in _lines)
        for (final amount in line.amounts) onPaper(amount),
    ];
    // The columns at the end can take a little more room than they start with.
    final room = (_all - _least - 58 * (paper.isCompared ? 2 : 1)) / _months - 6;
    var size = 8.5;
    while (size > 4.5 && _widest(texts, size) > room) {
      size -= 0.25;
    }
    return size;
  }

  static String _last(PaperLine line, PaperAmount amount) =>
      onPaper(amount, isSigned: line.isChange);

  // ---- The page

  Future<void> write() async {
    _add();
    await _text([paper.title, ...paper.about].join(', '), size: 17, isStrong: true, room: _all);
    await _text(paper.days, size: 9, color: _ink2, room: _all);
    _y += 7;
    final said = Money.exactly(() => paper.said);
    await _text(said.title, size: 11.5, isStrong: true, room: _all);
    if (said.text.isNotEmpty) await _text(said.text, size: 9, color: _ink2, room: _all);
    _y += 8;
    if (paper.report.captionOf(paper.kind) case final caption?) {
      _y += 9;
      await _word(caption, _edge + _name, _y, size: 8, room: _step * _months, color: _ink2);
      _y += 4;
    }
    final height = _chart * _scale;
    _page.picture(await _chartPicture(height), _edge, _y, width: _all, height: height);
    _y += height + 4;
    await _table();
    _y += 14;
    for (final note in paper.notes) {
      await _text(note, size: 8, color: _ink2, room: _all);
      _y += 2;
    }
    for (final (i, page) in file.pages.indexed) {
      final made = 'Made on ${paper.today.full} with Pursefolk';
      final at = 'Page ${i + 1} of ${file.pages.length}';
      page
        ..text(made, _edge, _high - _edge, font: plain, size: 7.5, color: _ink3)
        ..text(
          at,
          _wide - _edge - plain.widthOf(at, 7.5),
          _high - _edge,
          font: plain,
          size: 7.5,
          color: _ink3,
        );
    }
  }

  void _add() {
    _page = file.addPage(width: _wide, height: _high);
    _y = _edge;
  }

  Future<void> _table() async {
    _header();
    for (final (i, row) in paper.rows.indexed) {
      if (row is PaperLine && row.isRounding) continue;
      // A heading is never alone at the end of a page.
      final needs = row is PaperHeading ? _row * 2.4 : _row;
      if (_y + needs > _foot) {
        _add();
        _header();
      }
      switch (row) {
        case PaperHeading(:final name):
          if (i > 0) _y += _row * 0.4;
          _y += _row;
          await _word(name, _edge, _y - 5, size: 8, room: _all, color: _ink3, isStrong: true);
        case final PaperLine line:
          _page.rule(_edge, _y, _all, color: _rgb(_tones.line));
          _y += _row;
          await _line(line);
      }
    }
    _page.rule(_edge, _y, _all, color: _rgb(_tones.line));
  }

  void _header() {
    _y += 11;
    for (final (i, month) in paper.report.months.indexed) {
      _number(month.short, _edge + _name + _step * (i + 1), color: _ink3);
    }
    if (paper.isCompared) _number('Year before', _edge + _all - _end, color: _ink3);
    _number(paper.totalName, _edge + _all, color: _ink3);
    _y += 5;
  }

  Future<void> _line(PaperLine line) async {
    final y = _y;
    _y -= 5;
    await _word(line.name, _edge, _y, size: 8.5, room: _name - 8, isStrong: line.isSum);
    for (final (i, amount) in line.amounts.indexed) {
      _number(onPaper(amount), _edge + _name + _step * (i + 1), isStrong: line.isSum);
    }
    if (line.before case final before?) {
      _number(_last(line, before), _edge + _all - _end, color: _ink2);
    }
    _number(_last(line, line.total), _edge + _all, isStrong: true);
    _y = y;
  }

  /// [text] with its end just before [right].
  void _number(String text, double right, {bool isStrong = false, int? color}) {
    final font = isStrong ? strong : plain;
    _page.text(
      text,
      right - 3 - font.widthOf(text, _size),
      _y,
      font: font,
      size: _size,
      color: color ?? _ink,
    );
  }

  // ---- Words

  /// Writes [text] in as many lines as it takes, on the next page if there is no room.
  Future<void> _text(
    String text, {
    required double size,
    required double room,
    bool isStrong = false,
    int? color,
  }) async {
    final font = isStrong ? strong : plain, high = size * 1.35;
    if (!font.writes(text)) {
      final (:picture, :width, :height) = await _picture(
        text,
        size: size,
        room: room,
        isStrong: isStrong,
        color: color ?? _ink,
      );
      if (_y + height > _foot) _add();
      _page.picture(picture, _edge, _y, width: width, height: height);
      _y += height;
      return;
    }
    for (final line in font.lines(text, size, room)) {
      if (_y + high > _foot) _add();
      _y += high;
      _page.text(line, _edge, _y - size * 0.3, font: font, size: size, color: color ?? _ink);
    }
  }

  /// Writes [text] on one line with its foot at [y], and cuts it off if there is no [room].
  Future<void> _word(
    String text,
    double x,
    double y, {
    required double size,
    required double room,
    bool isStrong = false,
    int? color,
  }) async {
    final font = isStrong ? strong : plain;
    if (font.writes(text)) {
      var cut = text;
      while (cut.isNotEmpty && font.widthOf(cut == text ? cut : '$cut…', size) > room) {
        cut = cut.substring(0, cut.length - 1).trimRight();
      }
      _page.text(cut == text ? cut : '$cut…', x, y, font: font, size: size, color: color ?? _ink);
      return;
    }
    final (:picture, :width, :height) = await _picture(
      text,
      size: size,
      room: room,
      isStrong: isStrong,
      color: color ?? _ink,
      isOneLine: true,
    );
    _page.picture(picture, x, y + size * 0.3 - height, width: width, height: height);
  }

  // ---- Pictures

  /// [text] as the screen writes it, for what the fonts of the file don't have, such as Chinese. The
  /// system has fonts for that, and they would make the app much larger.
  Future<({PdfPicture picture, double width, double height})> _picture(
    String text, {
    required double size,
    required double room,
    required bool isStrong,
    required int color,
    bool isOneLine = false,
  }) async {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: Type.base.merge(
          type(size, weight: isStrong ? 600 : 400, height: 1.35, color: Color(0xff000000 | color)),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: isOneLine ? 1 : null,
      ellipsis: isOneLine ? '…' : null,
    )..layout(maxWidth: room);
    final width = painter.width, height = painter.height;
    final picture = await _drawn(width, height, (canvas) => painter.paint(canvas, Offset.zero));
    painter.dispose();
    return (picture: picture, width: width, height: height);
  }

  /// The chart of the screen, whose bars end where the numbers below them do.
  Future<PdfPicture> _chartPicture(double height) {
    final bars = ReportBars(paper.report, paper.kind, isCompared: paper.isCompared, steps: 4);
    final step = _step / _scale, bar = min(step - 14, max(24.0, step / 4)).toDouble();
    final text = Type.base.merge(Type.small).copyWith(color: _tones.ink3);
    return _drawn(_all, height, (canvas) {
      canvas.scale(_scale);
      Money.exactly(() {
        ReportBarPainter(
          bars,
          columns: (left: _name / _scale, width: step, offset: 4 + bar / 2, bar: bar),
          chosen: null,
          at: null,
          hasMonths: false,
          tones: _tones,
          text: text,
          scaler: TextScaler.noScaling,
        ).paint(canvas, Size((_name + _step * _months) / _scale, height / _scale));
      });
      _legend(canvas, bars, text);
    });
  }

  /// Beside the chart, where the names of the lines are.
  void _legend(Canvas canvas, ReportBars bars, TextStyle text) {
    var y = 12.0;
    void write(String word, void Function(RRect) swatch) {
      swatch(RRect.fromLTRBR(0, y + 4, 9, y + 13, const Radius.circular(2.5)));
      final painter = TextPainter(
        text: TextSpan(
          text: word,
          style: text.copyWith(color: _tones.ink2),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: max(40, _name / _scale - 60));
      painter.paint(canvas, Offset(15, y));
      y += painter.height + 3;
      painter.dispose();
    }

    for (final (fill, word) in bars.legend) {
      write(word, (shape) => paintFill(canvas, shape, fill, _tones, 1));
    }
    if (paper.isCompared) write('Year before', (shape) => paintBefore(canvas, shape, _tones));
  }

  /// What [draw] draws, on white.
  Future<PdfPicture> _drawn(double width, double height, void Function(Canvas) draw) async {
    final wide = (width * _sharp).ceil(), high = (height * _sharp).ceil();
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    canvas
      ..drawColor(_tones.paper, BlendMode.src)
      ..scale(wide / width, high / height);
    draw(canvas);
    final recorded = recorder.endRecording(), image = await recorded.toImage(wide, high);
    recorded.dispose();
    final all = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    final rgb = Uint8List(wide * high * 3);
    for (var from = 0, to = 0; from < all.length; from += 4) {
      rgb[to++] = all[from];
      rgb[to++] = all[from + 1];
      rgb[to++] = all[from + 2];
    }
    return PdfPicture(rgb, width: wide, height: high);
  }
}
