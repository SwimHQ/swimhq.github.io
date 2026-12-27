import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/dues_screen.dart';
import 'common.dart';

/// This month's dues in numbers, from the database's dues_summary.
class DuesSummary {
  DuesSummary({
    required this.month,
    required this.dueDate,
    required this.started,
    required this.owing,
    required this.paid,
    required this.free,
    this.expected,
    this.collected,
  });

  factory DuesSummary.fromRow(Map<String, dynamic> r) => DuesSummary(
    month: DateTime.parse(r['month'] as String),
    dueDate: DateTime.parse(r['due_date'] as String),
    started: r['started'] == true,
    owing: (r['owing'] as num?)?.toInt() ?? 0,
    paid: (r['paid'] as num?)?.toInt() ?? 0,
    free: (r['free'] as num?)?.toInt() ?? 0,
    expected: r['expected'] as num?,
    collected: r['collected'] as num?,
  );

  final DateTime month;
  final DateTime dueDate;

  /// False before the month dues start.
  final bool started;

  /// Swimmers who pay something this month.
  final int owing;
  final int paid;

  /// Free or "care of": they pay nothing.
  final int free;

  /// Pesos: only for the head coach and secretaries (null for others).
  final num? expected;
  final num? collected;

  int get unpaid => owing - paid;

  /// 0 to 100, or null when nobody pays.
  int? get percent => owing == 0 ? null : (paid * 100 / owing).round();
}

/// "Payment summary" on the Team Dashboard: how many families have paid
/// this month, shown next to [besides] (the attendance summary) on wide
/// screens and under it on phones. When the club doesn't track dues (or
/// the dues SQL update hasn't been run, or this coach isn't the head coach
/// or a secretary) only [besides] shows, full width.
class DuesSummaryCard extends StatefulWidget {
  const DuesSummaryCard({
    super.key,
    required this.club,
    required this.besides,
    this.under,
    this.refreshCount = 0,
  });
  final Membership club;
  final Widget besides;

  /// Shown under both cards, full width. The Team Dashboard puts today's
  /// training here.
  final Widget? under;
  final int refreshCount;

  @override
  State<DuesSummaryCard> createState() => _DuesSummaryCardState();
}

class _DuesSummaryCardState extends State<DuesSummaryCard> {
  late Future<DuesSummary?> _data = _load();

  Future<DuesSummary?> _load() async {
    try {
      final rows = await db.rpc(
        'dues_summary',
        params: {
          'p_club_id': widget.club.clubId,
          'p_month': dbDate(firstOfMonth(DateTime.now())),
        },
      );
      final list = rows as List;
      return list.isEmpty
          ? null
          : DuesSummary.fromRow(Map<String, dynamic>.from(list.first));
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(DuesSummaryCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DuesSummary?>(
      future: _data,
      builder: (context, snapshot) {
        final d = snapshot.data;
        // Only the head coach, secretaries and school admins get the
        // amounts back; other coaches don't see the card at all.
        final under = widget.under;
        if (d == null || d.expected == null) {
          if (under == null) return widget.besides;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [widget.besides, const Divider(height: 32), under],
          );
        }
        final card = _card(context, d);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SideBySide(left: widget.besides, right: card),
            if (under != null) ...[const SizedBox(height: 16), under],
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, DuesSummary d) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final money = d.expected != null;
    Widget line(String label, String value, {Color? colour}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: text.titleSmall?.copyWith(color: colour)),
        ],
      ),
    );
    final overdue = d.started && dateOnly().isAfter(d.dueDate);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Head coach and secretaries can open the Dues list from here.
        onTap: money
            ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DuesScreen(club: widget.club),
                ),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            // Beside a taller attendance card, the lines spread out to fill
            // this one instead of leaving a gap at the bottom.
            mainAxisAlignment: d.started
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Payment summary', style: text.titleMedium),
                      ),
                      if (money) const Icon(Icons.chevron_right),
                    ],
                  ),
                  Text(
                    '${monthLabel(d.month)}  ·  due ${formatDayShort(d.dueDate)}',
                    style: text.bodySmall,
                  ),
                ],
              ),
              if (!d.started)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Dues haven\'t started yet this month.'),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${d.paid} of ${d.owing} paid',
                        style: text.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: d.owing == 0 ? 0 : d.paid / d.owing,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ),
                ),
                line(
                  overdue ? 'Not paid (overdue)' : 'Not paid yet',
                  '${d.unpaid}',
                  colour: overdue && d.unpaid > 0
                      ? theme.colorScheme.error
                      : null,
                ),
                if (d.free > 0) line('Free, care of or on hold', '${d.free}'),
                if (money) ...[
                  line('Collected', formatPeso(d.collected ?? 0)),
                  line('Expected this month', formatPeso(d.expected ?? 0)),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Puts [left] and [right] side by side on wide screens (tablet,
/// computer), equally tall, and one under the other on phones.
class SideBySide extends StatelessWidget {
  const SideBySide({super.key, required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 760
          ? _EqualHeights(children: [left, right])
          : Column(children: [left, right]),
    );
  }
}

/// Two or more children in a row, equally wide, all as tall as the tallest.
/// (IntrinsicHeight guesses heights and gets it wrong for the attendance
/// card's buttons and slider, so this measures by really laying out.)
class _EqualHeights extends MultiChildRenderObjectWidget {
  const _EqualHeights({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeights();
}

class _EqualHeightsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualHeights extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EqualHeightsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EqualHeightsParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHeightsParentData) {
      child.parentData = _EqualHeightsParentData();
    }
  }

  @override
  void performLayout() {
    final children = getChildrenAsList();
    final width = constraints.maxWidth / children.length;
    var height = 0.0;
    for (final c in children) {
      c.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      if (c.size.height > height) height = c.size.height;
    }
    for (final (i, c) in children.indexed) {
      // A minimum, not a fixed height: a child with a fixed height wouldn't
      // tell us when it grows later (e.g. when its numbers arrive).
      c.layout(
        BoxConstraints(minWidth: width, maxWidth: width, minHeight: height),
        parentUsesSize: true,
      );
      (c.parentData! as _EqualHeightsParentData).offset = Offset(width * i, 0);
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
