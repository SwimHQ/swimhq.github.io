import 'package:material_ui/material_ui.dart';

import '../open_club.dart';
import '../attendance_rules.dart';
import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../training_plan.dart';
import '../widgets/cant_make_it.dart';
import '../widgets/common.dart';
import '../widgets/training_plan_parts.dart';
import 'today_tab.dart' show SessionAttendanceTile, loadOverview;

/// One swimmer's mark while the coach is editing it.
class _Mark {
  _Mark(this.status, this.reason, this.note);
  String status;
  String? reason; // only for Excused
  String? note; // for coaches and the swimmer's parents
}

/// Take attendance for one session. Everyone starts as Absent, so the
/// coach only taps the exceptions and then Save. On a past day, swimmers
/// who joined the group later are listed too ("Joined later"); they start
/// as Not marked and are only saved if the coach picks a mark.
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
  /// The sessions on screen. The first is the one the coach opened; more
  /// can be added with "Add group" to mark several groups on one page. The
  /// coach can also switch to another group's session from the title.
  late List<SessionOverview> _sessions = [widget.session];

  /// Each session's swimmers, by session id.
  final Map<String, List<RosterEntry>> _rosters = {};
  late Future<void> _loading = _loadAll();

  /// Swimmers who joined each session's group after its day, by session
  /// id. They start as Not marked instead of Absent.
  final Map<String, Set<String>> _later = {};

  /// Who said they can't make it, by the same key as [_marks]. It only
  /// shows under their name: the coach decides if it is Excused or Absent.
  final Map<String, Absence> _absences = {};

  /// Marks by "sessionId|swimmerId", so a swimmer is saved to the session
  /// of the group they were listed under.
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

  SessionOverview get _first => _sessions.first;
  bool get _combined => _sessions.length > 1;

  static String _key(String sessionId, String swimmerId) =>
      '$sessionId|$swimmerId';

  /// Nicknames by swimmer id.
  Map<String, String> _nicknames = {};

  /// Swimmers who are inactive now. Marking that they came makes them
  /// active again.
  Set<String> _inactive = {};

  Future<(List<RosterEntry>, Set<String>, Map<String, Absence>)> _fetch(
    SessionOverview s,
  ) async {
    final params = {'p_session_id': s.sessionId};
    final results = await Future.wait([
      db.rpc('session_roster', params: params),
      // Works only once the "new swimmers on past days" SQL is run; until
      // then nobody is listed as joined later.
      db
          .rpc('session_joined_later', params: params)
          .then<Object?>((v) => v, onError: (_) => const []),
      loadSessionAbsences(s.sessionId),
    ]);
    return (
      [for (final r in results[0] as List) RosterEntry.fromRow(r)],
      {for (final id in (results[1] as List? ?? const [])) id as String},
      results[2] as Map<String, Absence>,
    );
  }

  bool _isLater(SessionOverview s, RosterEntry e) =>
      _later[s.sessionId]?.contains(e.swimmerId) ?? false;

  void _keep(
    SessionOverview s,
    (List<RosterEntry>, Set<String>, Map<String, Absence>) fetched,
  ) {
    final (roster, later, absences) = fetched;
    _rosters[s.sessionId] = roster;
    _later[s.sessionId] = later;
    for (final e in roster) {
      final key = _key(s.sessionId, e.swimmerId);
      final absence = absences[e.swimmerId];
      if (absence != null) _absences[key] = absence;
      _marks[key] = _Mark(
        e.status ?? (later.contains(e.swimmerId) ? notMarked : 'absent'),
        e.excuseReason,
        e.note,
      );
    }
  }

  /// The mark of a "Joined later" swimmer nobody has marked yet. It is not
  /// saved.
  static const notMarked = 'none';

  /// That day's training plan by group id, for coaches.
  Map<String, PlanDay> _plan = const {};

  /// That day's sessions of every group, only read when there is a plan.
  List<SessionOverview> _sameDay = const [];

  Future<void> _loadPlan() async {
    final day = dateOnly(_first.date);
    _plan = await loadPlanOfDay(widget.club.clubId, day);
    _sameDay = const [];
    if (_plan.isEmpty) return;
    try {
      _sameDay = await loadOverview(widget.club.clubId, day, day);
    } on Exception {
      // The plan shows without it; nothing is asked after saving.
    }
  }

  /// The groups on this page to ask about after saving: taken for the first
  /// time, at the group's last training of the day, with metres planned and
  /// none written down yet.
  Future<List<({String groupId, String groupName, PlanDay plan})>>
  _toAsk() async {
    final last = lastSessionsOfDay(_sameDay);
    final groups = [
      for (final s in _sessions)
        if (!s.isMarked && last.contains(s.sessionId))
          if (_plan[s.groupId] case final plan?
              when plan.from != null && !plan.optional)
            (groupId: s.groupId, groupName: s.groupName, plan: plan),
    ];
    if (groups.isEmpty) return groups;
    try {
      final day = dateOnly(_first.date);
      final done = {
        for (final s in await loadSwum(widget.club.clubId, day, day)) s.groupId,
      };
      return [
        for (final g in groups)
          if (!done.contains(g.groupId)) g,
      ];
    } on Exception {
      return const []; // it can still be written on the Training plan page
    }
  }

  Future<void> _loadAll() async {
    await OpenClub.ready();
    final plan = _loadPlan();
    final nicknames = loadNicknames(widget.club.clubId);
    final breaks = loadBreaks(widget.club.clubId);
    final lists = await Future.wait(_sessions.map(_fetch));
    _nicknames = await nicknames;
    _inactive = (await breaks)?.inactiveIds ?? {};
    await plan;
    _rosters.clear();
    _later.clear();
    _absences.clear();
    _marks.clear();
    for (var i = 0; i < _sessions.length; i++) {
      _keep(_sessions[i], lists[i]);
    }
    _changed = false;
  }

  void _reload() => setState(() => _loading = _loadAll());

  /// Every swimmer on the page with their session, "Last, First" A-Z.
  List<(SessionOverview, RosterEntry)> get _rows {
    final rows = [
      for (final s in _sessions)
        for (final e in _rosters[s.sessionId] ?? const <RosterEntry>[]) (s, e),
    ];
    rows.sort((a, b) {
      final byName = compareNames(
        a.$2.firstName,
        a.$2.lastName,
        b.$2.firstName,
        b.$2.lastName,
      );
      return byName != 0
          ? byName
          : _sessions.indexOf(a.$1).compareTo(_sessions.indexOf(b.$1));
    });
    return rows;
  }

  _Mark _markOf(SessionOverview s, RosterEntry e) =>
      _marks[_key(s.sessionId, e.swimmerId)]!;

  // All sessions on the page are on the same day, so one check covers all.
  bool get _canEdit =>
      widget.club.isCoach &&
      _sessions.every((s) => !s.cancelled) &&
      canMarkAttendance(_first.date, isHeadCoach: widget.club.isHeadCoach);

  // Swimmers away at a meet keep their Competition mark, those who said
  // they can't make it stay as they are, and "Joined later" swimmers stay Not
  // marked (they may not have been there yet). Inactive swimmers are only
  // marked one by one, because that makes them active again.
  void _allPresent() => setState(() {
    for (final MapEntry(:key, value: m) in _marks.entries) {
      if (m.status == 'competition' || m.status == notMarked) continue;
      if (_absences.containsKey(key)) continue;
      if (_inactive.contains(key.split('|').last)) continue;
      m.status = 'present';
      m.reason = null;
    }
    _changed = true;
  });

  Future<void> _editNote(_Mark m, RosterEntry e) async {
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
            hintText: 'e.g. 5pm arrive, left early for a test',
            helperText: 'The swimmer\'s parents can see this note.',
            helperMaxLines: 2,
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

  /// Saves each group's marks to that group's own session, one after the
  /// other.
  Future<void> _save() async {
    final missing = [
      for (final (s, e) in _rows)
        if (_markOf(s, e).status == 'excused' && _markOf(s, e).reason == null)
          e.firstName,
    ];
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Pick a reason for ${missing.join(', ')}.')),
      );
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () async {
        for (final s in _sessions) {
          final roster = _rosters[s.sessionId] ?? const <RosterEntry>[];
          if (roster.isEmpty) continue;
          await db.rpc(
            'save_attendance',
            params: {
              'p_session_id': s.sessionId,
              'p_marks': [
                for (final e in roster)
                  if (_markOf(s, e).status != notMarked)
                    {
                      'swimmer_id': e.swimmerId,
                      'status': _markOf(s, e).status,
                      'excuse_reason': _markOf(s, e).reason,
                      'note': _markOf(s, e).note,
                    },
              ],
            },
          );
        }
      },
      done: _combined
          ? 'Attendance saved for ${_sessions.length} groups.'
          : 'Attendance saved.',
    );
    final ask = ok ? await _toAsk() : const [];
    if (!mounted) return;
    if (ask.isNotEmpty) await askWhatTheySwam(context, [...ask]);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) navigator.pop(true);
  }

  /// What the plan says for each group on the page.
  List<Widget> _planBoxes() => [
    for (final (i, s) in _sessions.indexed)
      if (_plan[s.groupId] case final plan?
          when !s.cancelled &&
              _sessions.indexWhere((o) => o.groupId == s.groupId) == i)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: _combined
              ? Text(
                  '${s.groupName}: ${plan.title}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                )
              : PlanBox(
                  plan: plan,
                  note:
                      _sameDay
                              .where(
                                (o) => o.groupId == s.groupId && !o.cancelled,
                              )
                              .length >
                          1
                      ? 'All of the day\'s training together'
                      : null,
                ),
        ),
  ];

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
        params: {'p_session_id': _first.sessionId},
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
  /// With several groups on the page, the page goes back to just that one.
  Future<void> _switchGroup() async {
    final today = dateOnly();
    final day = dateOnly(_first.date);
    final weekAgo = today.subtract(const Duration(days: 7));
    final picked = await showModalBottomSheet<SessionOverview>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _SwitchGroupSheet(
        current: _first,
        sessions: loadOverview(
          widget.club.clubId,
          day.isBefore(weekAgo) ? day : weekAgo,
          day.isAfter(today) ? day : today,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (!_combined && picked.sessionId == _first.sessionId) return;
    if (!await _confirmLeave() || !mounted) return;
    setState(() {
      _sessions = [picked];
      _changed = false;
      _searchBox.clear();
      _search = '';
      _loading = _loadAll();
    });
  }

  /// Adds one or more other groups' sessions from the same day, so their
  /// swimmers show on this page too. Marks already picked are kept.
  Future<void> _addGroups() async {
    final day = dateOnly(_first.date);
    final picked = await showModalBottomSheet<List<SessionOverview>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _AddGroupSheet(
        onPage: _sessions,
        sessions: loadOverview(widget.club.clubId, day, day),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    await runAction(context, () async {
      final lists = await Future.wait(picked.map(_fetch));
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < picked.length; i++) {
          _sessions = [..._sessions, picked[i]];
          _keep(picked[i], lists[i]);
        }
      });
    });
  }

  /// Takes a group off the page. Its unsaved marks are dropped.
  Future<void> _removeGroup(SessionOverview s) async {
    if (_sessions.length < 2) return;
    final roster = _rosters[s.sessionId] ?? const <RosterEntry>[];
    if (_changed && _canEdit && roster.isNotEmpty) {
      final yes = await confirm(
        context,
        title: 'Remove ${s.groupName}?',
        message:
            'Marks you picked for ${s.groupName} on this page are not '
            'saved. Save first if you want to keep them.',
        yes: 'Remove',
      );
      if (!yes || !mounted) return;
    }
    setState(() {
      _sessions = [
        for (final o in _sessions)
          if (o.sessionId != s.sessionId) o,
      ];
      _rosters.remove(s.sessionId);
      _later.remove(s.sessionId);
      _marks.removeWhere((k, _) => k.startsWith('${s.sessionId}|'));
      _absences.removeWhere((k, _) => k.startsWith('${s.sessionId}|'));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _first;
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
      child: FutureBuilder<void>(
        future: _loading,
        builder: (context, snapshot) {
          final loaded =
              snapshot.connectionState == ConnectionState.done &&
              !snapshot.hasError;
          final rows = loaded ? _rows : null;
          return Scaffold(
            appBar: AppBar(
              titleSpacing: 0,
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
                            _combined
                                ? '${_sessions.length} groups  ·  '
                                      '${formatDayShort(s.date)}'
                                : '${s.groupName}  ·  '
                                      '${formatDayShort(s.date)}',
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
                if (_canEdit && !_combined && s.isMarked)
                  PopupMenuButton<String>(
                    tooltip: 'More for this attendance',
                    onSelected: (_) => _clear(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'clear',
                        child: Text('Clear attendance'),
                      ),
                    ],
                  ),
                const TopBarEnd(),
              ],
            ),
            bottomNavigationBar: rows == null || rows.isEmpty || !_canEdit
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.check),
                        label: Text(_saving ? 'Saving...' : 'Save'),
                      ),
                    ),
                  ),
            body: PageWidth(
              child: rows == null
                  ? LoadState(error: snapshot.error, onRetry: _reload)
                  : _body(rows),
            ),
          );
        },
      ),
    );
  }

  /// One chip per group on the page (tap X to take it off), plus
  /// "Add group" to bring in another group's session from the same day.
  Widget _groupChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final s in _sessions)
            InputChip(
              label: Text(
                '${sessionTag(s, _sessions)}  ·  ${timeRange(s.start, s.end)}',
              ),
              onDeleted: _combined ? () => _removeGroup(s) : null,
              deleteButtonTooltipMessage: 'Remove from this page',
            ),
          if (widget.club.isCoach && !_first.cancelled)
            ActionChip(
              avatar: const Icon(Icons.group_add, size: 18),
              label: const Text('Add group'),
              tooltip: 'Take attendance for another group on this page',
              onPressed: _addGroups,
            ),
        ],
      ),
    );
  }

  Widget _body(List<(SessionOverview, RosterEntry)> rows) {
    final s = _first;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final summary = AttendanceSummary([
      for (final r in rows)
        if (_markOf(r.$1, r.$2).status != notMarked) _markOf(r.$1, r.$2).status,
    ]);
    final anyLater = rows.any((r) => _isLater(r.$1, r.$2));
    final shown = [
      for (final r in rows)
        if (nameMatchesSearch(
          _search,
          r.$2.firstName,
          r.$2.lastName,
          _nicknames[r.$2.swimmerId],
        ))
          r,
    ];
    RosterEntry? last;
    for (final (_, e) in rows) {
      if (e.markedAt != null &&
          (last == null || e.markedAt!.isAfter(last.markedAt!))) {
        last = e;
      }
    }
    final cancelled = _sessions.where((o) => o.cancelled).toList();
    final notice = cancelled.isNotEmpty
        ? (_combined
              ? '${cancelled.map((o) => o.groupName).join(', ')} was '
                    'cancelled, so it has no attendance. Remove it to mark '
                    'the others.'
              : 'This session was cancelled, so it has no attendance.')
        : !widget.club.isCoach
        ? 'Read only.'
        : s.date.isAfter(dateOnly())
        ? 'This session hasn\'t happened yet. Take attendance on the day.'
        : !_canEdit
        ? 'This session was more than ${AttendanceRules.shown.editDays} days '
              'ago. Only the head coach can change it now.'
        : null;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (!_combined)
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
        ..._planBoxes(),
        _groupChips(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            '${rows.length} swimmers   '
            '${[for (final st in attendanceStatuses)
              if (summary.count(st) > 0) '${attendanceLetter(st)} ${summary.count(st)}'].join('  ')}',
          ),
        ),
        if (_combined)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Each swimmer\'s mark is saved to their own group\'s session '
              '(shown under their name).',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
        if (_sessions.any((o) => o.isMarked == false) &&
            _canEdit &&
            rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Not taken yet. Everyone starts as Absent: pick a mark for '
              'each swimmer who came (or tap All present), then Save.'
              '${_marks.values.any((m) => m.status == 'competition') ? ' Swimmers going to a meet are already marked Competition.' : ''}'
              '${_absences.isNotEmpty ? ' Some families said their swimmer can\'t make it: you decide if it\'s Excused or Absent.' : ''}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (anyLater && _canEdit)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Swimmers marked "Joined later" were added after this day. '
              'They start as Not marked and are only saved if you pick a '
              'mark for them.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (_canEdit && rows.any((r) => _inactive.contains(r.$2.swimmerId)))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Inactive swimmers are active again once you mark that they '
              'came. "All present" leaves them out.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(notice, style: TextStyle(color: scheme.error)),
          ),
        if (rows.isNotEmpty)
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
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _combined
                  ? 'No swimmers were in these groups on this day.'
                  : 'No swimmers were in this group on this day.',
            ),
          ),
        if (shown.isEmpty && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No swimmers match "$_search".'),
          ),
        for (final (session, e) in shown) _swimmerRow(session, e),
      ],
    );
  }

  /// The dropdown choices: each mark, with Excused split by reason so one
  /// tap sets both. Values look like "late" or "excused:medical". Marks and
  /// reasons the club turned off are left out, but for the one that is
  /// [picked] already.
  static List<String> _choices(String? picked) => [
    for (final st in attendanceStatuses)
      if (st == 'excused') ...[
        for (final r in excuseReasons) 'excused:$r',
        if (picked != null &&
            picked.startsWith('excused:') &&
            !excuseReasons.contains(picked.substring(8)))
          picked,
      ] else if (!AttendanceRules.shown.marksOff.contains(st) || st == picked)
        st,
  ];

  static String _choiceLabel(String choice) => choice.startsWith('excused:')
      ? 'Excused (${excuseLabel(choice.substring(8))})'
      : attendanceLabel(choice);

  Color _choiceColour(String status, ColorScheme scheme) => switch (status) {
    'present' ||
    'competition' => BrandPalette.forBrightness(scheme.brightness).success,
    'absent' => scheme.error,
    'excused' => BrandPalette.forBrightness(scheme.brightness).secondaryText,
    _ => BrandPalette.forBrightness(scheme.brightness).warning,
  };

  /// One line per swimmer: name, note button and a dropdown with the mark.
  Widget _swimmerRow(SessionOverview session, RosterEntry e) {
    final m = _markOf(session, e);
    final absence = _absences[_key(session.sessionId, e.swimmerId)];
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      withNickname(e.listName, _nicknames[e.swimmerId]),
                      style: Theme.of(context).textTheme.titleSmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_combined ||
                        _isLater(session, e) ||
                        _inactive.contains(e.swimmerId))
                      Text(
                        [
                          if (_combined) sessionTag(session, _sessions),
                          if (_isLater(session, e)) 'Joined later',
                          if (_inactive.contains(e.swimmerId)) 'Inactive',
                        ].join('  ·  '),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (absence != null)
                      Text(
                        absenceText(absence),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.primary),
                      ),
                  ],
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
                  onPressed: edit ? () => _editNote(m, e) : null,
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
                  if (_isLater(session, e) && e.status == null)
                    DropdownMenuItem(
                      value: notMarked,
                      child: Text(
                        'Not marked',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  for (final c in _choices(value))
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

/// The list behind "Add group": other groups' sessions on the same day.
/// Tick one or more and tap Add to put their swimmers on the page.
class _AddGroupSheet extends StatefulWidget {
  const _AddGroupSheet({required this.onPage, required this.sessions});
  final List<SessionOverview> onPage;
  final Future<List<SessionOverview>> sessions;

  @override
  State<_AddGroupSheet> createState() => _AddGroupSheetState();
}

class _AddGroupSheetState extends State<_AddGroupSheet> {
  final List<SessionOverview> _picked = [];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final day = widget.onPage.first.date;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: FutureBuilder<List<SessionOverview>>(
          future: widget.sessions,
          builder: (context, snapshot) {
            final all = snapshot.data;
            if (all == null) {
              return SizedBox(
                height: 160,
                child: LoadState(error: snapshot.error),
              );
            }
            final choices = addGroupChoices(all, widget.onPage);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text('Add group', style: text.titleMedium),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          'Sessions on ${formatDayShort(day)}. Their '
                          'swimmers join this page, and each mark is saved '
                          'to the swimmer\'s own group session.',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (choices.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'No other group has a session on this day.',
                          ),
                        ),
                      for (final (group, list) in choices) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Text(group, style: text.titleSmall),
                        ),
                        for (final s in list)
                          CheckboxListTile(
                            value: _picked.contains(s),
                            onChanged: (on) => setState(() {
                              on == true ? _picked.add(s) : _picked.remove(s);
                            }),
                            title: Text(timeRange(s.start, s.end)),
                            subtitle: Text(
                              [
                                '${s.swimmers} swimmers',
                                if (s.isMarked) 'taken',
                                if (s.label != null) s.label!,
                              ].join('  ·  '),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: FilledButton.icon(
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.pop(context, _picked),
                    icon: const Icon(Icons.group_add),
                    label: Text(
                      _picked.length < 2
                          ? 'Add group'
                          : 'Add ${_picked.length} groups',
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
