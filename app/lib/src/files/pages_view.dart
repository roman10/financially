import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The pages of a PDF, drawn from the file itself, with the chosen line marked in yellow. A click on
/// a line chooses it.
class PagesView extends StatefulWidget {
  const PagesView(
    this.source, {
    required this.fileId,
    required this.rows,
    required this.chosen,
    required this.toLookAt,
    required this.isEnlarged,
    required this.onChoose,
    super.key,
  });
  final PagesSource source;
  final String fileId;
  final List<FileRow> rows;

  /// The first and the last line to mark in yellow.
  final (int, int)? chosen;

  /// Lines to outline, because nothing was read from them.
  final Set<int> toLookAt;

  /// Whether a page is wider than the view, to read small letters.
  final bool isEnlarged;
  final void Function(int line) onChoose;

  @override
  State<PagesView> createState() => _PagesViewState();
}

/// The lines of a row or of something to look at, on one page. The box counts in parts of the page.
typedef _Spot = ({int line, int page, Rect box});

class _PagesViewState extends State<PagesView> {
  static const _edge = 20.0, _between = 14.0;
  // It starts where the chosen line is, and not where the last file was left.
  final _down = ScrollController(keepScrollOffset: false);
  final _across = ScrollController(keepScrollOffset: false);
  (int page, int line)? _hovered;
  late List<_Spot> _spots = _find();

  /// Of the pages as they are laid out now.
  List<double> _tops = const [];
  double _width = 0;

  List<_Spot> _find() => [
    for (final row in widget.rows) ..._spotsOf(row.line, row.places),
    for (final line in widget.toLookAt) ..._spotsOf(line, widget.source.lines[line] ?? const []),
  ];

  static Iterable<_Spot> _spotsOf(int line, List<PagePlace> places) sync* {
    for (final page in {for (final place in places) place.page}) {
      Rect? box;
      for (final place in places) {
        if (place.page != page) continue;
        final piece = Rect.fromLTRB(place.left, place.top, place.right, place.bottom);
        box = box?.expandToInclude(piece) ?? piece;
      }
      yield (line: line, page: page, box: box!);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(isFirst: true));
  }

  @override
  void didUpdateWidget(PagesView old) {
    super.didUpdateWidget(old);
    if (old.rows != widget.rows || old.source != widget.source) _spots = _find();
    if (old.chosen != widget.chosen || old.isEnlarged != widget.isEnlarged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  @override
  void dispose() {
    _down.dispose();
    _across.dispose();
    super.dispose();
  }

  double _heightOf(int page) {
    final (width, height) = widget.source.sizes[page - 1];
    return _width * height / width;
  }

  /// Brings the chosen line, or else the first to look at, near the middle.
  void _show({bool isFirst = false}) {
    if (!mounted || !_down.hasClients) return;
    final line = widget.chosen?.$1 ?? (isFirst ? widget.toLookAt.firstOrNull : null);
    final spot = _spots.where((spot) => spot.line == line).firstOrNull;
    if (spot == null) return;
    final position = _down.position, view = position.viewportDimension;
    final height = _heightOf(spot.page), top = _tops[spot.page - 1];
    final from = top + spot.box.top * height, to = top + spot.box.bottom * height;
    const room = 40.0;
    if (from - room >= position.pixels && to + room <= position.pixels + view) return;
    final middle = ((from + to - view) / 2).clamp(0.0, position.maxScrollExtent);
    if (isFirst) {
      _down.jumpTo(middle);
    } else {
      _down.animateTo(middle, duration: motion(context, 160), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fits = min(box.maxWidth - 2 * _edge, 900.0).floorToDouble();
      _width = widget.isEnlarged ? max(fits * 1.7, 700).floorToDouble() : fits;
      final sizes = widget.source.sizes;
      var top = 0.0;
      _tops = [
        for (var page = 1; page <= sizes.length; page++)
          (top, top += _heightOf(page) + _between).$1,
      ];
      final sheet = SizedBox(
        width: max(_width + 2 * _edge, box.maxWidth),
        child: ListView.builder(
          controller: _down,
          padding: const EdgeInsets.only(bottom: _edge),
          itemCount: sizes.length,
          itemExtentBuilder: (i, _) => i < sizes.length ? _heightOf(i + 1) + _between : null,
          itemBuilder: (context, i) => Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: _width, height: _heightOf(i + 1), child: _page(i + 1)),
          ),
        ),
      );
      if (!widget.isEnlarged) return sheet;
      return Scrollbar(
        controller: _across,
        notificationPredicate: (scroll) => scroll.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _across,
          scrollDirection: Axis.horizontal,
          child: sheet,
        ),
      );
    },
  );

