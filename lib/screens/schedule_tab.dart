import 'package:material_ui/material_ui.dart';

import '../season_rules.dart';
import '../logic.dart';
import '../models.dart';
import '../month_copy.dart';
import '../widgets/common.dart';
import 'schedule_forms.dart';

/// Everything the Schedule tab shows for one group.
class _ScheduleData {
  _ScheduleData(this.canEdit, this.weekly, this.sessions, this.restDays);
  final bool canEdit;
  final List<WeeklySession> weekly;
  final List<TrainingSession> sessions; // the next 4 weeks
  final List<RestDay> restDays; // this group's and the whole club's

  static Future<_ScheduleData> load(String clubId, String groupId) async {
    final today = dbDate(dateOnly());
    final until = dbDate(dateOnly().add(const Duration(days: 27)));
    final results = await Future.wait<dynamic>([
      db.rpc('can_edit_schedule', params: {'p_group_id': groupId}),
      db
          .from('weekly_sessions')
          .select()
          .eq('group_id', groupId)
          .or('ends_on.is.null,ends_on.gte.$today')
          .order('weekday')
          .order('start_time'),
      db
          .from('sessions')
          .select()
          .eq('group_id', groupId)
          .gte('session_date', today)
          .lte('session_date', until)
          .order('session_date')
          .order('start_time'),
      db
          .from('rest_days')
          .select()
          .eq('club_id', clubId)
          .or('group_id.is.null,group_id.eq.$groupId')
          .gte('end_date', today)
          .order('start_date'),
    ]);
    // Each day in time order, morning first.
    final weekly = [for (final r in results[1]) WeeklySession.fromRow(r)]
      ..sort(byDayThenStart((w) => w.weekday, (w) => w.start));
    // Who each "some swimmers only" session is for (coaches can read it).
    final selected = [
      for (final w in weekly)
        if (w.forSelected) w.id,
    ];
    if (selected.isNotEmpty) {
      final rows = await db
          .from('weekly_session_swimmers')
          .select('weekly_session_id, swimmer_id')
          .inFilter('weekly_session_id', selected)
          .isFilter('ends_on', null);
      for (final r in rows) {
        for (final w in weekly) {
          if (w.id == r['weekly_session_id']) {
            w.swimmerIds.add(r['swimmer_id'] as String);
          }
        }
      }
    }
    return _ScheduleData(
      results[0] == true,
      weekly,
      [for (final r in results[2]) TrainingSession.fromRow(r)]..sort(
        byDayThenStart((s) => s.date.millisecondsSinceEpoch, (s) => s.start),
      ),
      [for (final r in results[3]) RestDay.fromRow(r)],
    );
  }
}

/// A group's Schedule tab: the weekly pattern, rest days, and the actual
/// sessions for the next 4 weeks. Coaches who may edit it get buttons.
class ScheduleTab extends StatefulWidget {
  const ScheduleTab({
    super.key,
    required this.club,
    required this.group,
    required this.allGroups,
    required this.swimmers,
  });
  final Membership club;
  final Group group;
  final List<Group> allGroups; // active groups of the club
  final List<Swimmer> swimmers; // the club's active swimmers, to tick

  @override
  State<ScheduleTab> createState() => _ScheduleTabState();
}

class _ScheduleTabState extends State<ScheduleTab> {
  late Future<_ScheduleData> _data = _load();

  Future<_ScheduleData> _load() =>
      _ScheduleData.load(widget.club.clubId, widget.group.id);

  void _refresh() => setState(() => _data = _load());

  Future<void> _rpc(String fn, Map<String, dynamic> params, String done) async {
    final ok = await runAction(
      context,
      () => db.rpc(fn, params: params),
      done: done,
    );
    if (ok && mounted) _refresh();
  }

  // ----- Weekly pattern -----

