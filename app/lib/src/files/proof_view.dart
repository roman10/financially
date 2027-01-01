import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Whether the rows of an account in a file add up to what its bank says, and what is missing.
class ProofView extends StatelessWidget {
  const ProofView(this.part, {required this.unread, super.key});
  final FilePart part;

  /// How many lines of the file couldn't be read.
  final int unread;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (part.more != null) ...[_Sum(part), _Bar(part)],
        _Said(part, unread: unread),
      ],
    ),
  );
}

/// `1,862.40 Last bill + 780.01 Charges − 1,894.30 Paid, refunded = 748.11 Your rows`, and what the
/// bank says at the right.
class _Sum extends StatelessWidget {
  const _Sum(this.part);
  final FilePart part;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final FilePart(:opening, :more, :less, :reached, :closing) = part;
    final (before, added, taken) = switch (part) {
      FilePart(isCard: true) => ('Last bill', 'Charges', 'Paid, refunded'),
      FilePart(isOwed: true) => ('Owed before', 'Added', 'Paid'),
      _ => ('Before', 'In', 'Out'),
    };
    // The rows lead to what the bank says, so it is what they come to.
    final isSame = reached != null && reached == closing;
    final figures = [
      if (opening != null) _Figure('', opening, before),
      if (more != null) _Figure(opening == null ? '' : '+', more, added),
      if (less != null) _Figure(opening == null ? '' : '−', less, taken),
      if (isSame)
        _Figure('=', closing!, 'Bank says')
      else if (reached != null)
        _Figure('=', reached, 'Your rows'),
    ];
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 20,
        children: [
          Expanded(
            child: Wrap(spacing: opening == null ? 20 : 7, runSpacing: 6, children: figures),
          ),
          if (closing != null && !isSame) _Figure('', closing, 'Bank says'),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.sign, this.money, this.label);

  /// Before the number.
  final String sign;
  final Money money;
  final String label;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 7,
    children: [
      if (sign.isNotEmpty) Text(sign, style: type(15, height: 1.35, color: context.tones.ink3)),
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(money.number, style: type(15, weight: 600, height: 1.35)),
          Text(label, style: Type.small.copyWith(color: context.tones.ink2)),
        ],
      ),
    ],
  );
}

/// How much of what the bank says the rows come to, with the rest hatched.
class _Bar extends StatelessWidget {
  const _Bar(this.part);
  final FilePart part;

  /// Null if there is nothing to compare with.
  double? get _filled {
    final FilePart(:state, :reached, :closing, :missing) = part;
    if (state == FileState.proven) return 1;
    if (missing == null) return null;
    double size(Money? money) => double.parse('${money?.amount ?? 0}');
    final a = size(reached), b = size(closing);
    // Where the two can't be parts of one bar, what is missing is still seen.
    if (a <= 0 || b <= 0) return 0.7;
    return (min(a, b) / max(a, b)).clamp(0.04, 0.96);
  }

  @override
  Widget build(BuildContext context) {
    final filled = _filled;
    return ExcludeSemantics(
      child: SizedBox(
        height: 12,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(part.title),
          tween: Tween(begin: 0, end: filled ?? 0),
          duration: motion(context, 500),
          curve: Curves.easeOutCubic,
          builder: (context, part, _) => CustomPaint(
            painter: _BarPainter(filled == null ? null : part, filled == 1, context.tones),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.filled, this.isProven, this.tones);
  final double? filled;
  final bool isProven;
  final Tones tones;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final filled = this.filled;
    if (filled == null) return DashedEdge(tones.line2, stroke: 1.5, radius: 3).paint(canvas, size);
    canvas.clipRRect(RRect.fromRectAndRadius(all, const Radius.circular(3)));
    if (isProven) {
      canvas.drawRect(all, Paint()..color = tones.proofWash);
    } else {
      canvas.drawRect(all, Paint()..color = tones.gapWash);
      final stripe = Paint()
        ..color = tones.gap
        ..strokeWidth = 2;
      for (var x = -size.height; x < size.width; x += 7) {
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height * 0.47, 0), stripe);
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * filled, size.height),
      Paint()..color = isProven ? tones.proof : tones.ink,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.filled != filled || old.isProven != isProven || old.tones != tones;
}

/// The same in words.
class _Said extends StatelessWidget {
  const _Said(this.part, {required this.unread});
  final FilePart part;
  final int unread;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final tones = context.tones;
    final (title, text, color) = switch (part.state) {
      FileState.proven => ('Proven.', _whyProven, tones.proof),
      FileState.missing => (
        part.missing == null
            ? 'The rows don’t add up.'
            : '${Money(part.missing!.amount.abs(), part.missing!.currency).text} is missing.',
        _whereMissing,
        tones.gap,
      ),
      FileState.unproven when unread > 0 => (
        '${counted(unread, 'line')} couldn’t be read.',
        'Rows can be missing. Compare ${unread == 1 ? 'it' : 'them'} with the rows here.',
        tones.gap,
      ),
      FileState.unproven || FileState.unread => ('Read, but not proven.', _whyNot, tones.ink),
    };
    return Row(
      spacing: 12,
      children: [
        if (part.state == FileState.proven)
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: tones.proof, shape: BoxShape.circle),
            child: Center(child: GlyphIcon(Glyph.tick, color: tones.onInk, size: 18, stroke: 2.2)),
          ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: type(13, weight: 640, color: color),
                ),
                TextSpan(text: ' $text'),
              ],
            ),
            style: type(13, color: part.state == FileState.proven ? tones.proof : tones.ink),
          ),
        ),
      ],
    );
  }

  String get _whyProven {
    final FilePart(:proof, :closing, :off) = part;
    if (proof == Proof.addsUp && closing != null) {
      return 'Rows add up to the bank’s balance of ${closing.text}.';
    }
    if (proof == Proof.doesNotAddUp && off != null) {
      return 'This file alone is off by ${off.text}, but its rows fit the balances in the files '
          'before and after it.';
    }
    return 'Rows fit the bank’s balances before and after them.';
  }

  String get _whereMissing {
    if (part.missingLine case final line?) {
      final where = line.page == null ? 'Line ${line.line}' : 'Page ${line.page}';
      return '$where has a line for exactly that amount, and it couldn’t be read.';
    }
    if (unread > 0) return '${counted(unread, 'line')} couldn’t be read, so look there first.';
    return 'The bank counts it, but no line in this file shows it. Look for it on the bank’s site.';
  }

  String get _whyNot => part.proof == Proof.noBalance
      ? 'This bank leaves balances out of the file, so there is nothing to check against. '
            '${part.rows.length == 1 ? 'Its one line was read.' : 'All ${part.rows.length} lines were read.'}'
      : 'One balance isn’t enough to check these rows. The next file of this account can prove them.';
}
