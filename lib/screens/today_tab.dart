import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/attendance_dashboard.dart' show loadMonthRate;
import '../widgets/brand_parts.dart';
import '../widgets/dues_summary_card.dart' show DuesSummary, loadDuesSummary;
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart' show sideBySideWidth;
import 'attendance_screen.dart';
import 'dashboard_pages.dart';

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

/// One session as a list row, with its attendance status under the time, so
/// that every row lines up whatever the length of the names.
class SessionAttendanceTile extends StatelessWidget {
  const SessionAttendanceTile({
    super.key,
    required this.session,
    required this.onTap,
    this.showDate = false,
    this.showToTake = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });
  final SessionOverview session;
  final VoidCallback onTap;
  final bool showDate;

  /// Whether to say "Not taken" or when it starts. The Today card says how
  /// many are not taken once, at the top, when it is the same for all.
  final bool showToTake;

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
  const _TrainingNow({required this.session, required this.onOpen});
  final SessionOverview session;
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
  late Future<int?> _rate;
  late Future<DuesSummary?> _dues;

  @override
  void initState() {
    super.initState();
    _loadNumbers();
  }

  /// The numbers in the rows. They start loading together with today's
  /// training; the row still works when its number can't be read.
  void _loadNumbers() {
    _rate = loadMonthRate(widget.club.clubId)..ignore();
    _dues = loadDuesSummary(widget.club.clubId);
  }

  Future<List<SessionOverview>> _load() {
    final today = dateOnly();
    return loadOverview(
      widget.club.clubId,
      today.subtract(const Duration(days: 7)),
      today,
    );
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
        final wide = MediaQuery.sizeOf(context).width >= sideBySideWidth;
        // A little more space around the cards on computers.
        final side = wide ? BrandSpacing.xl : BrandSpacing.lg;
        final today = _todayCard(context, sessions);
        final rows = _rowsCard(context);
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(side, side, side, 24),
            children: [
              ?widget.top,
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 8, child: today),
                    const SizedBox(width: 20),
                    Expanded(flex: 5, child: rows),
                  ],
                )
              else ...[
                today,
                const SizedBox(height: 16),
                rows,
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _todayCard(BuildContext context, List<SessionOverview> sessions) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = dateOnly(now);
    final todays = [
      for (final s in sessions)
        if (dateOnly(s.date) == today) s,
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
    final missed = missedSessions(sessions)
        .fold(0, (n, group) => n + group.$2.length);
    return TitledCard(
      title: 'Today',
      action: Text.rich(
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (todays.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No training today.'),
            ),
          for (final s in onNow)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _TrainingNow(session: s, onOpen: () => _open(s)),
            ),
          LinedRows(
            rows: [
              for (final s in others)
                SessionAttendanceTile(
                  session: s,
                  showToTake: mixed && _started(s, now),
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

  /// Attendance, Payments (for coaches who may see them), and Records and
  /// rankings, each with its main number.
  Widget _rowsCard(BuildContext context) {
    final c = BrandPalette.of(context);
    TextStyle strong(Color colour) =>
        TextStyle(color: colour, fontWeight: FontWeight.w600);
    final month = monthLabel(dateOnly()).split(' ').first;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: FutureBuilder<DuesSummary?>(
          future: _dues,
          builder: (context, dues) => LinedRows(
            rows: [
              FutureBuilder<int?>(
                future: _rate,
                builder: (context, snapshot) {
                  final rate = snapshot.data;
                  return DashboardRow(
                    title: 'Attendance',
                    hint: rate == null
                        ? Text(
                            snapshot.connectionState == ConnectionState.done &&
                                    !snapshot.hasError
                                ? 'Nothing marked in $month yet'
                                : 'See who is training',
                          )
                        : Text.rich(
                            TextSpan(
                              text: '$rate%',
                              style: strong(
                                rate < lowAttendancePercent
                                    ? c.dangerText
                                    : c.success,
                              ),
                              children: [
                                TextSpan(
                                  text: ' in $month',
                                  style: quietText(context),
                                ),
                              ],
                            ),
                          ),
                    onTap: () => _openPage(AttendancePage(club: widget.club)),
                  );
                },
              ),
              if (dues.data case final d?)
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
                            style: strong(c.dangerText),
                          ),
                      ],
                    ),
                  ),
                  onTap: () => _openPage(PaymentsPage(club: widget.club)),
                ),
              DashboardRow(
                title: 'Records and rankings',
                hint: const Text('Hall of Fame, rankings, leaderboards'),
                onTap: () => _openPage(RecordsPage(club: widget.club)),
              ),
            ],
          ),
        ),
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
