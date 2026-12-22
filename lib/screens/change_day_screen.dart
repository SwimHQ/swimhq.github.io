import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import '../day_schedule.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';
import 'schedule_forms.dart';

/// Sets the training of every group for one day (a holiday, another pool)
/// on one screen, and saves it in one go. Only that day changes. Pops with
/// true when something was saved.
class ChangeDayScreen extends StatefulWidget {
  const ChangeDayScreen({
    super.key,
    required this.club,
    this.date,
    this.loader,
    this.rpc,
  });
  final Membership club;

  /// The day to start on (today if not given).
  final DateTime? date;

  /// For tests: used instead of reading and changing the database.
  final Future<List<GroupDay>> Function(DateTime day)? loader;
  final Future<void> Function(String fn, Map<String, dynamic> params)? rpc;

  @override
  State<ChangeDayScreen> createState() => _ChangeDayScreenState();
}

class _ChangeDayScreenState extends State<ChangeDayScreen> {
  late DateTime _date = widget.date ?? dateOnly();
  List<GroupDay>? _days;
  Object? _error;
  int _loadNr = 0;
  bool _notify = true;
  bool _saving = false;
  bool _savedSomething = false;
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final nr = ++_loadNr;
    setState(() {
      _days = null;
      _error = null;
    });
    try {
      final days = await (widget.loader ?? _fetch)(_date);
      if (mounted && nr == _loadNr) setState(() => _days = days);
    } catch (e) {
      if (mounted && nr == _loadNr) setState(() => _error = e);
    }
  }

  /// The groups this coach may change, with their sessions on [day].
  Future<List<GroupDay>> _fetch(DateTime day) async {
    final groups = sortGroups([
      for (final r
          in await db
              .from('groups')
              .select()
              .eq('club_id', widget.club.clubId)
              .isFilter('archived_at', null))
        Group.fromRow(r),
    ]);
    final results = await Future.wait<dynamic>([
      Future.wait([
        for (final g in groups)
          db.rpc('can_edit_schedule', params: {'p_group_id': g.id}),
      ]),
      db
          .from('sessions')
          .select()
          .eq('club_id', widget.club.clubId)
          .eq('session_date', dbDate(day)),
      db
          .from('weekly_sessions')
          .select('id')
          .eq('club_id', widget.club.clubId)
          .eq('weekday', day.weekday)
          .eq('for_selected', true),
    ]);
    final sessions = [for (final r in results[1]) TrainingSession.fromRow(r)]
      ..sort((a, b) => a.start.compareTo(b.start));
    final someOnly = {for (final r in results[2]) r['id'] as String};
    return [
      for (final (i, g) in groups.indexed)
        if (results[0][i] == true)
          GroupDay(g, [
            for (final s in sessions)
              if (s.groupId == g.id) s,
          ], someOnlyLines: someOnly),
    ];
  }

  int get _changedCount => _days?.where((d) => d.changed).length ?? 0;

  Future<bool> _okToLeave() async =>
      _changedCount == 0 ||
      await confirm(
        context,
        title: 'Leave without saving?',
        message: 'Your changes to ${formatDayShort(_date)} are not saved yet.',
        yes: 'Leave',
      );

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: dateOnly(),
      lastDate: lastChangeableDay(),
      helpText: 'Which day?',
    );
    if (picked == null || !mounted || dateOnly(picked) == _date) return;
    if (!await _okToLeave() || !mounted) return;
    _date = dateOnly(picked);
    _load();
  }

  // ----- For all groups -----

  Future<void> _sameTime() async {
    final form = await showSessionEditForm(
      context,
      title: 'Same time for all groups',
      hint:
          'This becomes each group\'s only session that day. Leave the name, '
          'pool or notes empty to keep each group\'s own.',
      start: 7 * 60,
      end: 9 * 60,
    );
    if (form == null || !mounted) return;
    setState(() {
      for (final d in bulkGroups(_days!)) {
        d.setOnly(
          start: form.start,
          end: form.end,
          label: form.label,
          venue: form.venue,
          notes: form.notes,
        );
      }
    });
  }

  Future<void> _samePool() async {
    final pool = await showDialog<String>(
      context: context,
      builder: (_) => const _PoolDialog(),
    );
    if (pool == null || !mounted) return;
    setState(() {
      for (final d in _days!) {
        d.setPool(pool);
      }
    });
  }

  void _noTraining() => setState(() {
    for (final d in _days!) {
      d.removeAll();
    }
  });

  // ----- One group -----

  Future<void> _addSession(GroupDay d) async {
    final form = await showSessionEditForm(
      context,
      title: 'Add a session for ${d.group.name}',
      hint: 'Only on ${formatDayShort(_date)}.',
      start: 7 * 60,
      end: 9 * 60,
    );
    if (form == null || !mounted) return;
    setState(
      () => d.slots.add(
        DaySlot.added(
          start: form.start,
          end: form.end,
          label: form.label,
          venue: form.venue,
          notes: form.notes,
        ),
      ),
    );
  }

  Future<void> _editDetails(GroupDay d, DaySlot s) async {
    final form = await showSessionEditForm(
      context,
      title: '${d.group.name}, ${formatDayShort(_date)}',
      hint: 'Only this day changes. The weekly schedule stays.',
      start: s.start,
      end: s.end,
      label: s.label,
      venue: s.venue,
      notes: s.notes,
    );
    if (form == null || !mounted) return;
    setState(() {
      s
        ..start = form.start
        ..end = form.end
        ..label = form.label
        ..venue = form.venue
        ..notes = form.notes;
    });
  }

  Future<void> _pickTime(DaySlot s, {required bool start}) async {
    final now = start ? s.start : s.end;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60),
      helpText: start ? 'From' : 'To',
    );
    if (t == null || !mounted) return;
    final minutes = t.hour * 60 + t.minute;
    setState(() => start ? s.moveStart(minutes) : s.end = minutes);
  }

  // ----- Saving -----

  Future<bool> _call(String fn, Map<String, dynamic> params, String done) {
    return runAction(context, () async {
      if (widget.rpc != null) return widget.rpc!(fn, params);
      try {
        await db.rpc(fn, params: params);
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') rethrow;
        throw const PostgrestException(
          message:
              'This needs the newest database update first (the file ending '
              'in change_day_schedule.sql).',
        );
      }
    }, done: done);
  }

  Future<void> _save() async {
    final days = _days!;
    for (final d in days) {
      if (d.changed && d.hasMistake) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${d.group.name}: the end time must be after the start time.',
            ),
          ),
        );
        return;
      }
    }
    setState(() => _saving = true);
    final reason = _reason.text.trim();
    final ok = await _call('set_day_schedule', {
      'p_club_id': widget.club.clubId,
      'p_date': dbDate(_date),
      'p_plan': dayPlan(days),
      'p_reason': reason.isEmpty ? null : reason,
      'p_notify': _notify,
    }, 'Training for ${formatDayShort(_date)} saved.');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  Future<void> _backToUsual() async {
    final yes = await confirm(
      context,
      title: 'Back to the usual schedule?',
      message:
          '${formatDayShort(_date)} goes back to how it was before it was '
          'changed here, for every group below.'
          '${_notify ? ' Swimmers and parents get an alert.' : ''}',
      yes: 'Back to usual',
    );
    if (!yes || !mounted) return;
    setState(() => _saving = true);
    final ok = await _call('reset_day_schedule', {
      'p_club_id': widget.club.clubId,
      'p_date': dbDate(_date),
      'p_group_ids': [
        for (final d in _days!)
          if (d.savedChange) d.group.id,
      ],
      'p_notify': _notify,
    }, '${formatDayShort(_date)} is back to the usual schedule.');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      _savedSomething = true;
      _load();
    }
  }

  // ----- The screen -----

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final n = _changedCount;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _okToLeave()) navigator.pop(_savedSomething);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Change a training day'),
          actions: const [TopBarEnd()],
        ),
        bottomNavigationBar: n == 0
            ? null
            : SafeArea(
                child: PageWidth(
                  heightFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          'Save ${formatDayShort(_date)} for $n '
                          'group${n == 1 ? '' : 's'}',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        body: PageWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _pickDate,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    '${weekdayNames[_date.weekday - 1]} ${formatDate(_date)}',
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Only this day changes. The weekly schedule stays.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (days == null)
                LoadState(error: _error, onRetry: _load)
              else if (days.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Text(
                    'There are no groups whose schedule you can change.',
                  ),
                )
              else
                ..._content(days),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(List<GroupDay> days) {
    final text = Theme.of(context).textTheme;
    final training = days.any((d) => d.hasTraining);
    return [
      if (days.any((d) => d.savedChange))
        Card(
          margin: const EdgeInsets.only(top: 12),
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('This day was changed'),
            trailing: TextButton(
              onPressed: _saving ? null : _backToUsual,
              child: const Text('Back to usual'),
            ),
          ),
        ),
      const SizedBox(height: 16),
      Text('For all groups', style: text.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: _sameTime,
            icon: const Icon(Icons.schedule),
            label: const Text('Same time'),
          ),
          OutlinedButton.icon(
            onPressed: training ? _samePool : null,
            icon: const Icon(Icons.pool),
            label: const Text('Same pool'),
          ),
          OutlinedButton.icon(
            onPressed: training ? _noTraining : null,
            icon: const Icon(Icons.event_busy),
            label: const Text('No training'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text('Or set each group', style: text.titleSmall),
      const SizedBox(height: 4),
      for (final d in days) _groupCard(d),
      const SizedBox(height: 12),
      TextField(
        controller: _reason,
        decoration: const InputDecoration(
          labelText: 'Reason (optional)',
          hintText: 'e.g. Holiday, or pool closed',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tell swimmers and parents'),
        subtitle: const Text('One alert each, with their new times.'),
        value: _notify,
        onChanged: (v) => setState(() => _notify = v),
      ),
    ];
  }

  Widget _groupCard(GroupDay d) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LevelBadge(level: d.group.level, colour: d.group.colour),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(d.group.name, style: theme.textTheme.titleMedium),
                ),
                if (d.changed)
                  TextButton(
                    onPressed: () => setState(d.undo),
                    child: const Text('Undo'),
                  ),
                IconButton(
                  tooltip: 'Add a session for ${d.group.name}',
                  icon: const Icon(Icons.add),
                  onPressed: () => _addSession(d),
                ),
              ],
            ),
            if (d.slots.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text('No training this day'),
              ),
            for (final s in d.slots) _slotRow(d, s),
          ],
        ),
      ),
    );
  }

  Widget _slotRow(GroupDay d, DaySlot s) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    if (s.off) {
      final reason = s.saved?.cancelReason;
      return Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: timeRange(s.start, s.end),
                    style: const TextStyle(
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  TextSpan(
                    text:
                        '  No training'
                        '${s.saved!.cancelled && reason != null ? ' ($reason)' : ''}',
                  ),
                ],
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => s.off = false),
            child: const Text('Bring back'),
          ),
        ],
      );
    }
    final details = [
      if (s.someOnly) 'Some swimmers only',
      ?s.label,
      ?s.venue,
      ?s.notes,
    ];
    final bad = s.end <= s.start;
    final timeStyle = OutlinedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 10),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton(
                      style: timeStyle,
                      onPressed: () => _pickTime(s, start: true),
                      child: Text(formatTime(s.start)),
                    ),
                    const Text('to'),
                    OutlinedButton(
                      style: timeStyle,
                      onPressed: () => _pickTime(s, start: false),
                      child: Text(formatTime(s.end)),
                    ),
                  ],
                ),
                if (bad)
                  Text(
                    'The end time must be after the start time.',
                    style: small?.copyWith(color: theme.colorScheme.error),
                  ),
                if (details.isNotEmpty)
                  Text(
                    details.join('  ·  '),
                    style: small,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Name, pool or notes',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _editDetails(d, s),
          ),
          IconButton(
            tooltip: 'No training',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => d.remove(s)),
          ),
        ],
      ),
    );
  }
}

/// Asks for the pool every session moves to.
class _PoolDialog extends StatefulWidget {
  const _PoolDialog();
  @override
  State<_PoolDialog> createState() => _PoolDialogState();
}

class _PoolDialogState extends State<_PoolDialog> {
  final _pool = TextEditingController();

  @override
  void dispose() {
    _pool.dispose();
    super.dispose();
  }

  void _done() {
    final pool = _pool.text.trim();
    if (pool.isNotEmpty) Navigator.pop(context, pool);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Same pool for all groups'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Each group keeps its own time.'),
        TextField(
          controller: _pool,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Pool'),
          onSubmitted: (_) => _done(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Set')),
    ],
  );
}
