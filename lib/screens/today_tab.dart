import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../settings/app_settings.dart';
import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../training_plan.dart';
import '../widgets/attendance_dashboard.dart'
    show MonthRates, loadMonthRates, rateChange;
import '../widgets/brand_parts.dart';
import '../widgets/dues_summary_card.dart' show DuesSummary, loadDuesSummary;
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart' show EqualHeights, sideBySideWidth;
import '../widgets/training_plan_parts.dart';
import 'attendance_screen.dart';
import 'dashboard_pages.dart';
import 'training_plan_screen.dart';

/// Loads the club's sessions between two dates with their attendance.
Future<List<SessionOverview>> loadOverview(
  String clubId,
  DateTime from,
  DateTime to,
) async {
  final rows = await db.rpc(
    'club_attendance_overview',
    params: {'p_club_id': clubId, 'p_from': dbDate(from), 'p_to': dbDate(to)},
  );
  return [for (final r in rows as List) SessionOverview.fromRow(r)];
}

/// Opens the attendance screen. Returns true if something was saved.
Future<bool> openAttendance(
  BuildContext context,
  Membership club,
  SessionOverview session,
) async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => AttendanceScreen(club: club, session: session),
    ),
  );
  return saved == true;
}

/// Asks which past day, then opens every group's sessions on that day to
/// take or check attendance. Used by the coach's side menu.
Future<void> attendanceForAnotherDay(
  BuildContext context,
  Membership club,
) async {
  final today = dateOnly();
  final day = await showDatePicker(
    context: context,
    initialDate: today.subtract(const Duration(days: 1)),
    firstDate: DateTime(today.year - 1, 1, 1),
    lastDate: today,
    helpText: 'Attendance for which day?',
  );
  if (day == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => DayAttendanceScreen(club: club, day: day),
    ),
  );
}

/// Whether [s] has begun by [now].
bool _started(SessionOverview s, DateTime now) {
  final day = dateOnly(s.date);
  final today = dateOnly(now);
  return day.isBefore(today) ||
      (day == today && s.start <= now.hour * 60 + now.minute);
}

/// Whether [s] is on at [now] and nobody has taken its attendance yet.
bool trainingNow(SessionOverview s, DateTime now) =>
    toTakeToday(s, now) &&
    _started(s, now) &&
    now.hour * 60 + now.minute < s.end;

/// Whether [s] is today and still needs its attendance taken, also when it
/// hasn't started yet. Cancelled sessions and groups without swimmers have
/// nothing to take.
bool toTakeToday(SessionOverview s, DateTime now) =>
    !s.cancelled &&
    !s.isMarked &&
    s.swimmers > 0 &&
    dateOnly(s.date) == dateOnly(now);

/// Whether a session was called off for a break, by what the coach wrote.
bool isBreakReason(String? note) =>
    note != null &&
    RegExp(
      r'\b(break|holidays?|vacation)\b',
      caseSensitive: false,
    ).hasMatch(note);

/// What the group does today, by the training plan: "Technique, 3,700 m"
/// and the goal under it.
class _PlanLines extends StatelessWidget {
  const _PlanLines({required this.plan, this.goalStyle});
  final PlanDay plan;
  final TextStyle? goalStyle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${plan.title}${plan.metres != null && plan.optional ? ', optional' : ''}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      if (plan.goal.isNotEmpty) Text(plan.goal, style: goalStyle),
    ],
  );
}

/// One session as a list row, with its attendance status under the time, so
/// that every row lines up whatever the length of the names.
class SessionAttendanceTile extends StatelessWidget {
  const SessionAttendanceTile({
    super.key,
    required this.session,
    required this.onTap,
    this.showDate = false,
    this.showToTake = true,
    this.plan,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });
  final SessionOverview session;
  final VoidCallback onTap;
  final bool showDate;

  /// Whether to say "Not taken" or when it starts. The Today card says how
  /// many are not taken once, at the top, when it is the same for all.
  final bool showToTake;

  /// The group's training plan for the day, when the coach wants to see it.
  final PlanDay? plan;

