import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../open_club.dart';
import '../brand/brand_colors.dart';
import '../settings/settings_button.dart';
import '../club_logo/club_logo.dart';
import '../config.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../tutorial/club_setup.dart';
import '../tutorial/club_setup_screen.dart';
import '../tutorial/coach_tutorial.dart';
import '../tutorial/tour.dart';
import '../tutorial/tutorial_progress.dart';
import '../tutorial/tutorial_screen.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart' show sideBySideWidth;
import 'change_day_screen.dart';
import 'check_times_screen.dart';
import 'club_tab.dart';
import 'coach_menu.dart';
import 'day_summary_screen.dart';
import 'dues_screen.dart';
import 'delete_attendance_month_screen.dart';
import 'events_tab.dart';
import 'groups_screen.dart';
import 'import_attendance_screen.dart';
import 'inactive_screen.dart';
import 'leaderboards_screen.dart';
import 'meet_program_screen.dart';
import 'meet_splits_screen.dart';
import 'playday_screen.dart';
import 'relay_teams_screen.dart';
import 'report_templates_screen.dart';
import 'roster_screen.dart';
import 'team_bests_screen.dart';
import 'team_records_screen.dart';
import 'time_standards_screen.dart';
import 'times_tab.dart';
import 'training_plan_screen.dart';
import 'today_tab.dart';
import 'attendance_rules_screen.dart';
import 'club_basics_screen.dart';
import 'club_extras_screen.dart';
import 'season_rules_screen.dart';
import 'group_order_screen.dart';
import 'improvement_rule_screen.dart';
import 'warm_up_screen.dart';

/// A coach's view of one club, with Team Dashboard, Training Groups, Team
/// Calendar, Meet Results and Club Management tabs at the bottom, and a
/// menu button in the top right that slides in the side menu.
class ClubScreen extends StatefulWidget {
  const ClubScreen({super.key, required this.club});
  final Membership club;

  @override
  State<ClubScreen> createState() => _ClubScreenState();
}

class _ClubScreenState extends State<ClubScreen> implements TourStage {
  int _tab = 0;

  /// The club, with its new name if they changed that in the setup.
  late Membership _club = widget.club;

  /// A new club's head coach goes through the setup first.
  late bool _settingUp =
      !AppConfig.isDemo &&
      !PreviewMode.active &&
      ClubSetup.needed(widget.club, _account);

  Map<String, dynamic>? get _account => db.auth.currentUser?.userMetadata;

  // ----- The tutorial (lib/tutorial/) -----

  final _scaffold = GlobalKey<ScaffoldState>();
  final _menuKey = GlobalKey();
  final _progress = TutorialProgress(db.auth.currentUser?.id ?? '');
  bool _touring = false;

  @override
  void showTab(int index) {
    if (mounted && _tab != index) setState(() => _tab = index);
  }

  @override
  void openMenu() => _scaffold.currentState?.openEndDrawer();

  @override
  void closeMenu() {
    final page = _scaffold.currentState;
    if (page?.isEndDrawerOpen ?? false) page!.closeEndDrawer();
  }

  @override
  Element? get menu => _menuKey.currentContext as Element?;

  /// After the setup pages: the first tour, which has to be finished too,
  /// then the list with the other lessons.
  Future<void> _finishSetup() async {
    final info = CoachTourInfo(club: _club);
    final lesson = coachLessons(_club, canManageDues: false).first;
    _touring = true;
    try {
      var finished = false;
      while (!finished) {
        if (!mounted) return;
        finished = await runTour(
          stage: this,
          name: lesson.title,
          steps: lesson.steps,
          info: info,
          canStop: false,
        );
      }
      if (mounted) setState(() => _tab = 0);
      await ClubSetup.finish(_club.clubId);
      await _progress.finish(setupLesson);
      await _progress.finish(lesson.id);
    } finally {
      _touring = false;
    }
    if (!mounted) return;
    setState(() {});
    await _openTutorial();
  }

