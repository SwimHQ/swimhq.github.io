import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../club_logo/club_logo.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'today_tab.dart' show SessionAttendanceTile, loadOverview;

/// One swimmer's mark while the coach is editing it.
class _Mark {
  _Mark(this.status, this.reason, this.note);
  String status;
  String? reason; // only for Excused
  String? note; // coaches only
}

/// Take attendance for one session. Everyone starts as Absent, so the
/// coach only taps the exceptions and then Save.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    super.key,
    required this.club,
    required this.session,
  });
  final Membership club;
  final SessionOverview session;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  /// The session on screen. The coach can switch to another group's
  /// session from the title, so this can change.
  late SessionOverview _session = widget.session;
  late Future<List<RosterEntry>> _roster = _load();
  final Map<String, _Mark> _marks = {};
  bool _changed = false;
  bool _saving = false;

  /// What the coach typed in the search box. It only hides rows: every
  /// swimmer keeps their mark and is still saved.
  final _searchBox = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchBox.dispose();
    super.dispose();
  }

  Future<List<RosterEntry>> _load() async {
    final rows = await db.rpc(
      'session_roster',
      params: {'p_session_id': _session.sessionId},
    );
    final roster = [for (final r in rows as List) RosterEntry.fromRow(r)]
      ..sort(
        (a, b) =>
            compareNames(a.firstName, a.lastName, b.firstName, b.lastName),
      );
    _marks
      ..clear()
      ..addAll({
        for (final e in roster)
          e.swimmerId: _Mark(e.status ?? 'absent', e.excuseReason, e.note),
      });
    _changed = false;
    return roster;
  }

  void _reload() => setState(() => _roster = _load());

  bool get _canEdit =>
      widget.club.isCoach &&
      !_session.cancelled &&
      canMarkAttendance(_session.date, isHeadCoach: widget.club.isHeadCoach);

  // Swimmers away at a meet keep their Competition mark.
  void _allPresent() => setState(() {
    for (final m in _marks.values) {
      if (m.status == 'competition') continue;
      m.status = 'present';
      m.reason = null;
    }
    _changed = true;
  });

  Future<void> _editNote(RosterEntry e) async {
    final m = _marks[e.swimmerId]!;
    final controller = TextEditingController(text: m.note ?? '');
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Note for ${e.firstName}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 200,
          decoration: const InputDecoration(
            hintText: 'e.g. fever, left early for a test',
            helperText: 'Only coaches see notes.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (note == null) return;
    setState(() {
      m.note = note.isEmpty ? null : note;
      _changed = true;
    });
  }

  Future<void> _save(List<RosterEntry> roster) async {
    final missing = [
      for (final e in roster)
        if (_marks[e.swimmerId]!.status == 'excused' &&
            _marks[e.swimmerId]!.reason == null)
          e.firstName,
    ];
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pick Medical, School or Family for ${missing.join(', ')}.',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_attendance',
        params: {
          'p_session_id': _session.sessionId,
          'p_marks': [
            for (final e in roster)
              {
                'swimmer_id': e.swimmerId,
                'status': _marks[e.swimmerId]!.status,
                'excuse_reason': _marks[e.swimmerId]!.reason,
                'note': _marks[e.swimmerId]!.note,
              },
          ],
        },
      ),
      done: 'Attendance saved.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) navigator.pop(true);
  }

  Future<void> _clear() async {
    final yes = await confirm(
      context,
      title: 'Clear this attendance?',
      message:
          'Every mark for this session is removed, and families no '
          'longer see it. Do this if attendance was taken by mistake or '
          'before cancelling the session.',
      yes: 'Clear',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc(
        'clear_attendance',
        params: {'p_session_id': _session.sessionId},
      ),
      done: 'Attendance cleared.',
    );
    if (ok) navigator.pop(true);
  }

  Future<bool> _confirmLeave() async {
    if (!_changed || !_canEdit) return true;
    return confirm(
      context,
      title: 'Leave without saving?',
      message: 'The marks you changed are not saved yet.',
      yes: 'Leave',
    );
  }

  /// Shows the other groups' sessions (same day, plus any not taken in the
  /// last 7 days) and opens the one the coach picks, without going back.
  Future<void> _switchGroup() async {
    final today = dateOnly();
    final day = dateOnly(_session.date);
    final weekAgo = today.subtract(const Duration(days: 7));
    final picked = await showModalBottomSheet<SessionOverview>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _SwitchGroupSheet(
        current: _session,
        sessions: loadOverview(
          widget.club.clubId,
          day.isBefore(weekAgo) ? day : weekAgo,
          day.isAfter(today) ? day : today,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked.sessionId == _session.sessionId) return;
    if (!await _confirmLeave() || !mounted) return;
    setState(() {
      _session = picked;
      _changed = false;
      _searchBox.clear();
      _search = '';
      _roster = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return PopScope(
      canPop: !_changed || !_canEdit,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmLeave()) {
          _changed = false;
          navigator.pop();
        }
      },
      child: FutureBuilder<List<RosterEntry>>(
        future: _roster,
        builder: (context, snapshot) {
          final roster = snapshot.data;
          return Scaffold(
            appBar: AppBar(
              title: Tooltip(
                message: 'Switch group',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _switchGroup,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${s.groupName}  ·  ${formatDayShort(s.date)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                if (_canEdit && s.isMarked)
                  PopupMenuButton<String>(
                    onSelected: (_) => _clear(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'clear',
                        child: Text('Clear attendance'),
                      ),
                    ],
                  ),
                const ClubLogoBadge(),
              ],
            ),
            bottomNavigationBar: roster == null || roster.isEmpty || !_canEdit
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                        onPressed: _saving ? null : () => _save(roster),
                        icon: const Icon(Icons.check),
                        label: Text(_saving ? 'Saving...' : 'Save'),
                      ),
                    ),
                  ),
            body: roster == null
                ? LoadState(error: snapshot.error, onRetry: _reload)
                : _body(roster),
          );
        },
      ),
    );
  }

  Widget _body(List<RosterEntry> roster) {
    final s = _session;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final summary = AttendanceSummary(
      roster.map((e) => _marks[e.swimmerId]!.status),
    );
    final shown = [
      for (final e in roster)
        if (nameMatchesSearch(_search, e.firstName, e.lastName)) e,
    ];
    RosterEntry? last;
    for (final e in roster) {
      if (e.markedAt != null &&
          (last == null || e.markedAt!.isAfter(last.markedAt!))) {
        last = e;
      }
    }
    final notice = s.cancelled
        ? 'This session was cancelled, so it has no attendance.'
        : !widget.club.isCoach
        ? 'Read only.'
        : s.date.isAfter(dateOnly())
        ? 'This session hasn\'t happened yet. Take attendance on the day.'
        : !_canEdit
        ? 'This session was more than 7 days ago. Only the head coach can '
              'change it now.'
        : null;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            [
              timeRange(s.start, s.end),
              if (s.label != null) s.label!,
              if (s.venue != null) s.venue!,
            ].join('  ·  '),
            style: text.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            '${roster.length} swimmers   '
            '${[for (final st in attendanceStatuses)
              if (summary.count(st) > 0) '${attendanceLetter(st)} ${summary.count(st)}'].join('  ')}',
          ),
        ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Updated by ${last.markedBy ?? 'a coach'} '
              'on ${formatDayShort(last.markedAt!)} at '
              '${formatTime(last.markedAt!.hour * 60 + last.markedAt!.minute)}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (s.isMarked == false && _canEdit && roster.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Not taken yet. Everyone starts as Absent: pick a mark for '
              'each swimmer who came (or tap All present), then Save.'
              '${_marks.values.any((m) => m.status == 'competition') ? ' Swimmers going to a meet are already marked Competition.' : ''}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(notice, style: TextStyle(color: scheme.error)),
          ),
        if (roster.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_canEdit)
                  OutlinedButton.icon(
                    onPressed: _allPresent,
                    icon: const Icon(Icons.done_all),
                    label: const Text('All present'),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: TextField(
                    controller: _searchBox,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search swimmers',
                      suffixIcon: _search.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() {
                                _searchBox.clear();
                                _search = '';
                              }),
                            ),
                    ),
                    onChanged: (v) => setState(() => _search = v.trim()),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 16),
        if (roster.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No swimmers were in this group on this day.'),
          ),
        if (shown.isEmpty && roster.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No swimmers match "$_search".'),
          ),
        for (final e in shown) _swimmerRow(e),
      ],
    );
  }

  /// The dropdown choices: each mark, with Excused split by reason so one
  /// tap sets both. Values look like "late" or "excused:medical".
  static final _choices = [
    for (final st in attendanceStatuses)
      if (st == 'excused')
        for (final r in excuseReasons) 'excused:$r'
      else
        st,
  ];

  static String _choiceLabel(String choice) => choice.startsWith('excused:')
      ? 'Excused (${excuseLabel(choice.substring(8))})'
      : attendanceLabel(choice);

  Color _choiceColour(String status, ColorScheme scheme) => switch (status) {
    'present' || 'competition' => BrandColors.success,
    'absent' => scheme.error,
    'excused' => BrandColors.secondaryText,
    _ => BrandColors.warning,
  };

  /// One line per swimmer: name, note button and a dropdown with the mark.
  Widget _swimmerRow(RosterEntry e) {
    final m = _marks[e.swimmerId]!;
    final edit = _canEdit;
    final scheme = Theme.of(context).colorScheme;
    // An Excused mark with no reason yet (from older data) shows as
    // "Excused (Medical)" only once a reason is picked.
    final value = m.status == 'excused'
        ? (m.reason == null ? null : 'excused:${m.reason}')
        : m.status;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.listName,
                  style: Theme.of(context).textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (edit || m.note != null)
                IconButton(
                  tooltip: m.note == null ? 'Add a note' : 'Edit note',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    m.note == null
                        ? Icons.note_add_outlined
                        : Icons.sticky_note_2,
                  ),
                  onPressed: edit ? () => _editNote(e) : null,
                ),
              DropdownButton<String>(
                value: value,
                hint: const Text('Pick a reason'),
                underline: const SizedBox.shrink(),
                onChanged: edit
                    ? (choice) {
                        if (choice == null) return;
                        setState(() {
                          if (choice.startsWith('excused:')) {
                            m.status = 'excused';
                            m.reason = choice.substring(8);
                          } else {
                            m.status = choice;
                            m.reason = null;
                          }
                          _changed = true;
                        });
                      }
                    : null,
                items: [
                  for (final c in _choices)
                    DropdownMenuItem(
                      value: c,
                      child: Text(
                        _choiceLabel(c),
                        style: TextStyle(
                          color: _choiceColour(c.split(':').first, scheme),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (m.note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Note: ${m.note}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          const Divider(height: 1),
        ],
      ),
    );
  }
}

/// The list behind "Switch group": every group's sessions on the same day,
/// plus sessions still needing attendance. Tap one to open it.
class _SwitchGroupSheet extends StatelessWidget {
  const _SwitchGroupSheet({required this.current, required this.sessions});
  final SessionOverview current;
  final Future<List<SessionOverview>> sessions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: FutureBuilder<List<SessionOverview>>(
          future: sessions,
          builder: (context, snapshot) {
            final all = snapshot.data;
            if (all == null) {
              return SizedBox(
                height: 160,
                child: LoadState(error: snapshot.error),
              );
            }
            final choices = switchGroupChoices(all, current);
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Text('Switch group', style: text.titleMedium),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Sessions on ${formatDayShort(current.date)}, plus any '
                    'not taken in the last 7 days.',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (choices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No other sessions to switch to.'),
                  ),
                for (final (group, list) in choices) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(group, style: text.titleSmall),
                  ),
                  for (final s in list)
                    s.sessionId == current.sessionId
                        ? ListTile(
                            leading: const Icon(Icons.check),
                            title: Text(
                              '${formatDayShort(s.date)}   '
                              '${timeRange(s.start, s.end)}',
                            ),
                            subtitle: const Text('Open now'),
                            enabled: false,
                          )
                        : SessionAttendanceTile(
                            session: s,
                            showDate: true,
                            onTap: () => Navigator.pop(context, s),
                          ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