  Future<void> _addWeekly() async {
    final form = await showWeeklyForm(
      context,
      swimmers: widget.swimmers,
      groups: widget.allGroups,
      homeGroupId: widget.group.id,
    );
    if (form == null || !mounted) return;
    final days = form.weekdays.toList()..sort();
    final ids = form.swimmerIds;
    final ok = await runAction(context, () async {
      for (final d in days) {
        await db.rpc(
          ids == null
              ? 'add_weekly_session'
              : 'add_weekly_session_for_swimmers',
          params: {
            'p_group_id': widget.group.id,
            'p_weekday': d,
            'p_start_time': dbTime(form.start),
            'p_end_time': dbTime(form.end),
            'p_label': form.label,
            'p_venue': form.venue,
            'p_starts_on': dbDate(form.startsOn),
            if (ids != null) 'p_swimmer_ids': ids.toList(),
          },
        );
      }
    }, done: 'Weekly session added. Sessions are on the calendar.');
    if (ok && mounted) _refresh();
  }

  Future<void> _removeWeekly(WeeklySession w) async {
    final yes = await confirm(
      context,
      title:
          'Remove ${weekdayNames[w.weekday - 1]} '
          '${timeRange(w.start, w.end)}?',
      message:
          'It comes off the weekly schedule from today. Sessions '
          'that already happened stay as they were.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    await _rpc('end_weekly_session', {
      'p_weekly_session_id': w.id,
    }, 'Removed from the weekly schedule.');
  }

  /// Tapping a weekly session: edit its details or who it is for.
  Future<void> _weeklyActions(WeeklySession w) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${weekdayNames[w.weekday - 1]}  ${timeRange(w.start, w.end)}',
              ),
              subtitle: Text(_whoFor(w)),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Edit time, name, pool or notes'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Who is it for?'),
              subtitle: const Text('Whole group, or tick some swimmers'),
              onTap: () => Navigator.pop(context, 'who'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'edit') return _editWeekly(w);
    await _chooseWho(w);
  }

  String _whoFor(WeeklySession w) {
    if (!w.forSelected) return 'Whole group';
    final n = w.swimmerIds.length;
    return 'Only $n swimmer${n == 1 ? '' : 's'}';
  }

  Future<void> _chooseWho(WeeklySession w) async {
    final day = weekdayNames[w.weekday - 1];
    final some = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Who is the $day ${formatTime(w.start)} session for?'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, false),
            child: const ListTile(
              leading: Icon(Icons.groups_outlined),
              title: Text('Whole group'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, true),
            child: const ListTile(
              leading: Icon(Icons.people_outline),
              title: Text('Some swimmers'),
              subtitle: Text(
                'Only ticked swimmers see it. It counts as an extra session: '
                'coming adds half a session, and missing it is not counted.',
              ),
            ),
          ),
        ],
      ),
    );
    if (some == null || !mounted) return;
    if (!some) {
      if (!w.forSelected) return;
      final from = await askFromDate(
        context,
        title: 'Whole group from which day?',
        message:
            'Sessions before this day keep counting only the swimmers who '
            'were ticked then.',
        initial: dateOnly(),
      );
      if (from == null || !mounted) return;
      await _rpc('set_weekly_session_swimmers', {
        'p_weekly_session_id': w.id,
        'p_swimmer_ids': null,
        'p_from': dbDate(from),
      }, '$day session is for the whole group from ${formatDayShort(from)}.');
      return;
    }
    final ids = await pickSwimmers(
      context,
      widget.swimmers,
      w.swimmerIds,
      groups: widget.allGroups,
      homeGroupId: widget.group.id,
    );
    if (ids == null || !mounted) return;
    if (ids.isEmpty) {
      showMessage('Tick at least one swimmer.');
      return;
    }
    // The first time, default to the day the session started, so old
    // Absents of swimmers who were never meant to come stop counting.
    final from = await askFromDate(
      context,
      title: 'Starting from which day?',
      message: w.forSelected
          ? 'Changes count from this day. Earlier sessions keep counting '
                'the swimmers who were ticked then.'
          : 'From this day, only ticked swimmers are counted. Pick an '
                'earlier day to fix old attendance too.',
      initial: w.forSelected ? dateOnly() : w.startsOn,
    );
    if (from == null || !mounted) return;
    final n = ids.length;
    await _rpc(
      'set_weekly_session_swimmers',
      {
        'p_weekly_session_id': w.id,
        'p_swimmer_ids': ids.toList(),
        'p_from': dbDate(from),
      },
      '$day session is for $n swimmer${n == 1 ? '' : 's'} from ${formatDayShort(from)}.',
    );
  }

  void showMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _editWeekly(WeeklySession w) async {
    final day = weekdayNames[w.weekday - 1];
    final form = await showSessionEditForm(
      context,
      title: 'Edit $day session',
      hint:
          'Changes every $day from today. Past sessions, and days you '
          'changed one by one, stay as they were.',
      start: w.start,
      end: w.end,
      label: w.label,
      venue: w.venue,
      notes: w.notes,
    );
    if (form == null || !mounted) return;
    await _rpc('edit_weekly_session', {
      'p_weekly_session_id': w.id,
      'p_start_time': dbTime(form.start),
      'p_end_time': dbTime(form.end),
      'p_label': form.label,
      'p_venue': form.venue,
      'p_notes': form.notes,
    }, '$day session updated.');
  }

  Future<void> _copyFrom() async {
    final others = [
      for (final g in widget.allGroups)
        if (g.id != widget.group.id) g,
    ];
    if (others.isEmpty) return;
    final from = await showDialog<Group>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Copy the weekly schedule from'),
        children: [
          for (final g in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, g),
              child: Text(g.name),
            ),
        ],
      ),
    );
    if (from == null || !mounted) return;
    await _rpc('copy_weekly_schedule', {
      'p_from_group_id': from.id,
      'p_to_group_id': widget.group.id,
    }, 'Copied ${from.name}\'s weekly schedule.');
  }

  /// Copies last month's one-off sessions and single-day changes onto the
  /// same days of this or next month. The weekly sessions repeat by
  /// themselves, so they are not copied.
  Future<void> _copyMonth() async {
    final today = dateOnly();
    final thisMonth = DateTime(today.year, today.month);
    final nextMonth = addMonths(thisMonth, 1);
    final target = await showDialog<DateTime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Copy from previous month'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Your weekly sessions already repeat every week. This copies '
              'the extra one-off sessions and single-day changes (time, '
              'name, pool, notes) onto the same days of the new month, '
              'e.g. the 2nd Tuesday to the 2nd Tuesday.',
            ),
          ),
          for (final m in [thisMonth, nextMonth])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text(
                '${monthLabel(addMonths(m, -1))}  →  ${monthLabel(m)}'
                '${m == thisMonth ? ' (from today on)' : ''}',
              ),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final source = addMonths(target, -1);
    final targetEnd = addMonths(target, 1).subtract(const Duration(days: 1));
    final from = target.isBefore(today) ? today : target;
    List<MonthCopyItem>? items;
    final loaded = await runAction(context, () async {
      final groupId = widget.group.id;
      final rows = await Future.wait<dynamic>([
        db
            .from('sessions')
            .select()
            .eq('group_id', groupId)
            .gte('session_date', dbDate(source))
            .lt('session_date', dbDate(target)),
        db
            .from('sessions')
            .select()
            .eq('group_id', groupId)
            .gte('session_date', dbDate(from))
            .lte('session_date', dbDate(targetEnd)),
        db.from('weekly_sessions').select().eq('group_id', groupId),
        db
            .from('rest_days')
            .select()
            .eq('club_id', widget.club.clubId)
            .or('group_id.is.null,group_id.eq.$groupId')
            .gte('end_date', dbDate(from))
            .lte('start_date', dbDate(targetEnd)),
      ]);
      items = planMonthCopy(
        targetMonth: target,
        today: today,
        source: [for (final r in rows[0]) TrainingSession.fromRow(r)],
        target: [for (final r in rows[1]) TrainingSession.fromRow(r)],
        weekly: [for (final r in rows[2]) WeeklySession.fromRow(r)],
        restDays: [for (final r in rows[3]) RestDay.fromRow(r)],
      );
    });
    if (!loaded || !mounted || items == null) return;
    final todo = items!;
    if (todo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(
            'Nothing to copy. ${monthLabel(source)} had no one-off sessions '
            'or single-day changes that ${monthLabel(target)} doesn\'t '
            'already have.',
          ),
        ),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Copy into ${monthLabel(target)}?'),
        content: SizedBox(
          width: 480,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final i in todo)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(i.isNew ? Icons.add : Icons.edit_outlined),
                  title: Text(monthCopyLine(i)),
                  subtitle: Text('Like ${formatDayShort(i.from.date)}'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Copy ${todo.length}'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _applyMonthCopy(todo, target);
  }

  Future<void> _applyMonthCopy(
    List<MonthCopyItem> todo,
    DateTime target,
  ) async {
    final ok = await runAction(context, () async {
      for (final i in todo) {
        final s = i.from;
        if (i.isNew) {
          await db.rpc(
            'add_one_off_session',
            params: {
              'p_group_ids': [widget.group.id],
              'p_date': dbDate(i.date),
              'p_start_time': dbTime(s.start),
              'p_end_time': dbTime(s.end),
              'p_label': s.label,
              'p_venue': s.venue,
            },
          );
          if (s.notes == null) continue;
          // One-offs are added without notes; add them to the new day.
          final made = await db
              .from('sessions')
              .select('id')
              .eq('group_id', widget.group.id)
              .eq('session_date', dbDate(i.date))
              .eq('start_time', dbTime(s.start))
              .isFilter('weekly_session_id', null)
              .order('created_at', ascending: false)
              .limit(1);
          if (made.isEmpty) continue;
          await db.rpc(
            'edit_session',
            params: {
              'p_session_id': made.first['id'],
              'p_start_time': dbTime(s.start),
              'p_end_time': dbTime(s.end),
              'p_label': s.label,
              'p_venue': s.venue,
              'p_notes': s.notes,
            },
          );
        } else {
          await db.rpc(
            'edit_session',
            params: {
              'p_session_id': i.targetId,
              'p_start_time': dbTime(s.start),
              'p_end_time': dbTime(s.end),
              'p_label': s.label,
              'p_venue': s.venue,
              'p_notes': s.notes,
            },
          );
        }
      }
    }, done: 'Copied ${todo.length} into ${monthLabel(target)}.');
    if (ok && mounted) _refresh();
  }

  /// Moves the start of this group's weekly schedule back in time, so
  /// past sessions exist and attendance can be logged for them.
  Future<void> _startEarlier() async {
    final today = dateOnly();
    final firstAllowed = DateTime(today.year - 1, 1, 1);
    final seasonStart = SeasonRules.shown.start(today);
    final picked = await showDatePicker(
      context: context,
      initialDate: seasonStart.isBefore(today)
          ? seasonStart
          : today.subtract(const Duration(days: 1)),
      firstDate: firstAllowed,
      lastDate: today.subtract(const Duration(days: 1)),
      helpText: 'Schedule starts from',
    );
    if (picked == null || !mounted) return;
    final from = dateOnly(picked);
    var includeSwimmers = true;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text('Start from ${formatDate(from)}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The weekly sessions above will also count back to that '
                'date, and the past training days are added so you can '
                'log attendance for them. Rest days and breaks you saved '
                'are skipped. Families get no alerts.',
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: includeSwimmers,
                onChanged: (v) => setDialog(() => includeSwimmers = v ?? true),
                title: const Text(
                  'Count this group\'s swimmers as members from that date',
                ),
                subtitle: const Text(
                  'So they are on the attendance list for those days. '
                  'Swimmers who moved here from another group are not changed.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start earlier'),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    Map<String, dynamic>? result;
    final ok = await runAction(context, () async {
      result = Map<String, dynamic>.from(
        await db.rpc(
          'start_schedule_earlier',
          params: {
            'p_group_id': widget.group.id,
            'p_from': dbDate(from),
            'p_include_swimmers': includeSwimmers,
          },
        ) as Map,
      );
    });
    if (!ok || !mounted) return;
    final sessions = (result?['sessions'] as num?)?.toInt() ?? 0;
    final swimmers = (result?['swimmers'] as num?)?.toInt() ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          'Added $sessions past ${sessions == 1 ? 'session' : 'sessions'}'
          '${swimmers > 0 ? ' and counted $swimmers ${swimmers == 1 ? 'swimmer' : 'swimmers'} from ${formatDate(from)}' : ''}. '
          'Log attendance from Today > Attendance for another day.',
        ),
      ),
    );
    _refresh();
  }

  // ----- Rest days -----

  Future<void> _addRest() async {
    final form = await showRestForm(
      context,
      groupName: widget.group.name,
      canDoWholeClub: widget.club.canManageGroups,
    );
    if (form == null || !mounted) return;
    await _rpc('add_rest_days', {
      'p_club_id': widget.club.clubId,
      'p_group_ids': form.wholeClub ? <String>[] : [widget.group.id],
      'p_start': dbDate(form.start),
      'p_end': dbDate(form.end),
      'p_kind': form.isBreak ? 'break' : 'rest_day',
      'p_title': form.title,
    }, form.isBreak ? 'Break added.' : 'Rest day added.');
  }

  Future<void> _removeRest(RestDay r) async {
    final yes = await confirm(
      context,
      title: 'Remove ${r.name}?',
      message: 'The sessions it cancelled come back.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    await _rpc('remove_rest_day', {
      'p_rest_day_id': r.id,
    }, '${r.name} removed.');
  }

  // ----- One day -----

  Future<void> _addOneOff() async {
    // Only offer groups this coach may edit; the database checks again.
    final groups = widget.club.canManageGroups
        ? widget.allGroups
        : [widget.group];
    final form = await showOneOffForm(
      context,
      groupId: widget.group.id,
      groups: groups,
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

  Future<void> _sessionActions(TrainingSession s) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${formatDayShort(s.date)}  ${timeRange(s.start, s.end)}',
              ),
              subtitle: s.label == null ? null : Text(s.label!),
            ),
            if (!s.cancelled) ...[
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('Edit this day'),
                subtitle: const Text('Time, name, pool or notes'),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
              ListTile(
                leading: const Icon(Icons.event_busy),
                title: const Text('Cancel this session'),
                onTap: () => Navigator.pop(context, 'cancel'),
              ),
            ] else if (s.restDayId == null)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Bring this session back'),
                onTap: () => Navigator.pop(context, 'restore'),
              )
            else
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text(
                  'Cancelled by a rest day. Remove the rest day to bring '
                  'it back.',
                ),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'edit':
        final form = await showSessionEditForm(
          context,
          title: 'Edit ${formatDayShort(s.date)}',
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
        }, '${formatDayShort(s.date)} updated.');
      case 'cancel':
        final reason = await askCancelReason(
          context,
          'the ${formatDayShort(s.date)} session',
        );
        if (reason == null || !mounted) return;
        await _rpc('cancel_sessions', {
          'p_session_ids': [s.id],
          'p_reason': reason,
        }, 'Session cancelled.');
      case 'restore':
        await _rpc('restore_session', {
          'p_session_id': s.id,
        }, 'Session is back on.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ScheduleData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(error: snapshot.error, onRetry: _refresh);
        }
        final text = Theme.of(context).textTheme;
        final edit = data.canEdit;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _heading('Weekly', text),
              if (data.weekly.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text('No weekly sessions yet.'),
                ),
              for (var d = 1; d <= 7; d++) _weekdayRow(d, data, edit),
              if (edit)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _addWeekly,
                        icon: const Icon(Icons.add),
                        label: const Text('Weekly session'),
                      ),
                      if (widget.allGroups.length > 1)
                        OutlinedButton.icon(
                          onPressed: _copyFrom,
                          icon: const Icon(Icons.copy),
                          label: const Text('Copy from a group'),
                        ),
                      OutlinedButton.icon(
                        onPressed: _copyMonth,
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: const Text('Copy from previous month'),
                      ),
                      if (data.weekly.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: _startEarlier,
                          icon: const Icon(Icons.history),
                          label: const Text('Start from an earlier date'),
                        ),
                    ],
                  ),
                ),
              const Divider(height: 32),
              _heading('Rest days and breaks', text),
              if (data.restDays.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text('None coming up.'),
                ),
              for (final r in data.restDays)
                ListTile(
                  leading: const Icon(Icons.beach_access),
                  title: Text(r.name),
                  subtitle: Text(
                    '${r.startDate == r.endDate ? formatDayShort(r.startDate) : '${formatDayShort(r.startDate)} to ${formatDayShort(r.endDate)}'}'
                    '${r.groupId == null ? '  ·  whole club' : ''}',
                  ),
                  trailing:
                      edit && (r.groupId != null || widget.club.canManageGroups)
                      ? IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _removeRest(r),
                        )
                      : null,
                ),
              if (edit)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: _addRest,
                      icon: const Icon(Icons.add),
                      label: const Text('Rest days'),
                    ),
                  ),
                ),
              const Divider(height: 32),
              _heading('Next 4 weeks', text),
              if (data.sessions.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text('No sessions in the next 4 weeks.'),
                ),
              for (final s in data.sessions) _sessionTile(s, data, edit),
              if (edit)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: _addOneOff,
                      icon: const Icon(Icons.add),
                      label: const Text('One-off session'),
                    ),
                  ),
                ),
              if (!edit)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Only the head coach and this group\'s coaches can '
                    'change this schedule.',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _heading(String title, TextTheme text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(title, style: text.titleMedium),
  );

  /// One day of the weekly pattern: the day name at the top left, and that
  /// day's sessions stacked under each other, earliest first. A line
  /// between days keeps each session clearly under its own day.
  Widget _weekdayRow(int weekday, _ScheduleData data, bool edit) {
    final lines = data.weekly.where((w) => w.weekday == weekday).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final today = dateOnly();
    final scheme = Theme.of(context).colorScheme;
    final isToday = today.weekday == weekday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (weekday > 1)
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: scheme.outlineVariant,
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 56,
                child: Padding(
                  // Lines the day up with the first session, not the middle.
                  padding: EdgeInsets.only(top: lines.isEmpty ? 0 : 10),
                  child: Text(
                    weekdayShort(weekday),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: isToday ? scheme.primary : null,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: lines.isEmpty
                    ? Text(
                        'Rest',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < lines.length; i++)
                            Padding(
                              padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                              child: _weeklyChip(lines[i], today, edit),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _weeklyChip(WeeklySession w, DateTime today, bool edit) => InputChip(
    avatar: w.forSelected
        ? const Icon(Icons.people_outline)
        : w.notes == null
        ? null
        : const Icon(Icons.sticky_note_2_outlined),
    tooltip: w.notes ?? (edit ? 'Tap to edit' : null),
    onPressed: edit ? () => _weeklyActions(w) : null,
    label: Text(
      [
        timeRange(w.start, w.end),
        if (w.label != null) w.label!,
        if (w.forSelected && edit) _whoFor(w),
        if (w.startsOn.isAfter(today)) 'from ${formatDayShort(w.startsOn)}',
        if (w.endsOn != null) 'until ${formatDayShort(w.endsOn!)}',
      ].join('  ·  '),
    ),
    onDeleted: edit ? () => _removeWeekly(w) : null,
    deleteButtonTooltipMessage: 'Remove',
  );

  Widget _sessionTile(TrainingSession s, _ScheduleData data, bool edit) {
    String? restName;
    if (s.restDayId != null) {
      for (final r in data.restDays) {
        if (r.id == s.restDayId) restName = r.name;
      }
    }
    final details = [
      if (s.label != null) s.label!,
      if (s.venue != null) s.venue!,
      if (s.oneOff) 'one-off',
      if (s.notes != null) s.notes!,
      if (s.cancelled)
        'Cancelled${s.cancelReason != null
            ? ': ${s.cancelReason}'
            : restName != null
            ? ': $restName'
            : ''}',
    ];
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: Icon(
        s.cancelled ? Icons.event_busy : Icons.pool,
        color: s.cancelled ? scheme.error : scheme.primary,
      ),
      title: Text(
        '${formatDayShort(s.date)}   ${timeRange(s.start, s.end)}',
        style: s.cancelled
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: details.isEmpty ? null : Text(details.join('  ·  ')),
      onTap: edit ? () => _sessionActions(s) : null,
    );
  }
}
