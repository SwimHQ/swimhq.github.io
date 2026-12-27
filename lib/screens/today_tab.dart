import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/attendance_dashboard.dart';
import '../widgets/brand_parts.dart';
import '../widgets/dues_summary_card.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart';
import 'attendance_screen.dart';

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

/// One session as a list row, with its attendance status on the right
/// (under the time when it doesn't fit).
class SessionAttendanceTile extends StatelessWidget {
  const SessionAttendanceTile({
    super.key,
    required this.session,
    required this.onTap,
    this.showDate = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });
  final SessionOverview session;
  final VoidCallback onTap;
  final bool showDate;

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
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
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
                      ],
                    ),
                    if (status != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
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

/// The coach's home tab (Team Dashboard), in this order: the attendance
/// and payment summaries, today's training (first of all until today's
/// attendance is taken), Hall of Fame and Team Rankings (swipe through the
/// events), the next training sessions and sessions still needing
/// attendance (by group). "Attendance for another day", "Upload attendance PDF" and
/// Reports are in the side menu (coach_menu.dart).
class TodayTab extends StatefulWidget {
  const TodayTab({super.key, required this.club, this.refreshCount = 0});
  final Membership club;

  /// Goes up by one when the side menu changed attendance, so the
  /// dashboard loads again.
  final int refreshCount;

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
  late Future<List<SessionOverview>> _sessions = _load();
  int _refreshCount = 0;
  final _attendanceKey = GlobalKey();

  Future<List<SessionOverview>> _load() {
    final today = dateOnly();
    return loadOverview(
      widget.club.clubId,
      today.subtract(const Duration(days: 7)),
      // Two weeks ahead, for the next training sessions.
      today.add(const Duration(days: 14)),
    );
  }

  void _refresh() => setState(() {
    _sessions = _load();
    _refreshCount++;
  });

  @override
  void didUpdateWidget(TodayTab old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _refresh();
  }

  Future<void> _open(SessionOverview s) async {
    if (await openAttendance(context, widget.club, s) && mounted) _refresh();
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
        final c = BrandPalette.of(context);
        final now = DateTime.now();
        final today = dateOnly(now);
        final needs = needsAttendanceByGroup(sessions);
        final needCount = needs.fold(0, (n, g) => n + g.$2.length);
        final todays = sessions.where((s) => dateOnly(s.date) == today);
        final onNow = [
          for (final s in todays)
            if (trainingNow(s, now)) s,
        ];
        final upcoming = upcomingSessions(sessions);
        Widget note(String message, {IconData? icon}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: c.success),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(message)),
            ],
          ),
        );
        final todayFirst = todays.any((s) => toTakeToday(s, now));
        final todayCard = TitledCard(
          title: 'Today',
          action: Text(
            '${weekdayNames[today.weekday - 1]} '
            '${formatDayShort(today).substring(4)}',
            style: quietText(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (todays.isEmpty) note('No training today.'),
              for (final s in onNow)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _TrainingNow(session: s, onOpen: () => _open(s)),
                ),
              LinedRows(
                rows: [
                  for (final s in todays)
                    if (!onNow.contains(s))
                      SessionAttendanceTile(
                        session: s,
                        padding: EdgeInsets.zero,
                        onTap: () => _open(s),
                      ),
                ],
              ),
            ],
          ),
        );
        // A little more space around the cards on computers.
        final side = MediaQuery.sizeOf(context).width >= sideBySideWidth
            ? BrandSpacing.xl
            : BrandSpacing.lg;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(side, side, side, 24),
            children: [
              // 1. Attendance and payment summaries, side by side on wide
              // screens (one under the other on phones), with today's
              // training under them, or above them until its attendance is
              // taken.
              DuesSummaryCard(
                club: widget.club,
                refreshCount: _refreshCount,
                besides: AttendanceDashboard(
                  // Keeps its place (week / month picked) when the payment
                  // summary appears next to it.
                  key: _attendanceKey,
                  club: widget.club,
                  refreshCount: _refreshCount,
                ),
                over: todayFirst ? todayCard : null,
                under: todayFirst ? null : todayCard,
              ),
              const SizedBox(height: 24),
              // 2. Hall of Fame and Team Rankings (individual, then
              // relays), side by side on wide screens. 3. Leaderboards
              ClubBoards(club: widget.club, refreshCount: _refreshCount),
              const SizedBox(height: 16),
              // 4. Upcoming training
              TitledCard(
                title: 'Upcoming training',
                child: upcoming.isEmpty
                    ? note('No training in the next two weeks.')
                    : LinedRows(
                        rows: [
                          for (final s in upcoming)
                            SessionAttendanceTile(
                              session: s,
                              showDate: true,
                              padding: EdgeInsets.zero,
                              onTap: () => _open(s),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              // 5. Attendance reminder, by group
              TitledCard(
                title: 'Attendance reminder',
                icon: needs.isEmpty
                    ? null
                    : Icon(Icons.error_outline, size: 20, color: c.danger),
                child: needs.isEmpty
                    ? note(
                        'All caught up for the last 7 days.',
                        icon: Icons.check_circle,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '$needCount '
                            '${needCount == 1 ? 'session' : 'sessions'} not '
                            'taken in the last 7 days',
                            style: quietText(context),
                          ),
                          LinedRows(
                            rows: [
                              for (final (group, list) in needs)
                                ReminderGroupTile(
                                  // A new key after each refresh so groups
                                  // start closed.
                                  key: ValueKey(
                                    '${list.first.groupId}-$_refreshCount',
                                  ),
                                  group: group,
                                  sessions: list,
                                  onOpen: _open,
                                ),
                            ],
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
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
