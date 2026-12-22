import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'cant_make_it.dart';
import 'common.dart';

/// One swimmer's training for the next [days] days. It follows the group
/// the swimmer is in on each date, so after a move (or a planned move) it
/// shows the new group's sessions from the move date. With [nextOnly],
/// shows just the next training session and a "Show all" button that opens
/// the full list in place. [firstDays] does the same with the sessions of
/// the first few days. [canReportAbsence] adds the "Can't make it" button
/// for the swimmer and their parents.
class SwimmerSchedule extends StatefulWidget {
  const SwimmerSchedule({
    super.key,
    required this.swimmerId,
    this.days = 14,
    this.nextOnly = false,
    this.firstDays,
    this.canReportAbsence = false,
  });
  final String swimmerId;
  final int days;
  final bool nextOnly;
  final int? firstDays;
  final bool canReportAbsence;

  @override
  State<SwimmerSchedule> createState() => _SwimmerScheduleState();
}

class _SwimmerScheduleState extends State<SwimmerSchedule> {
  late Future<(List<ScheduleEntry>, Map<String, Absence>?)> _data = _load();

  /// The schedule, and the sessions the swimmer can't make (with what
  /// was said). No absences (null) means the button doesn't show.
  Future<(List<ScheduleEntry>, Map<String, Absence>?)> _load() async {
    final absences = widget.canReportAbsence
        ? loadSwimmerAbsences(widget.swimmerId)
        : Future<Map<String, Absence>?>.value();
    final from = dateOnly();
    final rows = await db.rpc(
      'swimmer_schedule',
      params: {
        'p_swimmer_id': widget.swimmerId,
        'p_from': dbDate(from),
        'p_to': dbDate(from.add(Duration(days: widget.days - 1))),
      },
    );
    final entries = [for (final r in rows as List) ScheduleEntry.fromRow(r)]
      ..sort(
        byDayThenStart((e) => e.date.millisecondsSinceEpoch, (e) => e.start),
      );
    return (entries, await absences);
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _report(
    List<ScheduleEntry> entries,
    Map<String, Absence> absences,
  ) async {
    final picked = await showCantMakeIt(
      context,
      entries: entries,
      absences: absences,
    );
    if (picked == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'report_absence',
        params: {
          'p_swimmer_id': widget.swimmerId,
          'p_session_ids': picked.sessionIds,
          'p_reason': picked.reason,
          'p_note': picked.note,
        },
      ),
      done: 'The coaches will see this when they take attendance.',
    );
    if (ok && mounted) _reload();
  }

  Future<void> _takeBack(ScheduleEntry e) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'cancel_absence',
        params: {'p_swimmer_id': widget.swimmerId, 'p_session_id': e.sessionId},
      ),
      done: 'Taken back. Training is on as usual.',
    );
    if (ok && mounted) _reload();
  }

  @override
  void didUpdateWidget(SwimmerSchedule old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<ScheduleEntry>, Map<String, Absence>?)>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(error: snapshot.error, onRetry: _reload);
        }
        final (entries, absences) = data;
        return SwimmerScheduleView(
          entries: entries,
          nextOnly: widget.nextOnly,
          firstDays: widget.firstDays,
          absences: absences ?? const {},
          onReport: absences == null ? null : () => _report(entries, absences),
          onTakeBack: _takeBack,
        );
      },
    );
  }
}

/// [SwimmerSchedule] once everything is loaded.
class SwimmerScheduleView extends StatefulWidget {
  const SwimmerScheduleView({
    super.key,
    required this.entries,
    this.nextOnly = false,
    this.firstDays,
    this.absences = const {},
    this.onReport,
    this.onTakeBack,
  });
  final List<ScheduleEntry> entries;
  final bool nextOnly;
  final int? firstDays;

  /// What was said, by session id, for the sessions the swimmer can't make.
  final Map<String, Absence> absences;

  /// Opens "Can't make it"; null hides the button.
  final VoidCallback? onReport;
  final ValueChanged<ScheduleEntry>? onTakeBack;

  @override
  State<SwimmerScheduleView> createState() => _SwimmerScheduleViewState();
}

class _SwimmerScheduleViewState extends State<SwimmerScheduleView> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text('No training on the calendar yet.'),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    // Show the group name only when it changes inside the range.
    final manyGroups = entries.map((e) => e.groupId).toSet().length > 1;
    bool absent(ScheduleEntry e) =>
        !e.isCancelled && widget.absences.containsKey(e.sessionId);
    final firstDays = widget.firstDays;
    final canCollapse = widget.nextOnly || firstDays != null;
    final collapsed = canCollapse && !_showAll;
    final next = collapsed && widget.nextOnly ? nextSession(entries) : null;
    final shown = !collapsed
        ? entries
        : firstDays != null
        ? entries
              .where(
                (e) =>
                    e.date.isBefore(dateOnly().add(Duration(days: firstDays))),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              firstDays != null
                  ? 'No training in the next $firstDays days.'
                  : 'No training coming up in the next 2 weeks.',
            ),
          ),
        for (final e in shown)
          ListTile(
            trailing: absent(e) && canReportAbsence(e)
                ? TextButton(
                    onPressed: () => widget.onTakeBack?.call(e),
                    child: const Text('Undo'),
                  )
                : null,
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(
              e.isRest
                  ? Icons.beach_access
                  : e.isCancelled || absent(e)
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
                if (absent(e)) absenceText(widget.absences[e.sessionId]!),
                if (manyGroups) e.groupName,
                if (e.venue != null) e.venue!,
                if (!e.isCancelled && e.sessionNotes != null) e.sessionNotes!,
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
        if (widget.onReport != null && entries.any(canReportAbsence))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: OutlinedButton.icon(
              onPressed: widget.onReport,
              icon: const Icon(Icons.event_busy),
              label: const Text('Can\'t make it'),
            ),
          ),
      ],
    );
  }
}
