import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../club_logo/club_logo.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/common.dart';
import 'change_day_screen.dart';
import 'check_times_screen.dart';
import 'club_tab.dart';
import 'coach_menu.dart';
import 'delete_attendance_month_screen.dart';
import 'events_tab.dart';
import 'groups_screen.dart';
import 'import_attendance_screen.dart';
import 'leaderboards_screen.dart';
import 'meet_program_screen.dart';
import 'meet_splits_screen.dart';
import 'relay_teams_screen.dart';
import 'roster_screen.dart';
import 'team_bests_screen.dart';
import 'team_records_screen.dart';
import 'time_standards_screen.dart';
import 'times_tab.dart';
import 'today_tab.dart';

/// A coach's view of one club, with Team Dashboard, Training Groups, Team
/// Calendar, Meet Results and Club Management tabs at the bottom, and a
/// menu button in the top right that slides in the side menu.
class ClubScreen extends StatefulWidget {
  const ClubScreen({super.key, required this.club});
  final Membership club;

  @override
  State<ClubScreen> createState() => _ClubScreenState();
}

class _ClubScreenState extends State<ClubScreen> {
  int _tab = 0;

  /// Goes up when the side menu changed attendance (another day, PDF), so
  /// the Team Dashboard loads again.
  int _dashboardRefresh = 0;

  /// Goes up when the side menu changed a training day, so the Team
  /// Calendar loads again.
  int _calendarRefresh = 0;

  void _refreshDashboard() {
    if (mounted) setState(() => _dashboardRefresh++);
  }

  void _push(Widget Function(BuildContext) builder) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

  /// Everything in the side menu, by section.
  List<CoachMenuSection> _menu(Membership club) => [
    (
      'Swimmers',
      [
        (
          Icons.groups_outlined,
          'View current roster',
          () => _push((_) => RosterScreen(club: club)),
        ),
        (
          Icons.diversity_3_outlined,
          'Relay squad maker',
          () => _push((_) => RelayTeamsScreen(club: club)),
        ),
      ],
    ),
    (
      'Schedule',
      [
        (
          Icons.edit_calendar,
          'Change a training day (all groups)',
          () async {
            final changed = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => ChangeDayScreen(club: club)),
            );
            if (changed == true && mounted) {
              setState(() => _calendarRefresh++);
              _refreshDashboard();
            }
          },
        ),
      ],
    ),
    (
      'Attendance',
      [
        (
          Icons.calendar_month,
          'Attendance for another day',
          () async {
            await attendanceForAnotherDay(context, club);
            _refreshDashboard();
          },
        ),
        (
          Icons.upload_file,
          'Upload attendance PDF',
          () async {
            if (await uploadAttendancePdf(context, club)) _refreshDashboard();
          },
        ),
        if (club.isHeadCoach)
          (
            Icons.delete_sweep_outlined,
            'Delete attendance for a month',
            () async {
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => DeleteAttendanceMonthScreen(club: club),
                ),
              );
              if (changed == true) _refreshDashboard();
            },
          ),
      ],
    ),
    (
      'Meets',
      [
        (
          Icons.event_note_outlined,
          'Swimmer events from meet program',
          () => _push((_) => MeetProgramScreen(club: club)),
        ),
        (
          Icons.pool,
          'Ongoing meet',
          () => _push((_) => OngoingMeetScreen(club: club)),
        ),
      ],
    ),
    ('Reports', reportMenuItems(context, club)),
    (
      'Rankings and records',
      [
        (
          Icons.leaderboard_outlined,
          'Team Rankings',
          () => _push((_) => TeamBestsScreen(club: club)),
        ),
        (
          Icons.emoji_events_outlined,
          'Hall of Fame',
          () => _push((_) => TeamRecordsScreen(club: club)),
        ),
        (
          Icons.military_tech_outlined,
          'Leaderboards',
          () => _push((_) => LeaderboardsScreen(club: club)),
        ),
        (
          Icons.flag_outlined,
          'Time standards',
          () => _push((_) => TimeStandardsScreen(club: club)),
        ),
        (
          Icons.fact_check_outlined,
          'Check times',
          () => _push((_) => CheckTimesScreen(club: club)),
        ),
      ],
    ),
  ];

  // Shows the club's logo in the top right while the club is open.
  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.club.clubId);
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final club = widget.club;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(club.clubName),
        actions: const [
          NotificationBell(),
          TopBarEnd(),
          // Opens the side menu (attendance tools, reports, rankings).
          CoachMenuButton(),
        ],
      ),
      endDrawer: CoachMenuDrawer(
        clubName: club.clubName,
        sections: _menu(club),
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          TodayTab(club: club, refreshCount: _dashboardRefresh),
          PageWidth(child: GroupsScreen(club: club)),
          EventsTab(key: ValueKey(_calendarRefresh), club: club),
          TimesTab(club: club),
          PageWidth(
            child: ClubTab(
              club: club,
              // After a head coach handover, go back to the home screen so
              // the club opens again with the new permissions.
              onRoleChanged: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: CoachTabBar(
        selectedIndex: _tab,
        onSelected: (i) => setState(() => _tab = i),
      ),
    );
  }
}

/// The five coach tabs at the bottom of a club.
///
/// Each label is two words, so it sits on two short lines. That keeps all
/// five tabs readable side by side on narrow phones.
class CoachTabBar extends StatelessWidget {
  const CoachTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _tabs = [
    (Icons.today, 'Team\nDashboard'),
    (Icons.groups, 'Training\nGroups'),
    (Icons.event, 'Team\nCalendar'),
    (Icons.timer, 'Meet\nResults'),
    (Icons.badge, 'Club\nManagement'),
  ];

  @override
  Widget build(BuildContext context) {
    // On very small phones (under 360 wide) shrink the text a little so
    // "Management" still fits on one line.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    // Keeps the app's bar style (white, blue for the selected tab) and
    // only makes it taller with smaller two-line labels.
    return NavigationBarTheme(
      data: NavigationBarTheme.of(context).copyWith(
        height: 88,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => Theme.of(context).textTheme.labelSmall?.copyWith(
            height: 1.15,
            letterSpacing: 0,
            fontSize: narrow ? 10 : null,
            color: states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
      ),
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: [
          for (final (icon, label) in _tabs)
            // Centre the two-line labels under their icons.
            DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              child: NavigationDestination(icon: Icon(icon), label: label),
            ),
        ],
      ),
    );
  }
}