  /// The setup pages again, from the list of lessons.
  Future<bool> _setUpAgain() async {
    final name = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => ClubSetupScreen(
          club: _club,
          onDone: (name) => Navigator.of(context).pop(name),
        ),
      ),
    );
    if (!mounted) return false;
    // Shows the new swimmers and times.
    setState(() {
      if (name != null) _club = _club.renamed(name);
      _version++;
    });
    return name != null;
  }

  /// Goes up when anything in the club may have changed, so every tab
  /// loads again.
  int _version = 0;

  /// The list of lessons, then the one they picked, then the list again.
  /// [first] skips the list and starts with the first lesson.
  Future<void> _openTutorial({bool first = false}) async {
    if (_touring) return;
    _touring = true;
    try {
      final info = await CoachTourInfo.load(_club);
      final lessons = coachLessons(_club, canManageDues: info.canManageDues);
      var lesson = first ? lessons.first : null;
      while (true) {
        if (!mounted) return;
        lesson ??= await Navigator.of(context).push<Lesson>(
          MaterialPageRoute(
            builder: (_) =>
                TutorialScreen(lessons: lessons, done: _progress.done),
          ),
        );
        if (lesson == null || !mounted) return;
        if (lesson.id == setupLesson) {
          if (await _setUpAgain()) await _progress.finish(setupLesson);
          lesson = null;
          continue;
        }
        final finished = await runTour(
          stage: this,
          name: lesson.title,
          steps: lesson.steps,
          info: info,
        );
        if (!mounted) return;
        setState(() => _tab = 0);
        if (!finished) return;
        await _progress.finish(lesson.id);
        if (mounted) setState(() {});
        lesson = null;
      }
    } finally {
      _touring = false;
    }
  }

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
    ('Help', [(Icons.school_outlined, 'Tutorial', () => _openTutorial())]),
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
          Icons.assignment_outlined,
          'Training plan',
          () async {
            await Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => TrainingPlanScreen(club: club)),
            );
            _refreshDashboard();
          },
        ),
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
          Icons.sports_score,
          'Saturday playday race',
          () async {
            await Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => PlaydayScreen(club: club)),
            );
            _refreshDashboard();
          },
        ),
        (
          Icons.person_off_outlined,
          'Inactive swimmers',
          () async {
            await Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => InactiveScreen(club: club)),
            );
            _refreshDashboard();
          },
        ),
        (
          Icons.how_to_reg,
          'Who trained on a day',
          () => _push((_) => DaySummaryScreen(club: club)),
        ),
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
    (
      'Team settings',
      [
        if (club.isHeadCoach)
          (
            Icons.payments_outlined,
            'Dues and reminders',
            () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => DuesScreen(club: club)),
              );
              _refreshDashboard();
            },
          ),
        (
          Icons.how_to_reg_outlined,
          'Attendance rules',
          () async {
            final saved = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => AttendanceRulesScreen(
                  clubId: club.clubId,
                  canEdit: club.isHeadCoach,
                ),
              ),
            );
            if (saved == true && mounted) setState(() => _version++);
          },
        ),
        (
          Icons.date_range_outlined,
          'Season and age groups',
          () async {
            final saved = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => SeasonRulesScreen(
                  clubId: club.clubId,
                  canEdit: club.isHeadCoach,
                ),
              ),
            );
            if (saved == true && mounted) setState(() => _version++);
          },
        ),
        (
          Icons.celebration_outlined,
          'Fun extras',
          () async {
            final saved = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => ClubExtrasScreen(
                  clubId: club.clubId,
                  canEdit: club.isHeadCoach,
                ),
              ),
            );
            if (saved == true && mounted) setState(() => _version++);
          },
        ),
        (
          Icons.public,
          'Time zone and currency',
          () async {
            final saved = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => ClubBasicsScreen(
                  clubId: club.clubId,
                  canEdit: club.isHeadCoach,
                ),
              ),
            );
            if (saved == true && mounted) setState(() => _version++);
          },
        ),
        (
          Icons.description_outlined,
          'Report templates',
          () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => ReportTemplatesScreen(
                clubId: club.clubId,
                canEdit: club.isHeadCoach,
              ),
            ),
          ),
        ),
        if (club.canManageGroups)
          (
            Icons.format_list_numbered,
            'Group order and colours',
            () async {
              var changed = false;
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => GroupOrderScreen(
                    club: club,
                    onChanged: () => changed = true,
                  ),
                ),
              );
              // Every tab shows groups.
              if (changed && mounted) setState(() => _version++);
            },
          ),
        (
          Icons.directions_run,
          'Pre-swim warm-up',
          () => _push(
            (_) => WarmUpScreen(
              clubId: club.clubId,
              clubName: club.clubName,
              coachView: true,
              canEdit: club.isHeadCoach,
            ),
          ),
        ),
        (
          Icons.trending_up,
          'Improvement points',
          () async {
            await Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ImprovementRuleScreen(
                  clubId: club.clubId,
                  canEdit: club.isHeadCoach,
                ),
              ),
            );
            _refreshDashboard();
          },
        ),
      ],
    ),
  ];

  // Shows the club's logo in the top right while the club is open.
  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.club.clubId);
    OpenClub.enter(widget.club.clubId);
    _progress.load().then((_) {
      if (mounted && _progress.offer) setState(() {});
    });
    // Stopped halfway through the tour last time: the pages are done.
    if (_settingUp &&
        ClubSetup.step(_club.clubId, _account) == ClubSetup.tourStep) {
      _settingUp = false;
      _tourWhenDrawn();
    }
  }

  void _tourWhenDrawn() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _finishSetup());

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    OpenClub.leave(widget.club.clubId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final club = _club;
    if (_settingUp) {
      return ClubSetupScreen(
        club: club,
        startStep: ClubSetup.step(club.clubId, _account),
        lastButton: 'Show me around',
        onStep: (step) => ClubSetup.saveStep(club.clubId, step),
        onDone: (name) {
          ClubSetup.saveStep(club.clubId, ClubSetup.tourStep);
          setState(() {
            _club = club.renamed(name);
            _settingUp = false;
          });
          _tourWhenDrawn();
        },
      );
    }
    return Scaffold(
      key: _scaffold,
      appBar: AppBar(
        titleSpacing: 0,
        toolbarHeight: clubBarHeight,
        title: ClubBarTitle(
          clubName: club.clubName,
          wide: MediaQuery.sizeOf(context).width >= sideBySideWidth,
        ),
        actions: const [
          NotificationBell(),
          TopBarEnd(),
          // Opens the side menu (attendance tools, reports, rankings).
          CoachMenuButton(),
        ],
      ),
      endDrawer: CoachMenuDrawer(
        key: _menuKey,
        clubName: club.clubName,
        sections: _menu(club),
      ),
      body: IndexedStack(
        key: ValueKey(_version),
        index: _tab,
        children: [
          TodayTab(
            club: club,
            refreshCount: _dashboardRefresh,
            top: _progress.offer
                ? TutorialOffer(
                    onStart: () => _openTutorial(first: true),
                    onHide: () => setState(() {
                      _progress.hideOffer();
                    }),
                  )
                : null,
          ),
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

  static const _maxWidth = 920.0;

  static const _tabs = [
    (Icons.today, 'Team\nDashboard'),
    (Icons.groups, 'Training\nGroups'),
    (Icons.event, 'Team\nCalendar'),
    (Icons.timer, 'Meet\nResults'),
    (Icons.badge, 'Club\nManagement'),
  ];

  @override
  Widget build(BuildContext context) {
    final width = math.min(MediaQuery.sizeOf(context).width, _maxWidth);
    final each = width / _tabs.length;
    // "Management" is the longest word: about 75 wide at size 12. On small phones
    // the words are a little smaller, and with large text they only grow
    // as far as they fit.
    final size = each < 78 ? each / 78 * 12 : 12.0;
    final grow = math.max(1.0, each / 78);
    final theme = NavigationBarTheme.of(context);
    final c = BrandPalette.of(context);
    // Keeps the app's bar style (white, blue for the selected tab) and
    // only makes it taller with two-line labels.
    final bar = NavigationBarTheme(
      data: theme.copyWith(
        height: 88,
        elevation: 0,
        backgroundColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final on = states.contains(WidgetState.selected);
          return Theme.of(context).textTheme.labelSmall?.copyWith(
            height: 1.15,
            letterSpacing: -0.2,
            fontSize: size,
            color: on ? c.accent : c.secondaryText,
            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
          );
        }),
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
    // On computers the tabs stay together in the middle of the bar.
    return Material(
      color: theme.backgroundColor,
      elevation: theme.elevation ?? 0,
      shadowColor: theme.shadowColor,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: grow,
            child: bar,
          ),
        ),
      ),
    );
  }
}
