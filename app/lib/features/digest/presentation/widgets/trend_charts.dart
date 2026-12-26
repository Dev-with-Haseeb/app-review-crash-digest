import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme.dart';
import '../../domain/digest.dart';

/// Hand-drawn charts (CustomPainter, no chart package — nothing extra
/// is vendored for offline builds). Both charts carry a Semantics
/// label summarising the data for screen readers.

String _shortDate(String date) =>
    date.length >= 10 ? date.substring(5) : date; // yyyy-MM-dd -> MM-dd

void _drawText(
  Canvas canvas,
  String text,
  Offset anchor, {
  required Color color,
  String? fontFamily,
  double fontSize = 10.5,
  TextAlign align = TextAlign.left,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style:
          TextStyle(color: color, fontSize: fontSize, fontFamily: fontFamily),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout();
  final dx = switch (align) {
    TextAlign.center => anchor.dx - painter.width / 2,
    TextAlign.right => anchor.dx - painter.width,
    _ => anchor.dx,
  };
  painter.paint(canvas, Offset(dx, anchor.dy - painter.height / 2));
}

/// Daily average-rating sparkline: line, area fill, dots, min/max
/// labels on the left axis, first/last dates along the bottom.
class RatingTrendChart extends StatelessWidget {
  const RatingTrendChart({super.key, required this.points});

  final List<TrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = points.first;
    final last = points.last;
    return Semantics(
      label: 'Rating trend chart. Average rating went from '
          '${first.avgRating.toStringAsFixed(1)} out of 5 on ${first.date} '
          'to ${last.avgRating.toStringAsFixed(1)} out of 5 on ${last.date}, '
          'across ${points.length} days.',
      child: SizedBox(
        height: 150,
        width: double.infinity,
        child: CustomPaint(
          painter: _RatingTrendPainter(
            points: points,
            lineColor: brandBlue,
            labelColor: scheme.onSurfaceVariant,
            gridColor: scheme.outlineVariant.withValues(alpha: 0.6),
            // So golden renders (Roboto loaded) don't fall back to the
            // blocky test font for painter-drawn labels.
            fontFamily: Theme.of(context).textTheme.bodySmall?.fontFamily,
          ),
        ),
      ),
    );
  }
}

class _RatingTrendPainter extends CustomPainter {
  _RatingTrendPainter({
    required this.points,
    required this.lineColor,
    required this.labelColor,
    required this.gridColor,
    this.fontFamily,
  });

  final List<TrendPoint> points;
  final String? fontFamily;
  final Color lineColor;
  final Color labelColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const leftPad = 34.0;
    const rightPad = 10.0;
    const topPad = 12.0;
    const bottomPad = 22.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;

    var minY = points.map((p) => p.avgRating).reduce(math.min);
    var maxY = points.map((p) => p.avgRating).reduce(math.max);
    // Pad the range so the line never touches the edges; keep the
    // scale inside the 1..5 rating domain.
    final span = math.max(maxY - minY, 0.5);
    minY = math.max(1, minY - span * 0.15);
    maxY = math.min(5, maxY + span * 0.15);
    if (maxY - minY < 0.5) {
      maxY = math.min(5, minY + 0.5);
    }

    Offset at(int i) {
      final x = leftPad + plotW * i / (points.length - 1);
      final t = (points[i].avgRating - minY) / (maxY - minY);
      return Offset(x, topPad + plotH * (1 - t));
    }

    // Gridlines + min/max labels.
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final value in [maxY, (minY + maxY) / 2, minY]) {
      final t = (value - minY) / (maxY - minY);
      final y = topPad + plotH * (1 - t);
      canvas.drawLine(
          Offset(leftPad, y), Offset(leftPad + plotW, y), gridPaint);
      _drawText(
        canvas,
        value.toStringAsFixed(1),
        Offset(leftPad - 6, y),
        color: labelColor,
        fontFamily: fontFamily,
        align: TextAlign.right,
      );
    }

    final offsets = [for (var i = 0; i < points.length; i++) at(i)];

    // Area fill under the line.
    final area = Path()..moveTo(offsets.first.dx, topPad + plotH);
    for (final o in offsets) {
      area.lineTo(o.dx, o.dy);
    }
    area
      ..lineTo(offsets.last.dx, topPad + plotH)
      ..close();
    canvas.drawPath(
      area,
      Paint()..color = lineColor.withValues(alpha: 0.12),
    );

    // Line + dots.
    final line = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (final o in offsets.skip(1)) {
      line.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (final o in offsets) {
      canvas.drawCircle(o, 3.5, Paint()..color = lineColor);
    }

    // First / last dates.
    final dateY = topPad + plotH + 12;
    _drawText(
        canvas, _shortDate(points.first.date), Offset(offsets.first.dx, dateY),
        color: labelColor, fontFamily: fontFamily, align: TextAlign.center);
    _drawText(
        canvas, _shortDate(points.last.date), Offset(offsets.last.dx, dateY),
        color: labelColor, fontFamily: fontFamily, align: TextAlign.center);
  }

  @override
  bool shouldRepaint(_RatingTrendPainter old) =>
      old.points != points ||
      old.lineColor != lineColor ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor ||
      old.fontFamily != fontFamily;
}

/// Daily volume bars: reviews in brand blue; crash events (when any)
/// overlaid as a narrower red bar in front of the review bar, with a
/// legend underneath.
class VolumeBarsChart extends StatelessWidget {
  const VolumeBarsChart({super.key, required this.bars});

