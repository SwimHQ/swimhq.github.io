import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';

/// A line graph of one swimmer's attendance %, one point per week or month,
/// oldest on the left. Points below [lowAttendancePercent] are red, and a
/// dashed line marks [lowAttendancePercent]. Weeks or months with no marks
/// leave a gap. Tap a point to see its numbers. Drawn by hand so the app
/// needs no chart package.
class AttendanceChart extends StatefulWidget {
  const AttendanceChart({
    super.key,
    required this.periods,
    required this.period,
  });

  /// Oldest first, as [attendanceByPeriod] returns them.
  final List<AttendancePeriod> periods;

  /// 'week' or 'month'.
  final String period;

  @override
  State<AttendanceChart> createState() => _AttendanceChartState();
}

class _AttendanceChartState extends State<AttendanceChart> {
  int? _selected;

  int? get _latestWithMarks {
    for (var i = widget.periods.length - 1; i >= 0; i--) {
      if (widget.periods[i].summary.percent != null) return i;
    }
    return null;
  }

  @override
  void didUpdateWidget(AttendanceChart old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period || old.periods != widget.periods) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = _selected ?? _latestWithMarks;
    final good = BrandPalette.of(context).success;
    final low = scheme.error;
    final painter = _AttendancePainter(
      periods: widget.periods,
      period: widget.period,
      selected: selected,
      line: scheme.primary,
      good: good,
      low: low,
      grid: scheme.outlineVariant,
      label: theme.textTheme.bodySmall!.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );

    String detail = 'Tap a point to see its numbers.';
    Color? detailColour;
    if (selected != null) {
      final p = widget.periods[selected];
      final pct = p.summary.percent;
      final marks = p.summary.counts.values.fold(0, (a, b) => a + b);
      detail =
          '${p.longLabel(widget.period)}: '
          '${pct == null ? 'no marks' : '$pct%'}'
          '${marks == 0 ? '' : '  ·  $marks ${marks == 1 ? 'mark' : 'marks'}'}';
      if (pct != null) detailColour = pct < lowAttendancePercent ? low : good;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  detail,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: detailColour,
                  ),
                ),
              ),
              // The same as tapping a point, for keyboards and screen
              // readers.
              IconButton(
                tooltip: 'Earlier ${widget.period}',
                icon: const Icon(Icons.chevron_left),
                onPressed: selected == null || selected == 0
                    ? null
                    : () => setState(() => _selected = selected - 1),
              ),
              IconButton(
                tooltip: 'Later ${widget.period}',
                icon: const Icon(Icons.chevron_right),
                onPressed:
                    selected == null || selected == widget.periods.length - 1
                    ? null
                    : () => setState(() => _selected = selected + 1),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapDown: (d) {
                  final i = painter.nearestIndex(
                    d.localPosition.dx,
                    box.maxWidth,
                  );
                  if (i != null) setState(() => _selected = i);
                },
                child: Semantics(
                  image: true,
                  label:
                      'Attendance graph: ${[for (final p in widget.periods)
                        if (p.summary.percent != null) '${p.longLabel(widget.period)} ${p.summary.percent}%'].join(', ')}',
                  child: CustomPaint(painter: painter, size: box.biggest),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttendancePainter extends CustomPainter {
  _AttendancePainter({
    required this.periods,
    required this.period,
    required this.selected,
    required this.line,
    required this.good,
    required this.low,
    required this.grid,
    required this.label,
  });

  final List<AttendancePeriod> periods;
  final String period;
  final int? selected;
  final Color line;
  final Color good;
  final Color low;
  final Color grid;
  final TextStyle label;

  static const _top = 8.0;
  static const _right = 8.0;

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(text: s, style: label),
    textDirection: TextDirection.ltr,
  )..layout();

  double get _left => _text('100%').width + 8;

  double _xOf(int i, double width) {
    final plotW = width - _right - _left;
    // Leave half a step at each end so the first and last dots aren't cut.
    final step = plotW / periods.length;
    return _left + step * (i + 0.5);
  }

  /// The period whose point is closest to [dx], or null if none.
  int? nearestIndex(double dx, double width) {
    if (periods.isEmpty) return null;
    var best = 0;
    var bestGap = double.infinity;
    for (var i = 0; i < periods.length; i++) {
      final gap = (_xOf(i, width) - dx).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = i;
      }
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (periods.isEmpty) return;
    final left = _left;
    final right = size.width - _right;
    final labelH = _text('0').height;
    final bottom = size.height - labelH - 8;
    final plotH = bottom - _top;
    double yOf(int pct) => bottom - plotH * pct / 100;

    // Grid lines at 0%, 50% and 100%, and a dashed line at the red threshold (70%).
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final pct in [0, 50, 100]) {
      final y = yOf(pct);
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
      final tp = _text('$pct%');
      tp.paint(canvas, Offset(left - 6 - tp.width, y - tp.height / 2));
    }
    final lowY = yOf(lowAttendancePercent);
    final dash = Paint()
      ..color = low.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var x = left; x < right; x += 8) {
      canvas.drawLine(
        Offset(x, lowY),
        Offset((x + 4).clamp(left, right), lowY),
        dash,
      );
    }
    final lowLabel = _text('$lowAttendancePercent%');
    lowLabel.paint(
      canvas,
      Offset(left - 6 - lowLabel.width, lowY - lowLabel.height / 2),
    );

    // Labels under the graph, spaced so they don't overlap.
    final widest = _text(period == 'week' ? '30 Sep' : 'Sep').width + 12;
    final room = ((right - left) / widest).floor().clamp(1, periods.length);
    final every = (periods.length / room).ceil();
    for (var i = 0; i < periods.length; i += every) {
      final tp = _text(periods[i].shortLabel(period));
      final x = (_xOf(i, size.width) - tp.width / 2).clamp(
        0.0,
        size.width - tp.width,
      );
      tp.paint(canvas, Offset(x, bottom + 6));
    }

    // The line, broken where a week or month has no marks.
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    Offset? prev;
    for (var i = 0; i < periods.length; i++) {
      final pct = periods[i].summary.percent;
      if (pct == null) {
        prev = null;
        continue;
      }
      final p = Offset(_xOf(i, size.width), yOf(pct));
      if (prev != null) canvas.drawLine(prev, p, linePaint);
      prev = p;
    }

    // The dots: green, or red below 70%. The tapped one is bigger.
    for (var i = 0; i < periods.length; i++) {
      final pct = periods[i].summary.percent;
      if (pct == null) continue;
      final p = Offset(_xOf(i, size.width), yOf(pct));
      final colour = pct < lowAttendancePercent ? low : good;
      if (i == selected) {
        canvas.drawCircle(
          p,
          8,
          Paint()..color = colour.withValues(alpha: 0.25),
        );
      }
      canvas.drawCircle(p, i == selected ? 5.5 : 4, Paint()..color = colour);
    }
  }

  @override
  bool shouldRepaint(_AttendancePainter old) =>
      old.periods != periods ||
      old.period != period ||
      old.selected != selected ||
      old.line != line ||
      old.label != label;
}
