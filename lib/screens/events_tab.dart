import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import '../widgets/meet_files.dart';
import '../widgets/swimmer_events.dart';
import '../widgets/upcoming_birthdays.dart';
import 'change_day_screen.dart';
import 'meet_splits_screen.dart';
import 'month_calendar.dart';

/// The club's events, its active groups, and its active swimmers and
/// coaches' birthdays (for the birthdays card), for the coach screens.
class _EventsData {
  _EventsData(
    this.events,
    this.groups,
    this.swimmers,
    this.coaches,
    this.going,
    this.canPickMeetFor,
    this.canSetDeadline,
  );
  final List<ClubEvent> events;
  final List<Group> groups;
  final List<Swimmer> swimmers;
  final List<CoachBirthday> coaches;

  /// The swimmers going to each meet, by event id. Null if the "swimmers
  /// going" update hasn't been run on the database yet.
  final Map<String, List<String>>? going;

  /// Whether a meet can be set to boys only or girls only.
  final bool canPickMeetFor;
  final bool canSetDeadline;
}

/// The coach's Events tab: upcoming events (and recent past ones), with a
/// button to add a new one. Tap an event to change or delete it.
class EventsTab extends StatefulWidget {
  const EventsTab({super.key, required this.club});
  final Membership club;

  @override
  State<EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<EventsTab> {
  bool _showPast = false;
  bool _month = false; // month calendar instead of the list
  late Future<_EventsData> _data = _load();

  Future<_EventsData> _load() async {
    final today = dateOnly();
    final from = _showPast ? today.subtract(const Duration(days: 183)) : today;
    final results = await Future.wait([
      db
          .from('events')
          .select(eventColumns)
          .eq('club_id', widget.club.clubId)
          .gte('end_date', dbDate(from))
          .order('start_date')
          .order('start_time', nullsFirst: true),
      db
          .from('groups')
          .select()
          .eq('club_id', widget.club.clubId)
          .isFilter('archived_at', null),
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.club.clubId)
          .eq('status', 'active'),
    ]);
    final coaches = await _coachBirthdays();
    final going = await _meetSwimmers([
      for (final r in results[0]) r['id'] as String,
    ]);
    final canPickMeetFor = await _hasColumn('meet_for');
    final canSetDeadline = await _hasColumn('sign_up_by');
    return _EventsData(
      [for (final r in results[0]) ClubEvent.fromRow(r)]..sort(
        byDayThenStart(
          (e) => e.startDate.millisecondsSinceEpoch,
          (e) => e.start,
        ),
      ),
      sortGroups([for (final r in results[1]) Group.fromRow(r)]),
      [for (final r in results[2]) Swimmer.fromRow(r)],
      coaches,
      going,
      canPickMeetFor,
      canSetDeadline,
    );
  }

