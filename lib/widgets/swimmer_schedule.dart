import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'common.dart';

/// One swimmer's training for the next [days] days. It follows the group
/// the swimmer is in on each date, so after a move (or a planned move) it
/// shows the new group's sessions from the move date. With [nextOnly],
/// shows just the next training session and a "Show all" button that opens
/// the full list in place. [firstDays] does the same with the sessions of
/// the first few days.
class SwimmerSchedule extends StatefulWidget {
  const SwimmerSchedule({
    super.key,
    required this.swimmerId,
    this.days = 14,
    this.nextOnly = false,
    this.firstDays,
  });
  final String swimmerId;
  final int days;
  final bool nextOnly;
  final int? firstDays;

  @override
  State<SwimmerSchedule> createState() => _SwimmerScheduleState();
}

class _SwimmerScheduleState extends State<SwimmerSchedule> {
  late Future<List<ScheduleEntry>> _entries = _load();
  bool _showAll = false;

  Future<List<ScheduleEntry>> _load() async {
    final from = dateOnly();
    final rows = await db.rpc(
      'swimmer_schedule',
      params: {
        'p_swimmer_id': widget.swimmerId,
        'p_from': dbDate(from),
        'p_to': dbDate(from.add(Duration(days: widget.days - 1))),
      },
    );
    return [for (final r in rows as List) ScheduleEntry.fromRow(r)]..sort(
      byDayThenStart((e) => e.date.millisecondsSinceEpoch, (e) => e.start),
    );
  }

  @override
  void didUpdateWidget(SwimmerSchedule old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId) _entries = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ScheduleEntry>>(
      future: _entries,
      builder: (context, snapshot) {
        final entries = snapshot.data;
        if (entries == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() => _entries = _load()),
          );
        }
        if (entries.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text('No training on the calendar yet.'),
          );
        }
        final scheme = Theme.of(context).colorScheme;
        // Show the group name only when it changes inside the range.
        final manyGroups = entries.map((e) => e.groupId).toSet().length > 1;
        final firstDays = widget.firstDays;
        final canCollapse = widget.nextOnly || firstDays != null;
        final collapsed = canCollapse && !_showAll;
        final next = collapsed && widget.nextOnly ? nextSession(entries) : null;
        final shown = !collapsed
            ? entries
            : firstDays != null
            ? entries
                  .where(
                    (e) => e.date.isBefore(
                      dateOnly().add(Duration(days: firstDays)),
                    ),
                  )
                  .toList()
            : next == null
            ? const <ScheduleEntry>[]
            : [next];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  firstDays != null
                      ? 'No training in the next $firstDays days.'
                      : 'No training coming up in the next 2 weeks.',
                ),
              ),
            for (final e in shown)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: Icon(
                  e.isRest
                      ? Icons.beach_access
                      : e.isCancelled
                      ? Icons.event_busy
                      : Icons.pool,
                  color: e.isCancelled ? scheme.error : scheme.primary,
                ),
                // One line: day, time and the session's name.
                title: Text(
                  [
                    formatDayShort(e.date),
                    if (e.isRest)
                      e.note ?? 'Rest day'
                    else
                      timeRange(e.start!, e.end!),
                    if (!e.isRest && e.label != null) e.label!,
                  ].join('  ·  '),
                  style: e.isCancelled
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
                subtitle: () {
                  final parts = [
                    if (manyGroups) e.groupName,
                    if (e.venue != null) e.venue!,
                    if (!e.isCancelled && e.sessionNotes != null)
                      e.sessionNotes!,
                    if (e.isCancelled)
                      'Cancelled${e.note != null ? ': ${e.note}' : ''}',
                  ];
                  return parts.isEmpty ? null : Text(parts.join('  ·  '));
                }(),
              ),
            if (canCollapse && (_showAll || entries.length > shown.length))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextButton.icon(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  icon: Icon(_showAll ? Icons.expand_less : Icons.expand_more),
                  label: Text(
                    _showAll
                        ? 'Show less'
                        : 'Show all, next 2 weeks (${entries.length})',
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
