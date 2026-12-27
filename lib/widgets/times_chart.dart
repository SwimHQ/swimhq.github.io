import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';

/// A line graph of one swimmer's times in one event, oldest swim on the
/// left and newest on the right. Faster times sit lower, so a line going
/// down means the swimmer is getting faster. The best time is marked.
/// Drawn by hand so the app needs no chart package.
class TimesChart extends StatelessWidget {
  const TimesChart({super.key, required this.swims}) : labelled = false;

  /// The same graph for inside a card: no heading, and the times written
  /// at the dots where there is room.
  const TimesChart.labelled({super.key, required this.swims}) : labelled = true;

  /// The swims to draw, in any order.
  final List<SwimResult> swims;
  final bool labelled;

  @override
  Widget build(BuildContext context) {
    final sorted = [...swims]..sort((a, b) => a.date.compareTo(b.date));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final graph = SizedBox(
      height: labelled ? 190 : 200,
      width: double.infinity,
      child: Semantics(
        image: true,
        label:
            'Graph of times: ${[for (final s in sorted) '${formatSwimTime(s.timeCs)} on ${formatDate(s.date)}'].join(', ')}',
        child: CustomPaint(
          painter: _TimesPainter(
            swims: sorted,
            line: scheme.primary,
            best: labelled ? scheme.primary : scheme.tertiary,
            grid: scheme.outlineVariant,
            label: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            timeLabel: labelled
                ? theme.textTheme.titleSmall!.copyWith(color: scheme.onSurface)
                : null,
            scaler: labelled
                ? MediaQuery.textScalerOf(context)
                : TextScaler.noScaling,
          ),
        ),
      ),
    );
    if (labelled) return graph;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Times over time (lower = faster)',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          graph,
        ],
      ),
    );
  }
}

class _TimesPainter extends CustomPainter {
  _TimesPainter({
    required this.swims,
    required this.line,
    required this.best,
    required this.grid,
    required this.label,
    required this.timeLabel,
    required this.scaler,
  });

  final List<SwimResult> swims;
  final Color line;
  final Color best;
  final Color grid;
  final TextStyle label;

  /// How to write the times at the dots. Null = beside the graph instead.
  final TextStyle? timeLabel;
  final TextScaler scaler;

  TextPainter _text(String s, [TextStyle? style]) => TextPainter(
    text: TextSpan(text: s, style: style ?? label),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    if (swims.isEmpty) return;
    final times = [for (final s in swims) s.timeCs];
    final fastest = times.reduce((a, b) => a < b ? a : b);
    final slowest = times.reduce((a, b) => a > b ? a : b);

    // Room on the left for time labels and at the bottom for dates.
    final fastLabel = _text(formatSwimTime(fastest));
    final slowLabel = _text(formatSwimTime(slowest));
    final timeStyle = timeLabel;
    final left = timeStyle != null
        ? 8.0
        : (fastLabel.width > slowLabel.width
                  ? fastLabel.width
                  : slowLabel.width) +
              8;
    // Room above and under the dots for their times.
    final timeRoom = timeStyle == null ? 0.0 : _text('0', timeStyle).height + 8;
    final top = timeStyle == null ? 8.0 : timeRoom + 4;
    final bottom =
        size.height - fastLabel.height - (timeStyle == null ? 8 : timeRoom + 8);
    const rightPad = 8.0;
    final right = size.width - rightPad;
    final plotW = right - left;
    final plotH = bottom - top;

    // Times: slowest at the top, fastest at the bottom. If every time is
    // the same, draw them across the middle.
    double yOf(int cs) => slowest == fastest
        ? top + plotH / 2
        : top + plotH * (slowest - cs) / (slowest - fastest);

    // Dates: spread by real days, so long gaps look long.
    final firstDay = swims.first.date;
    final days = swims.last.date.difference(firstDay).inDays;
    double xOf(DateTime d) => days == 0
        ? left + plotW / 2
        : left + plotW * d.difference(firstDay).inDays / days;

    // Grid lines and labels for the fastest and slowest times.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final (cs, tp) in [(fastest, fastLabel), (slowest, slowLabel)]) {
      final y = yOf(cs);
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
      if (timeStyle == null) {
        tp.paint(canvas, Offset(left - 8 - tp.width, y - tp.height / 2));
      }
      if (slowest == fastest) break;
    }

    // First and last dates under the graph.
    final dateTop = bottom + (timeStyle == null ? 6 : timeRoom + 6);
    final firstLabel = _text(formatDate(swims.first.date));
    firstLabel.paint(
      canvas,
      Offset(
        (xOf(swims.first.date) - firstLabel.width / 2).clamp(
          0,
          size.width - firstLabel.width,
        ),
        dateTop,
      ),
    );
    if (days > 0) {
      final lastLabel = _text(formatDate(swims.last.date));
      lastLabel.paint(canvas, Offset(size.width - lastLabel.width, dateTop));
    }

    // The line and the dots.
    final points = [for (final s in swims) Offset(xOf(s.date), yOf(s.timeCs))];
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    if (points.length > 1) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, linePaint);
    }
    final dot = Paint()..color = line;
    final bestDot = Paint()..color = best;
    for (final (i, p) in points.indexed) {
      final isBest = swims[i].timeCs == fastest;
      canvas.drawCircle(p, isBest ? 6 : 4, isBest ? bestDot : dot);
    }
    if (timeStyle != null) _paintTimes(canvas, size, points, timeStyle);
  }

  /// Writes each time above its dot: the fastest, the newest and the
  /// first swim, then the others, each where it doesn't touch the line or
  /// another time.
  void _paintTimes(
    Canvas canvas,
    Size size,
    List<Offset> points,
    TextStyle style,
  ) {
    var fastest = 0;
    for (var i = 1; i < swims.length; i++) {
      if (swims[i].timeCs <= swims[fastest].timeCs) fastest = i;
    }
    final used = <Rect>[];
    for (final i in {
      fastest,
      swims.length - 1,
      0,
      for (var i = 1; i < swims.length - 1; i++) i,
    }) {
      final tp = _text(formatSwimTime(swims[i].timeCs), style);
      final x = (points[i].dx - tp.width / 2)
          .clamp(0, size.width - tp.width)
          .toDouble();
      // Above the dot, or else under it.
      for (final y in [points[i].dy - tp.height - 7, points[i].dy + 8]) {
        final at = Offset(x, y);
        final box = (at & tp.size).inflate(2);
        if (used.any(box.overlaps) || _lineCrosses(points, box)) continue;
        used.add(box);
        tp.paint(canvas, at);
        break;
      }
    }
  }

  /// Whether the line through [points] runs through [box].
  static bool _lineCrosses(List<Offset> points, Rect box) {
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      if (box.contains(a)) return true;
      if (i == 0) continue;
      final from = points[i - 1];
      // Checking every other pixel is close enough for words.
      final steps = ((a - from).distance / 2).ceil();
      for (var k = 1; k < steps; k++) {
        if (box.contains(Offset.lerp(from, a, k / steps)!)) return true;
      }
    }
    return false;
  }

  @override
  bool shouldRepaint(_TimesPainter old) =>
      old.swims != swims ||
      old.line != line ||
      old.label != label ||
      old.timeLabel != timeLabel ||
      old.scaler != scaler;
}
