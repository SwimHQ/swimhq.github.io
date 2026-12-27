import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';

/// A line graph of one swimmer's times in one event, oldest swim on the
/// left and newest on the right. Faster times sit lower, so a line going
/// down means the swimmer is getting faster. The best time is marked.
/// Drawn by hand so the app needs no chart package.
class TimesChart extends StatelessWidget {
  const TimesChart({super.key, required this.swims});

  /// The swims to draw, in any order.
  final List<SwimResult> swims;

  @override
  Widget build(BuildContext context) {
    final sorted = [...swims]..sort((a, b) => a.date.compareTo(b.date));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
          SizedBox(
            height: 200,
            width: double.infinity,
            child: Semantics(
              image: true,
              label:
                  'Graph of times: ${[for (final s in sorted) '${formatSwimTime(s.timeCs)} on ${formatDate(s.date)}'].join(', ')}',
              child: CustomPaint(
                painter: _TimesPainter(
                  swims: sorted,
                  line: scheme.primary,
                  best: scheme.tertiary,
                  grid: scheme.outlineVariant,
                  label: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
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
  });

  final List<SwimResult> swims;
  final Color line;
  final Color best;
  final Color grid;
  final TextStyle label;

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(text: s, style: label),
    textDirection: TextDirection.ltr,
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
    final left =
        (fastLabel.width > slowLabel.width
            ? fastLabel.width
            : slowLabel.width) +
        8;
    const top = 8.0;
    final bottom = size.height - fastLabel.height - 8;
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
      tp.paint(canvas, Offset(left - 8 - tp.width, y - tp.height / 2));
      if (slowest == fastest) break;
    }

    // First and last dates under the graph.
    final firstLabel = _text(formatDate(swims.first.date));
    firstLabel.paint(
      canvas,
      Offset(
        (xOf(swims.first.date) - firstLabel.width / 2).clamp(
          0,
          size.width - firstLabel.width,
        ),
        bottom + 6,
      ),
    );
    if (days > 0) {
      final lastLabel = _text(formatDate(swims.last.date));
      lastLabel.paint(canvas, Offset(size.width - lastLabel.width, bottom + 6));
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
  }

  @override
  bool shouldRepaint(_TimesPainter old) =>
      old.swims != swims || old.line != line || old.label != label;
}