  Widget _page(int page) {
    final spots = _spots.where((spot) => spot.page == page).toList();
    _Spot? at(Offset place) {
      final height = _heightOf(page);
      final x = place.dx / _width, y = place.dy / height, room = 3 / height;
      for (final spot in spots) {
        final Rect(:left, :right, :top, :bottom) = spot.box;
        if (y >= top - room && y <= bottom + room && x >= left - 0.02 && x <= right + 0.02) {
          return spot;
        }
      }
      return null;
    }

    bool isMarked(_Spot spot) => switch (widget.chosen) {
      (final first, final last) => spot.line >= first && spot.line <= last,
      null => false,
    };
    return MouseRegion(
      onHover: (event) => _hover(page, at(event.localPosition)?.line),
      onExit: (_) => _hover(page, null),
      child: GestureDetector(
        excludeFromSemantics: true,
        onTapUp: (tap) {
          if (at(tap.localPosition) case final spot?) widget.onChoose(spot.line);
        },
        child: Semantics(
          image: true,
          label: 'Page $page of ${widget.source.sizes.length}',
          child: _PagePicture(
            fileId: widget.fileId,
            page: page,
            marks: [
              for (final spot in spots)
                if (isMarked(spot))
                  (spot.box, Tones.mark)
                else if (_hovered == (page, spot.line))
                  (spot.box, Tones.hovered),
            ],
            outlines: [
              for (final spot in spots)
                if (widget.toLookAt.contains(spot.line)) spot.box,
            ],
          ),
        ),
      ),
    );
  }

  void _hover(int page, int? line) {
    final hovered = line == null ? null : (page, line);
    if (hovered != _hovered) setState(() => _hovered = hovered);
  }
}

/// Draws a page once it is on screen, as sharp as the screen is.
class _PagePicture extends StatefulWidget {
  const _PagePicture({
    required this.fileId,
    required this.page,
    required this.marks,
    required this.outlines,
  });
  final String fileId;
  final int page;
  final List<(Rect, Color)> marks;
  final List<Rect> outlines;

  @override
  State<_PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<_PagePicture> {
  ui.Image? _image;
  int _asked = 0;
  bool _failed = false;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _image?.dispose();
    super.dispose();
  }

  /// The last picture stays, stretched, until the next is there. That is only drawn once the window
  /// isn't being resized any more.
  void _need(double width) {
    final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
    if (pixels == _asked) return;
    _asked = pixels;
    final ledger = App.of(context).ledger;
    _wait?.cancel();
    if (_image == null) {
      unawaited(_draw(ledger, pixels));
    } else {
      _wait = Timer(const Duration(milliseconds: 120), () => unawaited(_draw(ledger, pixels)));
    }
  }

  Future<void> _draw(LedgerModel ledger, int pixels) async {
    try {
      final page = await ledger.ask(PageQuery(widget.fileId, widget.page, width: pixels));
      if (!mounted || pixels != _asked) return;
      if (page == null) return setState(() => _failed = true);
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        page.pixels,
        page.width,
        page.height,
        ui.PixelFormat.bgra8888,
        done.complete,
      );
      final image = await done.future;
      if (!mounted || pixels != _asked) return image.dispose();
      final last = _image;
      setState(() => _image = image);
      last?.dispose();
    } on LedgerTrouble {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _need(box.maxWidth);
      return DecoratedBox(
        decoration: const BoxDecoration(
          color: Tones.page,
          boxShadow: [BoxShadow(color: Tones.shadow, offset: Offset(0, 1), blurRadius: 3)],
        ),
        child: _failed
            ? const Center(
                child: Text('This page can’t be drawn', style: TextStyle(color: Tones.onPage2)),
              )
            : CustomPaint(
                size: Size.infinite,
                painter: _PagePainter(_image, widget.marks, widget.outlines),
              ),
      );
    },
  );
}

class _PagePainter extends CustomPainter {
  const _PagePainter(this.image, this.marks, this.outlines);
  final ui.Image? image;
  final List<(Rect, Color)> marks;
  final List<Rect> outlines;

  @override
  void paint(Canvas canvas, Size size) {
    if (image case final image?) {
      paintImage(
        canvas: canvas,
        rect: Offset.zero & size,
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    }
    Rect place(Rect box, double room) => Rect.fromLTRB(
      box.left * size.width - room * 2,
      box.top * size.height - room,
      box.right * size.width + room * 2,
      box.bottom * size.height + room,
    );
    for (final (box, color) in marks) {
      // Like a marker: what is printed stays dark.
      canvas.drawRect(
        place(box, 2.5),
        Paint()
          ..color = color
          ..blendMode = BlendMode.multiply,
      );
    }
    for (final box in outlines) {
      canvas.drawRect(
        place(box, 3.5),
        Paint()
          ..color = Tones.light.gap
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.image != image || !_isSame(old.marks, marks) || !_isSame(old.outlines, outlines);

  static bool _isSame(List<Object> a, List<Object> b) =>
      a.length == b.length && [for (final (i, x) in a.indexed) x == b[i]].every((same) => same);
}