  final List<VolumeBar> bars;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalReviews = bars.fold(0, (sum, b) => sum + b.reviews);
    final totalCrashes = bars.fold(0, (sum, b) => sum + b.crashEvents);
    return Semantics(
      label: 'Volume chart. $totalReviews reviews'
          '${totalCrashes > 0 ? ' and $totalCrashes crash events' : ''} '
          'over ${bars.length} days, from ${bars.first.date} '
          'to ${bars.last.date}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 150,
            width: double.infinity,
            child: CustomPaint(
              painter: _VolumeBarsPainter(
                bars: bars,
                reviewColor: brandBlue,
                crashColor: const Color(0xFFB42318),
                labelColor: scheme.onSurfaceVariant,
                gridColor: scheme.outlineVariant.withValues(alpha: 0.6),
                fontFamily: Theme.of(context).textTheme.bodySmall?.fontFamily,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            children: [
              _LegendSwatch(color: brandBlue, label: 'Reviews'),
              if (totalCrashes > 0)
                const _LegendSwatch(
                  color: Color(0xFFB42318),
                  label: 'Crash events',
                ),
            ],
          ),
          if (totalCrashes > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Each series scaled to its own peak: reviews '
              '${bars.map((b) => b.reviews).reduce(math.max)}/day, '
              'crash events '
              '${bars.map((b) => b.crashEvents).reduce(math.max)}/day.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

class _VolumeBarsPainter extends CustomPainter {
  _VolumeBarsPainter({
    required this.bars,
    required this.reviewColor,
    required this.crashColor,
    required this.labelColor,
    required this.gridColor,
    this.fontFamily,
  });

  final List<VolumeBar> bars;
  final String? fontFamily;
  final Color reviewColor;
  final Color crashColor;
  final Color labelColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    const leftPad = 34.0;
    const rightPad = 10.0;
    const topPad = 12.0;
    const bottomPad = 22.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    final baseline = topPad + plotH;

    // Reviews and crash events differ by orders of magnitude (a crash
    // spike would flatten the review bars to invisibility), so each
    // series is scaled to its own peak; the widget caption states
    // both peaks so the chart can't mislead.
    final maxReviews = bars.map((b) => b.reviews).reduce(math.max);
    final maxCrashes = bars.map((b) => b.crashEvents).reduce(math.max);
    final reviewScale = maxReviews <= 0 ? 1.0 : maxReviews.toDouble();
    final crashScale = maxCrashes <= 0 ? 1.0 : maxCrashes.toDouble();

    // Baseline + max label.
    canvas.drawLine(
      Offset(leftPad, baseline),
      Offset(leftPad + plotW, baseline),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1,
    );
    // Numeric peak label only when a single series is shown; with
    // both series the caption under the legend carries the peaks.
    if (maxCrashes == 0) {
      _drawText(
        canvas,
        maxReviews.toString(),
        Offset(leftPad - 6, topPad),
        color: labelColor,
        fontFamily: fontFamily,
        align: TextAlign.right,
      );
    }
    _drawText(
      canvas,
      '0',
      Offset(leftPad - 6, baseline),
      color: labelColor,
      fontFamily: fontFamily,
      align: TextAlign.right,
    );

    final slotW = plotW / bars.length;
    final barW = math.min(slotW * 0.62, 44.0);
    for (var i = 0; i < bars.length; i++) {
      final bar = bars[i];
      final centreX = leftPad + slotW * (i + 0.5);

      final reviewH = plotH * bar.reviews / reviewScale;
      if (reviewH > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(
                centreX - barW / 2, baseline - reviewH, barW, reviewH),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()..color = reviewColor,
        );
      }

      // Crash events overlay: narrower, in front, second colour.
      final crashH = plotH * bar.crashEvents / crashScale;
      if (crashH > 0) {
        final crashW = barW * 0.45;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(
                centreX - crashW / 2, baseline - crashH, crashW, crashH),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          Paint()..color = crashColor.withValues(alpha: 0.85),
        );
      }
    }

    // First / middle / last dates (skip middle when few bars).
    final dateY = baseline + 12;
    final labelIndexes = <int>{
      0,
      if (bars.length > 4) bars.length ~/ 2,
      bars.length - 1,
    };
    for (final i in labelIndexes) {
      _drawText(
        canvas,
        _shortDate(bars[i].date),
        Offset(leftPad + slotW * (i + 0.5), dateY),
        color: labelColor,
        fontFamily: fontFamily,
        align: TextAlign.center,
      );
    }
  }

  @override
  bool shouldRepaint(_VolumeBarsPainter old) =>
      old.bars != bars ||
      old.reviewColor != reviewColor ||
      old.crashColor != crashColor ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor ||
      old.fontFamily != fontFamily;
}

/// Horizontal bars for the 1..5 rating distribution.
class RatingDistributionBars extends StatelessWidget {
  const RatingDistributionBars({super.key, required this.distribution});

  /// Counts keyed by star rating 1..5.
  final Map<int, int> distribution;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxCount = distribution.values.fold(0, math.max);
    final total = distribution.values.fold(0, (a, b) => a + b);
    return Semantics(
      label: 'Rating distribution: '
          '${[
        for (var s = 5; s >= 1; s--) '$s stars: ${distribution[s] ?? 0}'
      ].join(', ')}'
          ' of $total reviews.',
      child: Column(
        children: [
          for (var star = 5; star >= 1; star--)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text('$star/5', style: theme.textTheme.bodySmall),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: maxCount == 0
                            ? 0
                            : (distribution[star] ?? 0) / maxCount,
                        minHeight: 10,
                        backgroundColor: theme
                            .colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                        valueColor: const AlwaysStoppedAnimation(brandBlue),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${distribution[star] ?? 0}',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