  /// Whether events have this column yet: meet_for comes with the
  /// meets_for_boys_or_girls.sql update, sign_up_by with
  /// meet_sign_up_alert.sql.
  Future<bool> _hasColumn(String name) async {
    try {
      await db.from('events').select(name).limit(1);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Who is going to each of the [eventIds] shown (not every meet ever,
  /// which would pass Supabase's 1000-row limit). Null if the database
  /// update for it hasn't been run yet, so the rest of the tab still works.
  Future<Map<String, List<String>>?> _meetSwimmers(
    List<String> eventIds,
  ) async {
    if (eventIds.isEmpty) return {};
    try {
      final rows = await selectAllRows(
        () => db
            .from('event_swimmers')
            .select('event_id, swimmer_id')
            .eq('club_id', widget.club.clubId)
            .inFilter('event_id', eventIds)
            .order('event_id')
            .order('swimmer_id'),
      );
      final going = <String, List<String>>{};
      for (final r in rows) {
        (going[r['event_id'] as String] ??= []).add(r['swimmer_id'] as String);
      }
      return going;
    } catch (_) {
      return null;
    }
  }

  /// The birthdays the club's coaches added under "My details". Empty if
  /// the birthday update hasn't been run on the database yet, so the rest
  /// of the tab still works.
  Future<List<CoachBirthday>> _coachBirthdays() async {
    try {
      final members = await db
          .from('club_members')
          .select('user_id')
          .eq('club_id', widget.club.clubId)
          .inFilter('role', ['head_coach', 'assistant_coach']);
      final ids = {for (final m in members) m['user_id'] as String}.toList();
      if (ids.isEmpty) return [];
      final people = await db
          .from('profiles')
          .select('full_name, email, birth_date')
          .inFilter('id', ids)
          .not('birth_date', 'is', null);
      return [
        for (final p in people)
          (
            name: (p['full_name'] as String?)?.trim().isNotEmpty == true
                ? (p['full_name'] as String).trim()
                : (p['email'] as String? ?? 'Coach'),
            birthDate: DateTime.parse(p['birth_date'] as String),
          ),
      ];
    } catch (_) {
      return [];
    }
  }

  void _refresh() => setState(() => _data = _load());

  Future<void> _openForm(
    _EventsData data, [
    ClubEvent? event,
    DateTime? day,
  ]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EventFormScreen(
          club: widget.club,
          groups: data.groups,
          event: event,
          initialDate: day,
          swimmers: data.swimmers,
          canPickMeetFor: data.canPickMeetFor,
          canSetDeadline: data.canSetDeadline,
          goingIds: data.going == null
              ? null
              : (event == null ? const [] : data.going![event.id] ?? const []),
        ),
      ),
    );
    if (changed == true && mounted) _refresh();
  }

  String _forWhom(ClubEvent e, List<Group> groups) {
    if (e.wholeClub) return 'Whole club';
    final names = [
      for (final g in groups)
        if (e.groupIds.contains(g.id)) g.name,
    ];
    return names.isEmpty ? 'Archived groups' : names.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_EventsData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(error: snapshot.error, onRetry: _refresh);
        }
        final today = dateOnly();
        final past = data.events.where((e) => e.endDate.isBefore(today));
        final upcoming = data.events.where((e) => !e.endDate.isBefore(today));
        final text = Theme.of(context).textTheme;
        Widget tile(ClubEvent e) => EventTile(
          event: e,
          extra: [
            'For: ${_forWhom(e, data.groups)}',
            ?e.onlyLabel,
            if (e.kind == 'meet' && (data.going?[e.id]?.isNotEmpty ?? false))
              '${data.going![e.id]!.length} going',
            if (e.cancelsTraining) 'Training cancelled',
          ].join('  ·  '),
          onTap: () => _openForm(data, e),
        );
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _openForm(data),
                      icon: const Icon(Icons.add),
                      label: const Text('New event'),
                    ),
                    // In the month view it is under the picked day.
                    if (!_month)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder: (_) => ChangeDayScreen(club: widget.club),
                          ),
                        ),
                        icon: const Icon(Icons.edit_calendar),
                        label: const Text('Change a training day'),
                      ),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.view_list),
                          label: Text('List'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.calendar_month),
                          label: Text('Month'),
                        ),
                      ],
                      selected: {_month},
                      onSelectionChanged: (v) =>
                          setState(() => _month = v.first),
                    ),
                  ],
                ),
              ),
              if (_month) ...[
                MonthCalendarView(
                  club: widget.club,
                  groups: data.groups,
                  swimmers: data.swimmers,
                  coaches: data.coaches,
                  onOpenEvent: (e) => _openForm(data, e),
                  onNewEvent: (day) => _openForm(data, null, day),
                ),
                const SizedBox(height: 16),
                UpcomingBirthdaysCard(
                  swimmers: data.swimmers,
                  coaches: data.coaches,
                ),
              ] else ...[
                UpcomingBirthdaysCard(
                  swimmers: data.swimmers,
                  coaches: data.coaches,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text(
                    'Upcoming (${upcoming.length})',
                    style: text.titleMedium,
                  ),
                ),
                if (upcoming.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(
                      'No upcoming events. Add a meet, a social or anything '
                      'else families should know about.',
                    ),
                  ),
                for (final e in upcoming) tile(e),
                const Divider(height: 32),
                SwitchListTile(
                  title: const Text('Show past events (last 6 months)'),
                  value: _showPast,
                  onChanged: (v) => setState(() {
                    _showPast = v;
                    _data = _load();
                  }),
                ),
                for (final e in past.toList().reversed) tile(e),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Adds a new event, or changes or deletes [event].
/// Pops with true when something was saved or deleted.
class EventFormScreen extends StatefulWidget {
  const EventFormScreen({
    super.key,
    required this.club,
    required this.groups,
    this.event,
    this.swimmers = const [],
    this.goingIds,
    this.initialDate,
    this.canPickMeetFor = false,
    this.canSetDeadline = false,
  });
  final Membership club;
  final List<Group> groups;
  final ClubEvent? event;

  /// The first day of a new event (today if not given).
  final DateTime? initialDate;

  /// The club's active swimmers, to pick who is going to a meet.
  final List<Swimmer> swimmers;

  /// Who is already going (for a meet). Null hides "Swimmers going", for
  /// when the database update for it hasn't been run yet.
  final List<String>? goingIds;

  /// Shows Everyone / Boys only / Girls only on a meet. False before the
  /// database update for it.
  final bool canPickMeetFor;

  /// Shows the sign-up deadline and "Send sign-up alert again" on a meet.
  /// False before the database update for them.
  final bool canSetDeadline;

  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> {
  late final ClubEvent? _old = widget.event;
  late final _title = TextEditingController(text: _old?.title);
  late final _venue = TextEditingController(text: _old?.venue);
  late final _notes = TextEditingController(text: _old?.notes);
  late final _link = TextEditingController(text: _old?.link);
  late String _kind = _old?.kind ?? 'meet';
  late String? _course = _old?.course;

  /// Everyone, male or female. A new meet follows its title ("ALL BOYS")
  /// until the coach picks.
  late String _meetFor = _old?.meetFor ?? 'everyone';
  bool _pickedMeetFor = false;
  late DateTime _startDate =
      _old?.startDate ?? widget.initialDate ?? dateOnly();
  late DateTime _endDate = _old?.endDate ?? widget.initialDate ?? dateOnly();
  late bool _allDay = _old == null ? false : _old.allDay;
  late int _start = _old?.start ?? 7 * 60;
  late int _end = _old?.end ?? 17 * 60;
  late bool _wholeClub = _old?.wholeClub ?? true;
  late final Set<String> _groupIds = {...?_old?.groupIds};
  late bool _cancelTraining = _old?.cancelsTraining ?? false;
  late final Set<String> _going = {...?widget.goingIds};
  late DateTime? _signUpBy = _old?.signUpBy;
  late final Set<int> _remindDays = {
    ...(_old?.signUpRemindDays ?? const [3, 1]),
  };
  late DateTime? _alertAt = _old?.signUpAlertAt;
  bool _notify = true;
  bool _saving = false;

  /// The swimmers ticked as going who the meet is for. The others stay in
  /// [_going] until saving, so changing who it is for and back loses nobody.
  Set<String> get _goingNow => _meetFor == 'everyone' || !widget.canPickMeetFor
      ? _going
      : {..._going}.difference({
          for (final s in widget.swimmers)
            if (s.gender != _meetFor) s.id,
        });

  void _titleChanged(String title) {
    if (_old != null || _pickedMeetFor) return;
    final now = meetForFromName(title);
    if (now != _meetFor) setState(() => _meetFor = now);
  }

  @override
  void dispose() {
    _title.dispose();
    _venue.dispose();
    _notes.dispose();
    _link.dispose();
    super.dispose();
  }

  String? _clean(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  Future<DateTime?> _pickDate(String help, DateTime current, DateTime first) {
    return showDatePicker(
      context: context,
      initialDate: current.isBefore(first) ? first : current,
      firstDate: first,
      lastDate: dateOnly().add(const Duration(days: 730)),
      helpText: help,
    );
  }

  Future<int?> _pickTime(String help, int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: help,
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  /// The earliest day the date pickers allow: today, or the event's own
  /// first day when changing a past event.
  DateTime get _firstAllowed {
    final today = dateOnly();
    final old = _old?.startDate;
    return old != null && old.isBefore(today) ? old : today;
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    String? problem;
    if (_clean(_title) == null) {
      problem = 'Give the event a title.';
    } else if (!_wholeClub && _groupIds.isEmpty) {
      problem = 'Pick at least one group, or Whole club.';
    } else if (!_allDay && _startDate == _endDate && _end <= _start) {
      problem = 'The end time must be after the start time.';
    } else if (_kind == 'meet' && (_signUpBy?.isAfter(_startDate) ?? false)) {
      problem = 'The sign-up deadline must be on or before the first day.';
    }
    if (problem != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    setState(() => _saving = true);
    final isMeet = _kind == 'meet';
    // Send the list when it is (or was) used, so taking everyone off, or
    // changing a meet into a social, takes back their Competition marks.
    final sendGoing =
        widget.goingIds != null &&
        (_going.isNotEmpty || widget.goingIds!.isNotEmpty);
    final ok = await runAction(context, () async {
      final id = await db.rpc(
        'save_event',
        params: {
          'p_event_id': _old?.id,
          'p_club_id': widget.club.clubId,
          'p_title': _clean(_title),
          'p_kind': _kind,
          'p_start_date': dbDate(_startDate),
          'p_end_date': dbDate(_endDate),
          'p_start_time': _allDay ? null : dbTime(_start),
          'p_end_time': _allDay ? null : dbTime(_end),
          'p_venue': _clean(_venue),
          'p_course': _kind == 'meet' ? _course : null,
          'p_notes': _clean(_notes),
          'p_link': _clean(_link),
          'p_group_ids': _wholeClub ? <String>[] : _groupIds.toList(),
          'p_cancel_training': _cancelTraining,
          'p_notify': _notify,
          if (widget.canPickMeetFor) 'p_meet_for': _meetFor,
        },
      );
      if (sendGoing) {
        await db.rpc(
          'save_meet_swimmers',
          params: {
            'p_event_id': id,
            'p_swimmer_ids': isMeet ? _goingNow.toList() : <String>[],
          },
        );
      }
      if (widget.canSetDeadline &&
          (_old?.signUpBy != null || (isMeet && _signUpBy != null))) {
        await db.rpc(
          'save_meet_deadline',
          params: {
            'p_event_id': id,
            'p_sign_up_by': isMeet && _signUpBy != null
                ? dbDate(_signUpBy!)
                : null,
            'p_remind_days': _remindDays.toList(),
          },
        );
      }
    }, done: _old == null ? 'Event added.' : 'Event saved.');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  /// The groups in "For" (every group for the whole club).
  Set<String> get _forGroupIds =>
      _wholeClub ? {for (final g in widget.groups) g.id} : {..._groupIds};

  Future<void> _pickGoing() async {
    final picked = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PickSwimmersGoingScreen(
          swimmers: widget.swimmers,
          groups: widget.groups,
          groupIds: _forGroupIds,
          picked: _goingNow,
          meetFor: widget.canPickMeetFor ? _meetFor : 'everyone',
        ),
      ),
    );
    if (picked != null && mounted) {
      final others = _going.difference(_goingNow);
      setState(
        () => _going
          ..clear()
          ..addAll(picked)
          ..addAll(others),
      );
    }
  }

  /// "Swimmers going" on a meet: how many, their names, and a button to
  /// change the list.
  Widget _goingSection(TextTheme text, ColorScheme scheme) {
    final going = [
      for (final s in widget.swimmers)
        if (_goingNow.contains(s.id)) s,
    ]..sort(compareSwimmers);
    final comingOff = _going.length - _goingNow.length;
    final others = _meetFor == 'male' ? 'girl' : 'boy';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                going.isEmpty
                    ? 'Swimmers going'
                    : 'Swimmers going (${going.length})',
                style: text.bodyMedium,
              ),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: const VisualDensity(
                  horizontal: -2,
                  vertical: -3,
                ),
              ),
              onPressed: _pickGoing,
              icon: Icon(going.isEmpty ? Icons.group_add : Icons.edit),
              label: Text(going.isEmpty ? 'Pick swimmers' : 'Change'),
            ),
          ],
        ),
        if (going.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              going.map((s) => s.listName).join('; '),
              style: text.bodySmall,
            ),
          ),
        if (comingOff > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '$comingOff $others${comingOff == 1 ? '' : 's'} ticked before '
              'will come off when you save.',
              style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Their training on the meet days is marked Competition '
            '(counts like Present), on each day.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// The sign-up deadline of a meet, and when families are reminded of it.
  Widget _deadlineSection(TextTheme text, ColorScheme scheme) {
    const compact = VisualDensity(horizontal: -2, vertical: -3);
    final day = _signUpBy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(visualDensity: compact),
              icon: const Icon(Icons.event_available),
              label: Text(
                day == null
                    ? 'Add sign-up deadline'
                    : 'Sign up by ${formatDayShort(day)}',
              ),
              onPressed: () async {
                final today = dateOnly();
                final first = day != null && day.isBefore(today) ? day : today;
                final last = _startDate.isBefore(first) ? first : _startDate;
                final start = day ?? last;
                final d = await showDatePicker(
                  context: context,
                  initialDate: start.isAfter(last) ? last : start,
                  firstDate: first,
                  lastDate: last,
                  helpText: 'Last day to sign up',
                );
                if (d != null) setState(() => _signUpBy = dateOnly(d));
              },
            ),
            if (day != null)
              TextButton(
                style: TextButton.styleFrom(visualDensity: compact),
                onPressed: () => setState(() => _signUpBy = null),
                child: const Text('Remove'),
              ),
          ],
        ),
        if (day != null) ...[
          const SizedBox(height: 6),
          Text('Remind families', style: text.bodyMedium),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (n, label) in const [
                (7, '1 week before'),
                (3, '3 days before'),
                (1, '1 day before'),
                (0, 'On the last day'),
              ])
                FilterChip(
                  visualDensity: compact,
                  label: Text(label),
                  selected: _remindDays.contains(n),
                  onSelected: (on) => setState(
                    () => on ? _remindDays.add(n) : _remindDays.remove(n),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Sent at 9 AM if the meet has a web link. Not sent to swimmers '
            'ticked as going.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  /// Whether "Send sign-up alert again" makes sense: a saved meet with a
  /// link that hasn't started.
  bool get _canSendAgain =>
      widget.canSetDeadline &&
      _old != null &&
      _old.kind == 'meet' &&
      _old.webLink != null &&
      !_old.startDate.isBefore(dateOnly());

  Future<void> _sendAgain() async {
    final e = _old!;
    final messenger = ScaffoldMessenger.of(context);
    final yes = await confirm(
      context,
      title: 'Send the sign-up alert again?',
      message:
          'Families get the alert for ${e.title} on their phones again. '
          'Swimmers ticked as going, and their parents, are left out. Changes you haven\'t saved '
          'are not in it.',
      yes: 'Send',
    );
    if (!yes || !mounted) return;
    setState(() => _saving = true);
    int? sent;
    final ok = await runAction(context, () async {
      sent = (await db.rpc(
        'send_meet_sign_up_again',
        params: {'p_event_id': e.id},
      ) as num).toInt();
    });
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok && sent != 0) _alertAt = DateTime.now();
    });
    if (!ok) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (sent) {
          0 => 'Nobody to send it to: everyone with a login is going.',
          1 => 'Sent to 1 person.',
          _ => 'Sent to $sent people.',
        }),
      ),
    );
  }

  Widget _sendAgainSection(TextTheme text, ColorScheme scheme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton.icon(
        onPressed: _saving ? null : _sendAgain,
        icon: const Icon(Icons.campaign_outlined),
        label: const Text('Send sign-up alert again'),
      ),
      if (_alertAt case final at?)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Last sent ${formatDayShort(at)}, '
            '${formatTime(at.hour * 60 + at.minute)}.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
    ],
  );

  Future<void> _delete() async {
    final e = _old!;
    final yes = await confirm(
      context,
      title: 'Delete ${e.title}?',
      message: e.cancelsTraining
          ? 'Families will no longer see it, and the training it '
                'cancelled comes back.'
          : 'Families will no longer see it.',
      yes: 'Delete',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => deleteEventAndFiles(e.id),
      done: 'Event deleted.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 10);
    const compact = VisualDensity(horizontal: -2, vertical: -3);
    final smallButton = OutlinedButton.styleFrom(
      visualDensity: compact,
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(_old == null ? 'New event' : 'Edit event'),
        actions: [
          if (_old != null)
            IconButton(
              tooltip: 'Delete event',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : _delete,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ),
          const TopBarEnd(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _title,
            onChanged: _titleChanged,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Title',
              hintText: 'e.g. Dec Age Group Champs',
            ),
          ),
          gap,
          SegmentedButton<String>(
            style: const ButtonStyle(visualDensity: compact),
            showSelectedIcon: false,
            segments: [
              for (final k in eventKinds)
                ButtonSegment(value: k, label: Text(eventKindLabel(k))),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          gap,
          // Days, then "All day" or the times, each on one short row.
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                style: smallButton,
                child: Text('From ${formatDayShort(_startDate)}'),
                onPressed: () async {
                  final d = await _pickDate(
                    'First day',
                    _startDate,
                    _firstAllowed,
                  );
                  if (d == null) return;
                  setState(() {
                    // Keep the same length when the first day moves.
                    final length = _endDate.difference(_startDate);
                    _startDate = dateOnly(d);
                    _endDate = _startDate.add(length);
                  });
                },
              ),
              OutlinedButton(
                style: smallButton,
                child: Text('To ${formatDayShort(_endDate)}'),
                onPressed: () async {
                  final d = await _pickDate('Last day', _endDate, _startDate);
                  if (d != null) setState(() => _endDate = dateOnly(d));
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                visualDensity: compact,
                label: const Text('All day'),
                selected: _allDay,
                onSelected: (v) => setState(() => _allDay = v),
              ),
              if (!_allDay) ...[
                OutlinedButton(
                  style: smallButton,
                  child: Text('Starts ${formatTime(_start)}'),
                  onPressed: () async {
                    final m = await _pickTime('Starts', _start);
                    if (m != null) setState(() => _start = m);
                  },
                ),
                OutlinedButton(
                  style: smallButton,
                  child: Text('Ends ${formatTime(_end)}'),
                  onPressed: () async {
                    final m = await _pickTime('Ends', _end);
                    if (m != null) setState(() => _end = m);
                  },
                ),
              ],
            ],
          ),
          gap,
          TextField(
            controller: _venue,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Venue (optional)',
              hintText: 'e.g. Rizal Memorial Pool',
            ),
          ),
          if (_kind == 'meet') ...[
            gap,
            Row(
              children: [
                Text('Course', style: text.bodyMedium),
                const SizedBox(width: 12),
                Expanded(
                  child: SegmentedButton<String>(
                    style: const ButtonStyle(visualDensity: compact),
                    showSelectedIcon: false,
                    emptySelectionAllowed: true,
                    segments: const [
                      ButtonSegment(value: 'lcm', label: Text('LCM 50 m')),
                      ButtonSegment(value: 'scm', label: Text('SCM 25 m')),
                    ],
                    selected: {?_course},
                    onSelectionChanged: (s) =>
                        setState(() => _course = s.isEmpty ? null : s.first),
                  ),
                ),
              ],
            ),
            if (widget.canPickMeetFor) ...[
              gap,
              SegmentedButton<String>(
                key: const ValueKey('meet-for'),
                style: const ButtonStyle(visualDensity: compact),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'everyone', label: Text('Everyone')),
                  ButtonSegment(value: 'male', label: Text('Boys only')),
                  ButtonSegment(value: 'female', label: Text('Girls only')),
                ],
                selected: {_meetFor},
                onSelectionChanged: (s) => setState(() {
                  _meetFor = s.first;
                  _pickedMeetFor = true;
                }),
              ),
            ],
          ],
          gap,
          Text('For', style: text.bodyMedium),
          const SizedBox(height: 4),
          // "Whole club" or any mix of groups.
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                visualDensity: compact,
                label: const Text('Whole club'),
                selected: _wholeClub,
                onSelected: (on) => setState(() {
                  _wholeClub = on;
                  if (on) _groupIds.clear();
                }),
              ),
              for (final g in widget.groups)
                FilterChip(
                  visualDensity: compact,
                  label: Text(g.name),
                  selected: !_wholeClub && _groupIds.contains(g.id),
                  onSelected: (on) => setState(() {
                    on ? _groupIds.add(g.id) : _groupIds.remove(g.id);
                    _wholeClub = _groupIds.isEmpty;
                  }),
                ),
            ],
          ),
          if (_kind == 'meet' && widget.goingIds != null) ...[
            gap,
            _goingSection(text, scheme),
          ],
          if (_kind == 'meet') ...[
            const Divider(height: 24),
            if (_old != null) ...[
              MeetFilesSection(
                eventId: _old.id,
                clubId: widget.club.clubId,
                meetDate: _old.startDate,
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          MeetSplitsScreen(club: widget.club, meet: _old),
                    ),
                  ),
                  icon: const Icon(Icons.timer_outlined),
                  label: const Text('Enter splits'),
                ),
              ),
            ] else
              Text(
                'Save the meet first, then open it again to upload the '
                'meet program and timelines.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            const Divider(height: 24),
          ],
          gap,
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Notes (optional)',
              hintText: 'e.g. Warm-up 6:15 AM. Bring club cap and shirt.',
            ),
          ),
          gap,
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Web link (optional)',
              hintText: _kind == 'meet'
                  ? 'Sign-up or meet information page'
                  : 'Information page',
              helperText: _kind == 'meet'
                  ? 'Families open it with "Join this meet".'
                  : null,
            ),
          ),
          if (_kind == 'meet' && widget.canSetDeadline) ...[
            gap,
            _deadlineSection(text, scheme),
            if (_canSendAgain) ...[gap, _sendAgainSection(text, scheme)],
          ],
          const SizedBox(height: 4),
          CheckboxListTile(
            dense: true,
            visualDensity: compact,
            contentPadding: EdgeInsets.zero,
            title: const Text('Cancel training these days'),
            subtitle: Text(
              _wholeClub
                  ? 'Rest days for the whole club.'
                  : 'Rest days for the groups picked above.',
            ),
            value: _cancelTraining,
            onChanged: (v) => setState(() => _cancelTraining = v ?? false),
          ),
          CheckboxListTile(
            dense: true,
            visualDensity: compact,
            contentPadding: EdgeInsets.zero,
            title: Text(
              _old == null
                  ? 'Notify families'
                  : 'Notify families of the change',
            ),
            subtitle: Text(
              _kind == 'meet'
                  ? 'The first alert with a web link asks them to sign up.'
                  : 'They get an alert on their phone.',
            ),
            value: _notify,
            onChanged: (v) => setState(() => _notify = v ?? true),
          ),
        ],
      ),
    );
  }
}