  /// Zero inside a card, which has its own space at the sides.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    IconData? icon;
    var colour = c.secondaryText;
    final String? status;
    if (s.cancelled) {
      status = s.note == null ? 'Cancelled' : 'Cancelled: ${s.note}';
      colour = c.danger;
    } else if (s.isMarked) {
      status = 'Taken, ${s.marked} marked';
      icon = Icons.check_circle;
      colour = c.success;
    } else if (s.swimmers == 0) {
      status = 'No swimmers';
    } else if (!showToTake) {
      status = null;
    } else if (_started(s, now)) {
      status = 'Not taken';
      colour = c.danger;
    } else if (dateOnly(s.date) == dateOnly(now)) {
      status = 'Starts ${formatTime(s.start)}';
    } else {
      // The date already says it is still to come.
      status = showDate ? null : 'Upcoming';
    }
    return InkWell(
      onTap: s.cancelled ? null : onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: padding.add(const EdgeInsets.symmetric(vertical: 8)),
          child: Row(
            children: [
              LevelBadge(
                level: s.groupLevel,
                colour: s.groupColour,
                radius: 16,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.groupName,
                      style: text.titleMedium?.copyWith(
                        height: 1.3,
                        decoration: s.cancelled
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    Text(
                      [
                        if (showDate) formatDayShort(s.date),
                        timeRange(s.start, s.end),
                        if (s.label != null) s.label!,
                      ].join(', '),
                      style: quietText(context).copyWith(height: 1.35),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 18, color: colour),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              status,
                              style: text.bodyMedium?.copyWith(
                                color: colour,
                                fontWeight: colour == c.secondaryText
                                    ? null
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (plan != null) ...[
                      const SizedBox(height: 6),
                      _PlanLines(plan: plan!, goalStyle: quietText(context)),
                    ],
                  ],
                ),
              ),
              if (!s.cancelled) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 22, color: c.secondaryText),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The training that is on right now, with a big button to take its
/// attendance.
class _TrainingNow extends StatelessWidget {
  const _TrainingNow({required this.session, required this.onOpen, this.plan});
  final SessionOverview session;
  final PlanDay? plan;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final n = s.swimmers;
    return HeroCard(
      title: 'Training now',
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            LevelBadge(level: s.groupLevel, colour: s.groupColour),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.groupName,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(color: BrandColors.white),
                  ),
                  Text(
                    [
                      timeRange(s.start, s.end),
                      if (s.label != null) s.label!,
                      '$n ${n == 1 ? 'swimmer' : 'swimmers'}',
                    ].join(', '),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (plan != null) ...[
          const SizedBox(height: 10),
          _PlanLines(plan: plan!),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) => Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: box.maxWidth > 480 ? 320 : box.maxWidth,
              child: HeroButton(
                icon: Icons.how_to_reg,
                label: 'Take attendance',
                onPressed: onOpen,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One group in the Attendance reminder: a closed dropdown showing the
/// group and how many sessions are not taken. Tap it to see the sessions.
class ReminderGroupTile extends StatelessWidget {
  const ReminderGroupTile({
    super.key,
    required this.group,
    required this.sessions,
    required this.onOpen,
  });
  final String group;
  final List<SessionOverview> sessions;
  final void Function(SessionOverview) onOpen;

  @override
  Widget build(BuildContext context) {
    final first = sessions.first;
    final text = Theme.of(context).textTheme;
    final n = sessions.length;
    // Sessions come newest first, so the last one is the oldest.
    final oldest = sessions.last;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: LevelBadge(
        level: first.groupLevel,
        colour: first.groupColour,
        radius: 16,
      ),
      title: Text(group, style: text.titleMedium),
      subtitle: Text(
        '$n ${n == 1 ? 'session' : 'sessions'}'
        '${n > 1 ? ', oldest ${formatDayShort(oldest.date)}' : ''}',
        style: quietText(context),
      ),
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.only(left: 16),
      children: [
        for (final s in sessions)
          SessionAttendanceTile(
            session: s,
            showDate: true,
            padding: EdgeInsets.zero,
            onTap: () => onOpen(s),
          ),
      ],
    );
  }
}

/// Sessions of the last 7 days that nobody took attendance for, by group.
/// Today's are left out: they are in the Today card.
List<(String, List<SessionOverview>)> missedSessions(
  Iterable<SessionOverview> sessions,
) {
  final today = dateOnly();
  return needsAttendanceByGroup(
    sessions.where((s) => dateOnly(s.date).isBefore(today)),
  );
}

/// The coach's home tab (Team Dashboard), kept short on purpose: today's
/// training with any sessions missed before, and one row each for
/// Attendance, Payments, and Records and rankings (dashboard_pages.dart).
/// More tools are in the side menu (coach_menu.dart).
///
/// Laptops and tablets have room for more: the two main numbers with their
/// bars, the next training, and a link to each of the records. Tablets held
/// upright have it under each other, wider screens in two columns.
class TodayTab extends StatefulWidget {
  const TodayTab({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.top,
  });
  final Membership club;

  /// Shown above everything else (the tutorial's "New here?").
  final Widget? top;

  /// Goes up by one when the side menu changed attendance, so the
  /// dashboard loads again.
  final int refreshCount;

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
  late Future<List<SessionOverview>> _sessions = _load();
  late Future<MonthRates> _rate;
  late Future<DuesSummary?> _dues;

  @override
  void initState() {
    super.initState();
    _loadNumbers();
  }

  /// The numbers in the rows. They start loading together with today's
  /// training; the row still works when its number can't be read.
  void _loadNumbers() {
    _rate = loadMonthRates(widget.club.clubId)..ignore();
    _dues = loadDuesSummary(widget.club.clubId);
  }

  /// Today's sessions that are off because of a break or rest day. They are
  /// left out of the Today card; one cancelled by itself still shows there.
  Set<String> _onBreak = const {};

  /// When the training plan starts and ends. Null when it can't be read.
  PlanSpan? _plan;

  /// Today's plan by group id.
  Map<String, PlanDay> _planToday = const {};

  Future<List<SessionOverview>> _load() async {
    final today = dateOnly();
    final onBreak = _loadOnBreak(today);
    final plan = loadPlanSpan(widget.club.clubId);
    final planToday = loadPlanOfDay(widget.club.clubId, today);
    final sessions = await loadOverview(
      widget.club.clubId,
      today.subtract(const Duration(days: 7)),
      // Two weeks ahead, for the next training sessions.
      today.add(const Duration(days: 14)),
    );
    _onBreak = await onBreak;
    _plan = await plan;
    _planToday = await planToday;
    return sessions;
  }

  Future<Set<String>> _loadOnBreak(DateTime day) async {
    try {
      final rows = await db
          .from('sessions')
          .select('id')
          .eq('club_id', widget.club.clubId)
          .eq('session_date', dbDate(day))
          .not('rest_day_id', 'is', null);
      return {for (final r in rows) r['id'] as String};
    } on Exception {
      return const {}; // they show as cancelled
    }
  }

  void _refresh() => setState(() {
    _sessions = _load();
    _loadNumbers();
  });

  @override
  void didUpdateWidget(TodayTab old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _refresh();
  }

  Future<void> _open(SessionOverview s) async {
    if (await openAttendance(context, widget.club, s) && mounted) _refresh();
  }

  /// Opens one of the pages. The numbers here may have changed there.
  Future<void> _openPage(Widget page) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SessionOverview>>(
      future: _sessions,
      builder: (context, snapshot) {
        final sessions = snapshot.data;
        if (sessions == null) {
          return LoadState(error: snapshot.error, onRetry: _refresh);
        }
        final width = MediaQuery.sizeOf(context).width;
        // A little more space around the cards on computers.
        final side = width >= sideBySideWidth
            ? BrandSpacing.xl
            : BrandSpacing.lg;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(side, side, side, 24),
            children: [
              ?widget.top,
              FutureBuilder<MonthRates>(
                future: _rate,
                builder: (context, rate) => FutureBuilder<DuesSummary?>(
                  future: _dues,
                  builder: (context, dues) => width < sideBySideWidth
                      ? _column([
                          _todayCard(context, sessions),
                          _rowsCard(context, rate, dues.data),
                        ])
                      : width < _twoColumns
                      ? _upright(context, sessions, rate, dues.data)
                      : _sideways(context, sessions, rate, dues.data),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Screens at least this wide get two columns: laptops, and tablets held
  /// sideways.
  static const _twoColumns = 1000.0;

  static Widget _column(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, card) in cards.indexed) ...[
        if (i > 0) const SizedBox(height: 16),
        card,
      ],
    ],
  );

  Widget _sideways(
    BuildContext context,
    List<SessionOverview> sessions,
    AsyncSnapshot<MonthRates> rate,
    DuesSummary? dues,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 4,
        child: _column([
          _todayCard(context, sessions),
          _upcomingCard(sessions),
        ]),
      ),
      const SizedBox(width: 20),
      Expanded(
        flex: 3,
        child: _column([
          _attendanceCard(context, rate),
          if (dues != null) _paymentsCard(context, dues),
          _rows([..._recordRows(), ?_planRow()]),
        ]),
      ),
    ],
  );

  Widget _upright(
    BuildContext context,
    List<SessionOverview> sessions,
    AsyncSnapshot<MonthRates> rate,
    DuesSummary? dues,
  ) => _column([
    _todayCard(context, sessions),
    EqualHeights(
      gap: 16,
      children: [
        _attendanceCard(context, rate),
        if (dues != null) _paymentsCard(context, dues),
      ],
    ),
    EqualHeights(
      gap: 16,
      children: [
        for (final row in _recordRows()) _rows([row]),
      ],
    ),
    if (_planRow() case final row?) _rows([row]),
    _upcomingCard(sessions),
  ]);

  /// Only when there is a plan that isn't over: the switch on the Today
  /// card that shows it under each group.
  bool get _hasPlan {
    final last = _plan?.last;
    return last != null && !dateOnly().isAfter(last);
  }

  Widget _todayCard(BuildContext context, List<SessionOverview> sessions) =>
      ValueListenableBuilder<bool>(
        valueListenable: AppSettings.planOnToday,
        builder: (context, on, _) => _today(context, sessions, _hasPlan && on),
      );

  Widget _today(
    BuildContext context,
    List<SessionOverview> sessions,
    bool showPlan,
  ) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = dateOnly(now);
    final todays = [
      for (final s in sessions)
        if (dateOnly(s.date) == today &&
            !(s.cancelled &&
                (_onBreak.contains(s.sessionId) || isBreakReason(s.note))))
          s,
    ];
    final onNow = [
      for (final s in todays)
        if (trainingNow(s, now)) s,
    ];
    final others = [
      for (final s in todays)
        if (!onNow.contains(s)) s,
    ];
    final late = todays
        .where((s) => toTakeToday(s, now) && _started(s, now))
        .length;
    // When all of them are not taken, saying it once is enough.
    final mixed = late > 0 && late < todays.length;
    final lastOnes = showPlan ? lastSessionsOfDay(todays) : const <String>{};
    PlanDay? planOf(SessionOverview s) =>
        lastOnes.contains(s.sessionId) ? _planToday[s.groupId] : null;
    final missed = missedSessions(sessions)
        .fold(0, (n, group) => n + group.$2.length);
    return TitledCard(
      title: 'Today',
      keepRight: _hasPlan,
      action: Wrap(
        spacing: 12,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text.rich(
            TextSpan(
              text:
                  '${weekdayNames[today.weekday - 1].substring(0, 3)} '
                  '${formatDayShort(today).substring(4)}',
              style: quietText(context),
              children: [
                if (late > 0)
                  TextSpan(
                    text: '   $late not taken',
                    style: text.bodyMedium?.copyWith(
                      color: c.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          if (_hasPlan) _PlanSwitch(on: showPlan),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (todays.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No scheduled training today. Even the stopwatch gets a day '
                'off, Coach.',
              ),
            ),
          if (showPlan &&
              todays.isNotEmpty &&
              !todays.any((s) => planOf(s) != null))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                dateOnly().isBefore(_plan!.first!)
                    ? 'The plan starts ${formatDayShort(_plan!.first!)}.'
                    : 'Nothing in the plan today.',
                style: quietText(context),
              ),
            ),
          for (final s in onNow)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _TrainingNow(
                session: s,
                plan: planOf(s),
                onOpen: () => _open(s),
              ),
            ),
          LinedRows(
            rows: [
              for (final s in others)
                SessionAttendanceTile(
                  session: s,
                  showToTake: mixed && _started(s, now),
                  plan: planOf(s),
                  padding: EdgeInsets.zero,
                  onTap: () => _open(s),
                ),
              if (missed > 0)
                DashboardRow(
                  icon: Icon(Icons.error_outline, size: 32, color: c.danger),
                  title: 'Earlier days',
                  hint: Text(
                    '$missed ${missed == 1 ? 'session' : 'sessions'} not '
                    'taken in the last 7 days',
                    style: TextStyle(
                      color: c.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () =>
                      _openPage(MissedAttendancePage(club: widget.club)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// The next two sessions after today.
  Widget _upcomingCard(List<SessionOverview> sessions) {
    final coming = upcomingSessions(sessions);
    return TitledCard(
      title: 'Upcoming training',
      child: coming.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No training in the next two weeks.'),
            )
          : LinedRows(
              rows: [
                for (final s in coming)
                  SessionAttendanceTile(
                    session: s,
                    showDate: true,
                    padding: EdgeInsets.zero,
                    onTap: () => _open(s),
                  ),
              ],
            ),
    );
  }

  void _openAttendancePage() => _openPage(AttendancePage(club: widget.club));
  void _openPayments() => _openPage(PaymentsPage(club: widget.club));

  static String get _month => monthLabel(dateOnly()).split(' ').first;

  /// What to say in place of the attendance rate.
  static String _noRate(AsyncSnapshot<MonthRates> rate) =>
      rate.hasData ? 'Nothing marked in $_month yet' : 'See who is training';

  static TextStyle _strong(Color colour) =>
      TextStyle(color: colour, fontWeight: FontWeight.w600);

  Color _rateColour(BuildContext context, int rate) {
    final c = BrandPalette.of(context);
    return rate < lowAttendancePercent ? c.dangerText : c.success;
  }

  Widget _attendanceCard(BuildContext context, AsyncSnapshot<MonthRates> rate) {
    final now = rate.data?.now;
    final before = monthLabel(dashboardMonth(1).$1).split(' ').first;
    return _NumberCard(
      title: 'Attendance',
      onTap: _openAttendancePage,
      number: now == null ? null : '$now%',
      colour: now == null ? null : _rateColour(context, now),
      words: now == null ? _noRate(rate) : 'in $_month, whole club',
      bar: now == null
          ? null
          : GoalBar(
              percent: now,
              goal: lowAttendancePercent,
              belowColour: BrandPalette.of(context).dangerText,
            ),
      hint: rateChange(now, rate.data?.before, before),
    );
  }

  Widget _paymentsCard(BuildContext context, DuesSummary d) {
    final c = BrandPalette.of(context);
    final late = d.daysLate;
    String days(int n) => '$n ${n == 1 ? 'day' : 'days'}';
    final started = d.started && d.owing > 0;
    return _NumberCard(
      title: 'Payments',
      onTap: _openPayments,
      number: started ? '${d.paid}' : null,
      words: started
          ? 'of ${d.owing} paid for ${monthLabel(d.month).split(' ').first}'
          : d.started
          ? 'Nobody has to pay this month'
          : 'Not started yet this month',
      bar: started
          ? Padding(
              // As tall as the attendance bar with its goal line.
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: (d.paid / d.owing).clamp(0, 1).toDouble(),
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(5),
                  backgroundColor: c.border,
                ),
              ),
            )
          : null,
      hint: !started
          ? null
          : d.unpaid <= 0
          ? 'Everyone has paid'
          : late > 0
          ? '${d.unpaid} not paid, ${days(late)} overdue'
          : '${d.unpaid} not paid yet, due '
                '${late == 0 ? 'today' : 'in ${days(-late)}'}',
      hintColour: started && d.unpaid > 0 && late > 0 ? c.dangerText : null,
    );
  }

  /// The records, each opening on its own card.
  List<Widget> _recordRows() => [
    for (final (i, (title, hint)) in const [
      ('Hall of Fame', 'Fastest ever'),
      ('Team Rankings', 'Fastest now'),
      ('Leaderboards', 'Attendance, most improved'),
    ].indexed)
      DashboardRow(
        title: title,
        hint: Text(hint),
        onTap: () => _openPage(RecordsPage(club: widget.club, start: i)),
      ),
  ];

  /// Opens the training plan. Left out where there is nothing to open: no
  /// plan, for someone who can't add one.
  Widget? _planRow() {
    final plan = _plan;
    if (plan == null) return null; // can't be read
    if (plan.last == null && !widget.club.isCoach) return null;
    return DashboardRow(
      title: 'Training plan',
      hint: Text(
        plan.last != null
            ? planProgress(plan.first!, plan.last!)
            : widget.club.isHeadCoach
            ? 'Upload your plan'
            : 'No plan yet',
      ),
      onTap: () => _openPage(TrainingPlanScreen(club: widget.club)),
    );
  }

  Widget _rows(List<Widget> rows) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: LinedRows(rows: rows),
    ),
  );

  /// Phones: Attendance, Payments (for coaches who may see them), and
  /// Records and rankings, each with its main number.
  Widget _rowsCard(
    BuildContext context,
    AsyncSnapshot<MonthRates> rate,
    DuesSummary? d,
  ) {
    final now = rate.data?.now;
    return _rows([
      DashboardRow(
        title: 'Attendance',
        hint: now == null
            ? Text(_noRate(rate))
            : Text.rich(
                TextSpan(
                  text: '$now%',
                  style: _strong(_rateColour(context, now)),
                  children: [
                    TextSpan(text: ' in $_month', style: quietText(context)),
                  ],
                ),
              ),
        onTap: _openAttendancePage,
      ),
      if (d != null)
        DashboardRow(
          title: 'Payments',
          hint: Text.rich(
            TextSpan(
              text: d.started
                  ? d.unpaid <= 0
                        ? 'Everyone has paid'
                        : '${d.paid} of ${d.owing} paid'
                  : 'Not started yet this month',
              children: [
                if (d.started && d.unpaid > 0 && d.daysLate > 0)
                  TextSpan(
                    text: ', ${d.unpaid} overdue',
                    style: _strong(BrandPalette.of(context).dangerText),
                  ),
              ],
            ),
          ),
          onTap: _openPayments,
        ),
      DashboardRow(
        title: 'Records and rankings',
        hint: const Text('Hall of Fame, rankings, leaderboards'),
        onTap: () => _openPage(RecordsPage(club: widget.club)),
      ),
      ?_planRow(),
    ]);
  }
}

/// Shows the training plan on the Today card, or hides it. Remembered on
/// this phone or computer.
class _PlanSwitch extends StatelessWidget {
  const _PlanSwitch({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      borderRadius: BorderRadius.circular(BrandRadius.md),
      onTap: () => AppSettings.setPlanOnToday(!on),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 8),
          Text('Plan', style: quietText(context)),
          const SizedBox(width: 4),
          Switch(value: on, onChanged: AppSettings.setPlanOnToday),
        ],
      ),
    ),
  );
}

/// A card with one big number, a bar and a line about it. The whole card
/// opens a page.
class _NumberCard extends StatelessWidget {
  const _NumberCard({
    required this.title,
    required this.onTap,
    required this.words,
    this.number,
    this.colour,
    this.bar,
    this.hint,
    this.hintColour,
  });
  final String title;
  final VoidCallback onTap;

  /// Left out when there is nothing to count yet.
  final String? number;
  final Color? colour;

  /// After the number.
  final String words;
  final Widget? bar;
  final String? hint;

  /// For a [hint] that needs attention.
  final Color? hintColour;

  @override
  Widget build(BuildContext context) {
    final quiet = quietText(context);
    return TitledCard(
      title: title,
      onTap: onTap,
      action: Icon(
        Icons.chevron_right,
        size: 22,
        color: BrandPalette.of(context).secondaryText,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                if (number != null)
                  TextSpan(
                    text: '$number  ',
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(color: colour, fontWeight: FontWeight.w700),
                  ),
                TextSpan(text: words, style: quiet),
              ],
            ),
          ),
          if (bar != null) ...[const SizedBox(height: 6), bar!],
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(
              hint!,
              style: hintColour == null
                  ? quiet
                  : quiet.copyWith(
                      color: hintColour,
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A row that opens a page: a title, a [hint] under it and an arrow.
class DashboardRow extends StatelessWidget {
  const DashboardRow({
    super.key,
    this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });
  final Widget? icon;
  final String title;
  final Widget hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: 60,
    horizontalTitleGap: 12,
    leading: icon,
    title: Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.3),
    ),
    subtitle: DefaultTextStyle.merge(style: quietText(context), child: hint),
    trailing: Icon(
      Icons.chevron_right,
      size: 22,
      color: BrandPalette.of(context).secondaryText,
    ),
    onTap: onTap,
  );
}

/// Every group's sessions on one chosen day, to take or check attendance.
class DayAttendanceScreen extends StatefulWidget {
  const DayAttendanceScreen({super.key, required this.club, required this.day});
  final Membership club;
  final DateTime day;

  @override
  State<DayAttendanceScreen> createState() => _DayAttendanceScreenState();
}

class _DayAttendanceScreenState extends State<DayAttendanceScreen> {
  late Future<List<SessionOverview>> _sessions = _load();

  Future<List<SessionOverview>> _load() =>
      loadOverview(widget.club.clubId, widget.day, widget.day);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text(formatDayShort(widget.day)),
      ),
      body: FutureBuilder<List<SessionOverview>>(
        future: _sessions,
        builder: (context, snapshot) {
          final sessions = snapshot.data;
          if (sessions == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() {
                _sessions = _load();
              }),
            );
          }
          if (sessions.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No training on this day.'),
            );
          }
          return ListView(
            children: [
              for (final s in sessions)
                SessionAttendanceTile(
                  session: s,
                  onTap: () async {
                    if (await openAttendance(context, widget.club, s) &&
                        mounted) {
                      setState(() {
                        _sessions = _load();
                      });
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
