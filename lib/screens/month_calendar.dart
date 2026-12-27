import 'package:material_ui/material_ui.dart';

import '../day_schedule.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'change_day_screen.dart';
import 'schedule_forms.dart';

// ---------- Pure helpers (tested in test/month_calendar_test.dart) ----------

/// The days a month calendar shows for [month]: whole weeks from Monday to
/// Sunday, starting with the week of the 1st and ending with the week of
/// the last day. Days from the months before and after fill the gaps.
List<DateTime> monthGridDays(DateTime month) {
  final first = DateTime(month.year, month.month, 1);
  final last = DateTime(month.year, month.month + 1, 0);
  final start = DateTime(first.year, first.month, 1 - (first.weekday - 1));
  final count = last.difference(start).inDays + 1 + (7 - last.weekday);
  return [
    for (var i = 0; i < count; i++)
      DateTime(start.year, start.month, start.day + i),
  ];
}

/// Whether [e] is on [day] (an event can last several days).
bool eventOnDay(ClubEvent e, DateTime day) =>
    !day.isBefore(e.startDate) && !day.isAfter(e.endDate);

/// The names of the swimmers and [coaches] with a birthday on [day],
/// A to Z. A 29 Feb birthday shows on 28 Feb in other years.
List<String> birthdaysOnDay(
  Iterable<Swimmer> swimmers,
  Iterable<CoachBirthday> coaches,
  DateTime day,
) {
  bool on(DateTime birth) => birthdayIn(birth, day.year) == day;
  return [
    for (final s in swimmers)
      if (s.active && on(s.birthDate)) s.displayName,
    for (final c in coaches)
      if (on(c.birthDate)) '${c.name} (Coach)',
  ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

// ---------- The month view ----------

/// What the month calendar shows: the sessions and events of the days in
/// the grid, and the groups whose schedule this coach may change.
class MonthCalendarData {
  MonthCalendarData(this.sessions, this.events, this.editable);
  final List<TrainingSession> sessions;
  final List<ClubEvent> events;

  /// The groups whose schedule this coach may change.
  final Set<String> editable;
}

/// The coach's Team Calendar as a month grid: ‹ › to change month, each
/// day showing its training sessions, events and birthdays. Tap a day to
/// see it below the grid; tap a session there to change its time.
class MonthCalendarView extends StatefulWidget {
  const MonthCalendarView({
    super.key,
    required this.club,
    required this.groups,
    required this.swimmers,
    required this.coaches,
    required this.onOpenEvent,
    required this.onNewEvent,
    this.loader,
  });
  final Membership club;
  final List<Group> groups; // active groups
  final List<Swimmer> swimmers;
  final List<CoachBirthday> coaches;

  /// Opens an event to change it. Completes once the form is closed.
  final Future<void> Function(ClubEvent event) onOpenEvent;

  /// Opens a new event starting on the given day.
  final Future<void> Function(DateTime day) onNewEvent;

  /// For tests: gives the data for the days shown instead of reading the
  /// database.
  final Future<MonthCalendarData> Function(List<DateTime> days)? loader;

  @override
  State<MonthCalendarView> createState() => _MonthCalendarViewState();
}

class _MonthCalendarViewState extends State<MonthCalendarView> {
  late DateTime _month = DateTime(dateOnly().year, dateOnly().month);
  late DateTime _selected = dateOnly();
  late Future<MonthCalendarData> _data = _load();
  Set<String>? _editable; // asked once, then kept

  Future<MonthCalendarData> _load() async {
    final days = monthGridDays(_month);
    if (widget.loader != null) return widget.loader!(days);
    final from = dbDate(days.first);
    final to = dbDate(days.last);
    final groupIds = [for (final g in widget.groups) g.id];
    final results = await Future.wait<dynamic>([
      groupIds.isEmpty
          ? Future.value(<Map<String, dynamic>>[])
          : selectAllRows(
              () => db
                  .from('sessions')
                  .select()
                  .inFilter('group_id', groupIds)
                  .gte('session_date', from)
                  .lte('session_date', to)
                  .order('session_date')
                  .order('id'),
            ),
      db
          .from('events')
          .select(eventColumns)
          .eq('club_id', widget.club.clubId)
          .lte('start_date', to)
          .gte('end_date', from),
      if (_editable == null)
        Future.wait([
          for (final id in groupIds)
            db
                .rpc('can_edit_schedule', params: {'p_group_id': id})
                .then((v) => v == true ? id : null),
        ]),
    ]);
    _editable ??= {...(results[2] as List).whereType<String>()};
    return MonthCalendarData(
      [for (final r in results[0]) TrainingSession.fromRow(r)]..sort(
        byDayThenStart((s) => s.date.millisecondsSinceEpoch, (s) => s.start),
      ),
      [for (final r in results[1]) ClubEvent.fromRow(r)]..sort(
        byDayThenStart(
          (e) => e.startDate.millisecondsSinceEpoch,
          (e) => e.start,
        ),
      ),
      _editable!,
    );
  }

  void _refresh() => setState(() => _data = _load());

  /// Shows [month], with [select] (or today, or the 1st) picked.
  void _goTo(DateTime month, {DateTime? select}) {
    final today = dateOnly();
    setState(() {
      _month = DateTime(month.year, month.month);
      _selected =
          select ??
          (today.year == _month.year && today.month == _month.month
              ? today
              : _month);
      _data = _load();
    });
  }

  Group? _group(String id) {
    for (final g in widget.groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  Color _groupColour(String groupId, ColorScheme scheme) =>
      groupColours[_group(groupId)?.colour] ?? scheme.primary;

  Future<void> _rpc(String fn, Map<String, dynamic> params, String done) async {
    final ok = await runAction(
      context,
      () => db.rpc(fn, params: params),
      done: done,
    );
    if (ok && mounted) _refresh();
  }

  /// Change one session's time, name, pool or notes (just that day).
  Future<void> _editSession(TrainingSession s) async {
    final groupName = _group(s.groupId)?.name ?? 'Group';
    final form = await showSessionEditForm(
      context,
      title: '$groupName, ${formatDayShort(s.date)}',
      hint: 'Only this day changes. The weekly schedule stays.',
      start: s.start,
      end: s.end,
      label: s.label,
      venue: s.venue,
      notes: s.notes,
    );
    if (form == null || !mounted) return;
    await _rpc('edit_session', {
      'p_session_id': s.id,
      'p_start_time': dbTime(form.start),
      'p_end_time': dbTime(form.end),
      'p_label': form.label,
      'p_venue': form.venue,
      'p_notes': form.notes,
    }, '$groupName ${formatDayShort(s.date)} updated.');
  }

  Future<void> _cancelSession(TrainingSession s) async {
    final reason = await askCancelReason(
      context,
      'the ${formatDayShort(s.date)} session',
    );
    if (reason == null || !mounted) return;
    await _rpc('cancel_sessions', {
      'p_session_ids': [s.id],
      'p_reason': reason,
    }, 'Session cancelled.');
  }

  Future<void> _addSession(MonthCalendarData data) async {
    final groups = [
      for (final g in widget.groups)
        if (data.editable.contains(g.id)) g,
    ];
    final form = await showOneOffForm(
      context,
      groupId: groups.first.id,
      groups: groups,
      date: _selected,
    );
    if (form == null || !mounted) return;
    await _rpc('add_one_off_session', {
      'p_group_ids': form.groupIds,
      'p_date': dbDate(form.date),
      'p_start_time': dbTime(form.start),
      'p_end_time': dbTime(form.end),
      'p_label': form.label,
      'p_venue': form.venue,
    }, 'Session added for ${formatDayShort(form.date)}.');
  }

  /// Sets every group's training for the picked day on one screen.
  Future<void> _changeDay() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeDayScreen(club: widget.club, date: _selected),
      ),
    );
    if (changed == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width > 916
                ? (MediaQuery.sizeOf(context).width - 900) / 2
                : 8,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _goTo(DateTime(_month.year, _month.month - 1)),
              ),
              Expanded(
                child: Text(
                  monthLabel(_month),
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _goTo(DateTime(_month.year, _month.month + 1)),
              ),
              TextButton(
                onPressed: () => _goTo(dateOnly()),
                child: const Text('Today'),
              ),
            ],
          ),
        ),
        FutureBuilder<MonthCalendarData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return LoadState(error: snapshot.error, onRetry: _refresh);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _grid(data),
                if (_month.isAfter(dateOnly().add(const Duration(days: 60))))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      'Training sessions are made 90 days ahead, so this '
                      'month may not show them all yet.',
                      style: text.bodySmall,
                    ),
                  ),
                _dayPanel(data),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _grid(MonthCalendarData data) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final days = monthGridDays(_month);
    final today = dateOnly();
    final byDay = <DateTime, List<TrainingSession>>{};
    for (final s in data.sessions) {
      (byDay[s.date] ??= []).add(s);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.clamp(0, 900).toDouble();
        final cellWidth = width / 7;
        // Wide screens show each session's time and group; phones show
        // a coloured dot per session.
        final wide = cellWidth >= 96;
        final cellHeight = wide ? 104.0 : 58.0;

        Widget cell(DateTime day) {
          final inMonth = day.month == _month.month;
          final sessions = byDay[day] ?? const <TrainingSession>[];
          final events = [
            for (final e in data.events)
              if (eventOnDay(e, day)) e,
          ];
          final birthdays = birthdaysOnDay(
            widget.swimmers,
            widget.coaches,
            day,
          );
          final selected = day == _selected;
          final isToday = day == today;
          final lines = <Widget>[
            for (final e in events)
              _CellLine(text: e.title, colour: scheme.tertiary, filled: true),
            for (final s in sessions)
              _CellLine(
                text:
                    '${formatTime(s.start).replaceAll(' ', '')} '
                    '${_group(s.groupId)?.name ?? ''}',
                colour: _groupColour(s.groupId, scheme),
                struck: s.cancelled,
              ),
          ];
          const maxLines = 4;
          String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
          return Semantics(
            button: true,
            selected: selected,
            label: [
              if (isToday) 'Today',
              formatDate(day),
              if (events.isNotEmpty) count(events.length, 'event'),
              if (sessions.isNotEmpty) count(sessions.length, 'session'),
              if (birthdays.isNotEmpty) count(birthdays.length, 'birthday'),
            ].join(', '),
            excludeSemantics: true,
            onTap: () => inMonth
                ? setState(() => _selected = day)
                : _goTo(day, select: day),
            child: InkWell(
              onTap: () => inMonth
                  ? setState(() => _selected = day)
                  : _goTo(day, select: day),
              child: Container(
                width: cellWidth,
                height: cellHeight,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: selected
                      ? scheme.primaryContainer.withValues(alpha: 0.6)
                      : inMonth
                      ? null
                      // The grey of a day outside this month.
                      : scheme.surfaceContainerHigh,
                  border: Border.all(color: scheme.outlineVariant, width: 0.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: isToday
                              ? BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(10),
                                )
                              : null,
                          child: Text(
                            '${day.day}',
                            style: text.labelMedium?.copyWith(
                              color: isToday
                                  ? scheme.onPrimary
                                  : inMonth
                                  ? null
                                  : scheme.onSurfaceVariant,
                              fontWeight: isToday ? FontWeight.bold : null,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (birthdays.isNotEmpty)
                          Icon(Icons.cake, size: 12, color: scheme.secondary),
                      ],
                    ),
                    const SizedBox(height: 2),
                    if (wide) ...[
                      ...lines.take(maxLines),
                      if (lines.length > maxLines)
                        Text(
                          '+${lines.length - maxLines} more',
                          style: text.labelSmall,
                        ),
                    ] else
                      Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        children: [
                          for (final _ in events)
                            _Dot(colour: scheme.tertiary, square: true),
                          for (final s in sessions.take(6))
                            _Dot(
                              colour: _groupColour(s.groupId, scheme),
                              hollow: s.cancelled,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        }

        return Center(
          child: SizedBox(
            width: width,
            child: Column(
              children: [
                Row(
                  children: [
                    for (var d = 1; d <= 7; d++)
                      SizedBox(
                        width: cellWidth,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            wide ? weekdayShort(d) : weekdayShort(d)[0],
                            textAlign: TextAlign.center,
                            style: text.labelMedium,
                          ),
                        ),
                      ),
                  ],
                ),
                for (var w = 0; w < days.length; w += 7)
                  Row(
                    children: [for (final d in days.sublist(w, w + 7)) cell(d)],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The selected day: its events, birthdays and sessions, with buttons.
  Widget _dayPanel(MonthCalendarData data) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final day = _selected;
    final events = [
      for (final e in data.events)
        if (eventOnDay(e, day)) e,
    ];
    final sessions = [
      for (final s in data.sessions)
        if (s.date == day) s,
    ];
    final birthdays = birthdaysOnDay(widget.swimmers, widget.coaches, day);
    // New sessions and events can't start in the past.
    final future = !day.isBefore(dateOnly());
    final canAddSession = future && data.editable.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            '${weekdayNames[day.weekday - 1]} ${formatDate(day)}',
            style: text.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (canAddSession && !day.isAfter(lastChangeableDay()))
                FilledButton.tonalIcon(
                  onPressed: _changeDay,
                  icon: const Icon(Icons.edit_calendar),
                  label: const Text('Change all groups'),
                ),
              if (canAddSession)
                OutlinedButton.icon(
                  onPressed: () => _addSession(data),
                  icon: const Icon(Icons.add),
                  label: const Text('Session this day'),
                ),
              if (future)
                OutlinedButton.icon(
                  onPressed: () async {
                    await widget.onNewEvent(day);
                    if (mounted) _refresh();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Event this day'),
                ),
            ],
          ),
        ),
        if (birthdays.isNotEmpty)
          ListTile(
            dense: true,
            leading: Icon(Icons.cake, color: scheme.secondary),
            title: Text('Birthday: ${birthdays.join(', ')}'),
          ),
        for (final e in events)
          ListTile(
            dense: true,
            leading: Icon(
              e.kind == 'meet' ? Icons.pool : Icons.event,
              color: scheme.tertiary,
            ),
            title: Text(e.title),
            subtitle: Text(
              [
                e.allDay ? 'All day' : timeRange(e.start!, e.end!),
                if (e.venue != null) e.venue!,
                if (e.cancelsTraining) 'Training cancelled',
              ].join('  ·  '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await widget.onOpenEvent(e);
              if (mounted) _refresh();
            },
          ),
        if (sessions.isEmpty && events.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('No training or events this day.'),
          ),
        for (final s in sessions) _sessionTile(s, data),
        if (sessions.any((s) => data.editable.contains(s.groupId)))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Tap a session to change its time. Only that day changes.',
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _sessionTile(TrainingSession s, MonthCalendarData data) {
    final group = _group(s.groupId);
    final canEdit = data.editable.contains(s.groupId);
    final details = [
      if (s.label != null) s.label!,
      if (s.venue != null) s.venue!,
      if (s.cancelled)
        'Cancelled${s.cancelReason?.isNotEmpty == true ? ': ${s.cancelReason}' : ''}',
    ];
    return ListTile(
      dense: true,
      leading: LevelBadge(level: group?.level, colour: group?.colour),
      title: Text(
        '${timeRange(s.start, s.end)}  ·  ${group?.name ?? 'Group'}',
        style: s.cancelled
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: details.isEmpty ? null : Text(details.join('  ·  ')),
      onTap: canEdit && !s.cancelled ? () => _editSession(s) : null,
      trailing: !canEdit
          ? null
          : PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (choice) {
                switch (choice) {
                  case 'edit':
                    _editSession(s);
                  case 'cancel':
                    _cancelSession(s);
                  case 'restore':
                    _rpc('restore_session', {
                      'p_session_id': s.id,
                    }, 'Session is back on.');
                }
              },
              itemBuilder: (_) => [
                if (!s.cancelled) ...[
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit this day'),
                  ),
                  const PopupMenuItem(
                    value: 'cancel',
                    child: Text('Cancel this session'),
                  ),
                ] else if (s.restDayId == null)
                  const PopupMenuItem(
                    value: 'restore',
                    child: Text('Bring this session back'),
                  )
                else
                  const PopupMenuItem(
                    enabled: false,
                    child: Text('Cancelled by a rest day'),
                  ),
              ],
            ),
    );
  }
}

/// One line inside a wide day cell: a session ("6:00AM Gold") or an event.
class _CellLine extends StatelessWidget {
  const _CellLine({
    required this.text,
    required this.colour,
    this.filled = false,
    this.struck = false,
  });
  final String text;
  final Color colour;
  final bool filled;
  final bool struck;

  @override
  Widget build(BuildContext context) {
    final fg = filled
        ? (colour.computeLuminance() > 0.5 ? Colors.black : Colors.white)
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: filled ? colour : colour.withValues(alpha: 0.15),
        border: Border(left: BorderSide(color: colour, width: 3)),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          decoration: struck ? TextDecoration.lineThrough : null,
        ),
      ),
    );
  }
}

/// A small marker in a phone-size day cell: round for a session (hollow
/// when cancelled), square for an event.
class _Dot extends StatelessWidget {
  const _Dot({required this.colour, this.hollow = false, this.square = false});
  final Color colour;
  final bool hollow;
  final bool square;

  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(
      color: hollow ? null : colour,
      border: Border.all(color: colour, width: 1.2),
      shape: square ? BoxShape.rectangle : BoxShape.circle,
    ),
  );
}