/// Picks the swimmers going to a meet: the swimmers in [groupIds] (the
/// groups in "For"), "Last, First" from A to Z, with a search box and an
/// All / Boys / Girls switch (left out when the meet is only for one of
/// them, and then only those swimmers are listed). "Tick all shown" only touches the swimmers
/// on screen; a line tells how many ticked swimmers the switch hides.
/// Swimmers already picked from other groups stay on the list so they
/// can be unticked. Pops with the new set, or null to cancel.
class PickSwimmersGoingScreen extends StatefulWidget {
  const PickSwimmersGoingScreen({
    super.key,
    required this.swimmers,
    required this.groups,
    required this.groupIds,
    required this.picked,
    this.meetFor = 'everyone',
  });
  final List<Swimmer> swimmers;
  final List<Group> groups;
  final Set<String> groupIds;
  final Set<String> picked;

  /// Everyone, male or female: who the meet is for.
  final String meetFor;

  @override
  State<PickSwimmersGoingScreen> createState() =>
      _PickSwimmersGoingScreenState();
}

class _PickSwimmersGoingScreenState extends State<PickSwimmersGoingScreen> {
  late final Set<String> _picked = {...widget.picked};
  String _search = '';

  /// 'male', 'female', or null for everyone.
  late String? _gender = widget.meetFor == 'everyone' ? null : widget.meetFor;

  @override
  Widget build(BuildContext context) {
    final groupNames = {for (final g in widget.groups) g.id: g.name};
    final words = _search.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final shown = [
      for (final s in widget.swimmers)
        if ((widget.groupIds.contains(s.currentGroupId) ||
                widget.picked.contains(s.id)) &&
            (_gender == null || s.gender == _gender) &&
            words.every((w) => s.searchName.toLowerCase().contains(w)))
          s,
    ]..sort(compareSwimmers);
    final allShownPicked =
        shown.isNotEmpty && shown.every((s) => _picked.contains(s.id));
    final hiddenPicked = _gender == null
        ? 0
        : widget.swimmers
              .where((s) => s.gender != _gender && _picked.contains(s.id))
              .length;
    final hiddenWord = _gender == 'male'
        ? (hiddenPicked == 1 ? 'girl is' : 'girls are')
        : (hiddenPicked == 1 ? 'boy is' : 'boys are');
    return Scaffold(
      appBar: AppBar(
        title: Text('Swimmers going (${_picked.length})'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _picked),
              child: const Text('Done'),
            ),
          ),
          const TopBarEnd(),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by name',
              ),
              onChanged: (v) => setState(() => _search = v.trim()),
            ),
          ),
          if (widget.meetFor != 'everyone')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                widget.meetFor == 'male'
                    ? 'This meet is for boys only, so only boys are listed.'
                    : 'This meet is for girls only, so only girls are listed.',
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<String?>(
                  key: const ValueKey('going-gender'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: null, label: Text('All')),
                    ButtonSegment(value: 'male', label: Text('Boys')),
                    ButtonSegment(value: 'female', label: Text('Girls')),
                  ],
                  selected: {_gender},
                  onSelectionChanged: (s) => setState(() => _gender = s.first),
                ),
              ),
            ),
          if (hiddenPicked > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text('$hiddenPicked $hiddenWord also ticked.'),
                  ),
                  TextButton(
                    onPressed: () => setState(
                      () => _gender = _gender == 'male' ? 'female' : 'male',
                    ),
                    child: const Text('Show'),
                  ),
                ],
              ),
            ),
          CheckboxListTile(
            dense: true,
            title: Text(allShownPicked ? 'Untick all shown' : 'Tick all shown'),
            value: allShownPicked,
            onChanged: shown.isEmpty
                ? null
                : (_) => setState(() {
                    for (final s in shown) {
                      allShownPicked ? _picked.remove(s.id) : _picked.add(s.id);
                    }
                  }),
          ),
          const Divider(height: 1),
          Expanded(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _gender == null && _search.isEmpty
                          ? 'No swimmers in the groups picked in "For".'
                          : 'No swimmers match.',
                    ),
                  )
                : ListView(
                    children: [
                      for (final s in shown)
                        CheckboxListTile(
                          dense: true,
                          title: Text(s.listName),
                          subtitle: Text(groupNames[s.currentGroupId] ?? ''),
                          value: _picked.contains(s.id),
                          onChanged: (on) => setState(
                            () => on == true
                                ? _picked.add(s.id)
                                : _picked.remove(s.id),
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
