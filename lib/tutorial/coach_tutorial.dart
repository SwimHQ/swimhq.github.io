import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../screens/attendance_report_screen.dart';
import '../screens/attendance_screen.dart';
import '../screens/change_day_screen.dart';
import '../screens/dashboard_pages.dart';
import '../screens/dues_screen.dart';
import '../screens/group_screen.dart';
import '../screens/groups_screen.dart';
import '../screens/join_links_screen.dart';
import '../screens/meet_report_screen.dart';
import '../screens/playday_screen.dart';
import '../screens/relay_teams_screen.dart';
import '../screens/roster_screen.dart';
import '../screens/swimmer_screen.dart';
import '../screens/team_records_screen.dart';
import '../screens/time_standards_screen.dart';
import '../screens/today_tab.dart';
import '../widgets/common.dart';
import 'tour.dart';

// What the coaches' tutorial says, lesson by lesson. To change a sentence,
// change it here. When a button in the app gets a new name, change it here
// too: test/tutorial_test.dart fails until you do.

/// One lesson: a short guided tour about one part of the app.
class Lesson {
  const Lesson({
    required this.id,
    required this.icon,
    required this.title,
    required this.about,
    required this.steps,
  });

  /// Remembers that it was finished. Never change it.
  final String id;
  final IconData icon;
  final String title;
  final String about;
  final List<TourStep> steps;
}

/// The coach's own club, with something real to show on each page.
class CoachTourInfo {
  const CoachTourInfo({
    required this.club,
    this.groupId,
    this.swimmerId,
    this.session,
    this.canManageDues = false,
  });
  final Membership club;

  /// A group with swimmers, and one of them. Null in a new club.
  final String? groupId;
  final String? swimmerId;

  /// The session whose attendance the tour opens: today's, else the last.
  final SessionOverview? session;

  /// Head coach or secretary.
  final bool canManageDues;

  static Future<CoachTourInfo> load(Membership club) async {
    // Whatever can't be read is left out: the tour still runs without it.
    Future<T?> attempt<T>(Future<T> Function() read) async {
      try {
        return await read();
      } catch (_) {
        return null;
      }
    }

    final today = dateOnly();
    final (data, sessions, dues) = await (
      attempt(() => ClubData.load(club.clubId)),
      attempt(
        () => loadOverview(
          club.clubId,
          today.subtract(const Duration(days: 14)),
          today,
        ),
      ),
      attempt(
        () => db.rpc('can_manage_dues', params: {'p_club_id': club.clubId}),
      ),
    ).wait;
    final group = data?.activeGroups
        .where((g) => data.inGroup(g.id).isNotEmpty)
        .firstOrNull;
    return CoachTourInfo(
      club: club,
      groupId: group?.id ?? data?.activeGroups.firstOrNull?.id,
      swimmerId: group == null ? null : data!.inGroup(group.id).first.id,
      session: sessionToShow(sessions ?? const []),
      canManageDues: dues == true,
    );
  }
}

/// The newest session with swimmers. Today's untaken one comes first.
SessionOverview? sessionToShow(List<SessionOverview> sessions) {
  final usable =
      [
        for (final s in sessions)
          if (!s.cancelled && s.swimmers > 0) s,
      ]..sort((a, b) {
        final day = b.date.compareTo(a.date);
        return day != 0 ? day : a.start.compareTo(b.start);
      });
  final now = DateTime.now();
  return usable.where((s) => toTakeToday(s, now)).firstOrNull ??
      usable.firstOrNull;
}

// ----- The pages the tours open -----

const _dashboard = TourTab(0);
const _groups = TourTab(1);
const _calendar = TourTab(2);
const _results = TourTab(3);
const _club = TourTab(4);
const _menu = TourMenu();

TourPage<CoachTourInfo> _page(
  String name,
  Widget? Function(CoachTourInfo) build,
) => TourPage(name, build);

final _attendance = _page(
  'attendance',
  (i) => i.session == null
      ? null
      : AttendanceScreen(club: i.club, session: i.session!),
);
final _summary = _page('summary', (i) => AttendancePage(club: i.club));
final _missed = _page('missed', (i) => MissedAttendancePage(club: i.club));
final _payments = _page('payments', (i) => PaymentsPage(club: i.club));
final _leaderboards = _page(
  'leaderboards',
  (i) => RecordsPage(club: i.club, start: 2),
);
final _group = _page(
  'group',
  (i) =>
      i.groupId == null ? null : GroupScreen(club: i.club, groupId: i.groupId),
);
final _swimmer = _page(
  'swimmer',
  (i) => i.swimmerId == null
      ? null
      : SwimmerScreen(club: i.club, swimmerId: i.swimmerId!),
);
final _roster = _page('roster', (i) => RosterScreen(club: i.club));
final _changeDay = _page('day', (i) => ChangeDayScreen(club: i.club));
final _joinLinks = _page(
  'join',
  (i) => JoinLinksScreen(clubId: i.club.clubId, clubName: i.club.clubName),
);
final _attendanceReport = _page(
  'attendance report',
  (i) => AttendanceReportScreen(club: i.club),
);
final _meetReport = _page('report', (i) => MeetReportScreen(club: i.club));
final _hallOfFame = _page('records', (i) => TeamRecordsScreen(club: i.club));
final _standards = _page('standards', (i) => TimeStandardsScreen(club: i.club));
final _relays = _page('relays', (i) => RelayTeamsScreen(club: i.club));
final _playday = _page('playday', (i) => PlaydayScreen(club: i.club));
final _dues = _page('dues', (i) => DuesScreen(club: i.club));

/// Not a tour: opens the pages a new club starts with (ClubSetupScreen).
const setupLesson = 'setup';

/// The lessons for this coach. What they are not allowed to do is left out.
List<Lesson> coachLessons(Membership club, {required bool canManageDues}) {
  final head = club.isHeadCoach;
  return [
    const Lesson(
      id: 'start',
      icon: Icons.explore_outlined,
      title: 'Find your way around',
      about: 'The five tabs, the menu, alerts and settings',
      steps: [
        TourStep(
          'Welcome to SwimHQ',
          'This tour shows you your own club. Nothing you tap here changes '
              'anything. Use Next and Back to look around.',
          at: _dashboard,
        ),
        TourStep(
          'Team Dashboard',
          'Your home page. Today\'s training comes first, then attendance, '
              'payments, and records and rankings. Tap a row to open it.',
          at: _dashboard,
          target: TourTarget.label('Team\nDashboard'),
        ),
        TourStep(
          'Training Groups',
          'Your groups and the swimmers in them. Tap a group, then a '
              'swimmer, to see everything about them.',
          at: _groups,
          target: TourTarget.label('Training\nGroups'),
        ),
        TourStep(
          'Team Calendar',
          'Meets, socials and birthdays, plus every training day in the '
              'month view.',
          at: _calendar,
          target: TourTarget.label('Team\nCalendar'),
        ),
        TourStep(
          'Meet Results',
          'Upload results from a meet, or type in a time. Best times update '
              'by themselves.',
          at: _results,
          target: TourTarget.label('Meet\nResults'),
        ),
        TourStep(
          'Club Management',
          'Your coaches, the club logo and invites for families.',
          at: _club,
          target: TourTarget.label('Club\nManagement'),
        ),
        TourStep(
          'Alerts',
          'The bell shows news for you. Open it to turn on notifications on '
              'your phone too.',
          at: _dashboard,
          target: TourTarget.tip('otifications'),
        ),
        TourStep(
          'Settings',
          'Your own name and birthday, dark mode, and signing out.',
          at: _dashboard,
          target: TourTarget.tip('Settings'),
        ),
        TourStep(
          'The menu',
          'Everything else is behind these three lines: attendance tools, '
              'reports, rankings, and this tutorial.',
          at: _dashboard,
          target: TourTarget.tip('Menu'),
        ),
      ],
    ),
    Lesson(
      id: 'attendance',
      icon: Icons.how_to_reg,
      title: 'Take attendance',
      about: 'Mark a session, add notes, fix another day',
      steps: [
        const TourStep(
          'Start from Today',
          'Today\'s sessions are here. Tap one to take its attendance.',
          at: _dashboard,
          target: TourTarget.card('Today'),
        ),
        TourStep(
          'Everyone here?',
          'Tap All present, then change only the swimmers who are different.',
          at: _attendance,
          target: const TourTarget.label('All present'),
        ),
        TourStep(
          'Pick a mark',
          'Each swimmer has a list beside their name: Present, Late, '
              'Early-Up, Absent, Excused and more. Swimmers going to a meet '
              'are marked Competition for you.',
          at: _attendance,
        ),
        TourStep(
          'Add a note',
          'For example "arrived 5 PM". The swimmer\'s parents can read it.',
          at: _attendance,
          target: const TourTarget.tip('Add a note'),
        ),
        TourStep(
          'Two groups together?',
          'Add group puts another group on the same page. Each mark still '
              'goes to the swimmer\'s own group.',
          at: _attendance,
          target: const TourTarget.label('Add group'),
        ),
        TourStep(
          'Don\'t forget to save',
          'Marks count only after you tap Save. You can come back and change '
              'them. Older sessions can be changed by the head coach only.',
          at: _attendance,
          target: const TourTarget.label('Save'),
        ),
        TourStep(
          'Missed one?',
          'Sessions nobody took wait here, by group. Open them from Earlier '
              'days, under today\'s training. Coaches also get a '
              'reminder.',
          at: _missed,
          target: const TourTarget.card('Attendance reminder'),
        ),
        const TourStep(
          'Another day',
          'Pick any past day to take or check its attendance.',
          at: _menu,
          target: TourTarget.label('Attendance for another day'),
        ),
        const TourStep(
          'Already have it on paper?',
          'Upload a monthly attendance sheet as a PDF. You check every name '
              'before it is saved.',
          at: _menu,
          target: TourTarget.label('Upload attendance PDF'),
        ),
        if (head)
          const TourStep(
            'Wrong month?',
            'As head coach you can delete a month that was logged by '
                'mistake. This can\'t be undone.',
            at: _menu,
            target: TourTarget.label('Delete attendance for a month'),
          ),
      ],
    ),
    Lesson(
      id: 'attendance-numbers',
      icon: Icons.insights_outlined,
      title: 'See who is training',
      about: 'Summary, who trained, inactive swimmers, reports',
      steps: [
        TourStep(
          'Attendance summary',
          'Tap Attendance on the Team Dashboard to see how the club is doing '
              'this week, month or season. See all lists every swimmer.',
          at: _summary,
          target: const TourTarget.card('Attendance summary'),
        ),
        TourStep(
          'Look closer',
          'Options lets you pick certain groups, or count only swimmers who '
              'were on time.',
          at: _summary,
          target: const TourTarget.label('Options'),
        ),
        TourStep(
          'Who trained on a day',
          'One page with everyone who came that day, in every group.',
          at: _summary,
          target: const TourTarget.label('See who trained on a day'),
        ),
        const TourStep(
          'Inactive swimmers',
          'See who has stopped coming, or mark a swimmer inactive. They stay '
              'in their group but don\'t pull the numbers down.',
          at: _menu,
          target: TourTarget.label('Inactive swimmers'),
        ),
        const TourStep(
          'Attendance rules',
          'What Late counts for, the reasons for Excused, the attendance '
              'goal and when coaches are reminded. The head coach sets them.',
          at: _menu,
          target: TourTarget.label('Attendance rules'),
        ),
        const TourStep(
          'Season and age groups',
          'When your season starts, and the age groups of your Team '
              'Rankings. The head coach sets them.',
          at: _menu,
          target: TourTarget.label('Season and age groups'),
        ),
        const TourStep(
          'Fun extras',
          'Turn fire streaks, high fives, or the leaderboards families see '
              'on or off.',
          at: _menu,
          target: TourTarget.label('Fun extras'),
        ),
        const TourStep(
          'Time zone and currency',
          'Teams outside the Philippines set theirs here.',
          at: _menu,
          target: TourTarget.label('Time zone and currency'),
        ),
        const TourStep(
          'Report templates',
          'Upload your own Word file and SwimHQ fills it in.',
          at: _menu,
          target: TourTarget.label('Report templates'),
        ),
        TourStep(
          'Attendance report',
          'Pick the months and groups, then save it as a PDF or for Excel.',
          at: _attendanceReport,
          target: const TourTarget.label('Save as PDF'),
        ),
      ],
    ),
    Lesson(
      id: 'groups',
      icon: Icons.groups_outlined,
      title: 'Groups and swimmers',
      about: 'Make groups, add swimmers, move them up or down',
      steps: [
        if (club.canManageGroups)
          const TourStep(
            'Make a group',
            'Give it a name, a level and a colour. Level 1 is the lowest, so '
                'moving up means a higher level.',
            at: _groups,
            target: TourTarget.label('New group'),
          )
        else
          const TourStep(
            'Your groups',
            'Tap a group to open it. The head coach decides who can make '
                'new groups.',
            at: _groups,
          ),
        if (club.canManageGroups)
          const TourStep(
            'Order and colours',
            'Drag your groups from strongest to lowest, and give each one '
                'any colour you like.',
            at: _menu,
            target: TourTarget.label('Group order and colours'),
          ),
        TourStep(
          'Add a swimmer',
          'Type their name, birthday and gender. They don\'t need a login '
              'yet.',
          at: _group,
          target: const TourTarget.label('Add'),
        ),
        if (club.canMove)
          TourStep(
            'Move swimmers',
            'Tap Select, tick one or more swimmers, then pick their new '
                'group. You can choose the day it starts.',
            at: _group,
            target: const TourTarget.label('Select'),
          ),
        if (club.canManageGroups)
          TourStep(
            head ? 'Coaches in charge' : 'Change the group',
            head
                ? 'Here you edit or archive the group, and assign the '
                      'coaches who look after it.'
                : 'Here you edit or archive the group.',
            at: _group,
            target: const TourTarget.tip('More for this group'),
          ),
        TourStep(
          'Past moves',
          'History shows who moved in or out of the group, and when. Only '
              'coaches see it.',
          at: _group,
          pageTab: 2,
          target: const TourTarget.label('History'),
        ),
        TourStep(
          'A swimmer\'s page',
          'Tap a swimmer for their details, training, best times and '
              'attendance. Edit fixes a name, nickname or birthday.',
          at: _swimmer,
          target: const TourTarget.label('Edit'),
        ),
        TourStep(
          'Leaving the club?',
          'Mark them as left here. Their times and attendance are kept, and '
              'they can come back later.',
          at: _swimmer,
          target: const TourTarget.tip('More for this swimmer'),
        ),
        TourStep(
          'The whole roster',
          'Everyone in the club on one page. Search for a name, or save the '
              'list as a PDF.',
          at: _roster,
          target: const TourTarget.label('Save as PDF'),
        ),
      ],
    ),
    Lesson(
      id: 'invites',
      icon: Icons.family_restroom,
      title: 'Invite parents and swimmers',
      about: 'Links and QR codes, and approving requests',
      steps: [
        TourStep(
          'One parent',
          'On a swimmer\'s page, Share parent link makes a link for one '
              'parent. Send it in a message. Make a new one for each parent.',
          at: _swimmer,
          target: const TourTarget.label('Share parent link'),
        ),
        if (canManageDues) ...[
          const TourStep(
            'Many at once',
            'Join links are one link or QR code for everyone.',
            at: _club,
            target: TourTarget.label('Open join links'),
          ),
          TourStep(
            'Make a link',
            'Choose if it is for parents, swimmers or coaches. Then share it '
                'in your group chat, or print the QR poster for the pool.',
            at: _joinLinks,
            target: const TourTarget.label('Make a link'),
          ),
        ],
        const TourStep(
          'Approve requests',
          'When someone needs your approval you get an alert here. Tap it, '
              'and approve only people you know.',
          at: _dashboard,
          target: TourTarget.tip('otifications'),
        ),
      ],
    ),
    Lesson(
      id: 'schedule',
      icon: Icons.schedule,
      title: 'Set the training schedule',
      about: 'Weekly sessions, rest days and one-day changes',
      steps: [
        TourStep(
          'Each group has its own week',
          'Open a group and tap Schedule. Add each session once and it '
              'repeats every week.',
          at: _group,
          pageTab: 1,
          target: const TourTarget.label('Weekly session'),
        ),
        TourStep(
          'Same times as another group?',
          'Copy a whole week from another group, then change what is '
              'different.',
          at: _group,
          pageTab: 1,
          target: const TourTarget.label('Copy from a group'),
        ),
        TourStep(
          'Rest days and holidays',
          'Training on those days is cancelled. When you remove the rest '
              'day, the sessions come back.',
          at: _group,
          pageTab: 1,
          target: const TourTarget.label('Rest days'),
        ),
        TourStep(
          'Extra sessions',
          'A session for one day only. Tap a session in the list to change '
              'its time, add a note or cancel it.',
          at: _group,
          pageTab: 1,
          target: const TourTarget.label('One-off session'),
        ),
        TourStep(
          'Change one day for everyone',
          'Pool closed? Give every group a new time, a new pool or no '
              'training on that day. Swimmers and parents can get one alert.',
          at: _changeDay,
        ),
        const TourStep(
          'Where to find it',
          'It is in the menu, under Schedule.',
          at: _menu,
          target: TourTarget.label('Change a training day (all groups)'),
        ),
      ],
    ),
    const Lesson(
      id: 'meets',
      icon: Icons.event_outlined,
      title: 'Plan a meet',
      about: 'Events, who is going, heats and lanes, splits',
      steps: [
        TourStep(
          'Add a meet',
          'Tap New event and choose Meet. Families see it and can open the '
              'venue in Maps. Socials and other events work the same way.',
          at: _calendar,
          target: TourTarget.label('New event'),
        ),
        TourStep(
          'Who is going?',
          'In the meet, tick the swimmers going. Their training on those '
              'days is marked Competition for you. You can also upload the '
              'meet program there.',
          at: _calendar,
        ),
        TourStep(
          'See the month',
          'Month shows training and events together. Tap a day to see or '
              'change what is on.',
          at: _calendar,
          target: TourTarget.label('Month'),
        ),
        TourStep(
          'Events, heats and lanes',
          'Upload the meet program PDF. SwimHQ finds your swimmers and lists '
              'their heat, lane and when to be at the ready bench.',
          at: _menu,
          target: TourTarget.label('Swimmer events from meet program'),
        ),
        TourStep(
          'Pre-swim warm-up',
          'The warm-up your swimmers open from their Home page. It is blank '
              'until the head coach sets it up.',
          at: _menu,
          target: TourTarget.label('Pre-swim warm-up'),
        ),
        TourStep(
          'During the meet',
          'Ongoing meet lists your swimmers\' races, so you can type in '
              'splits and final times at the pool.',
          at: _menu,
          target: TourTarget.label('Ongoing meet'),
        ),
      ],
    ),
    Lesson(
      id: 'results',
      icon: Icons.timer_outlined,
      title: 'Results and best times',
      about: 'Upload a meet, add a time, share the report',
      steps: [
        const TourStep(
          'Upload results',
          'Choose the Hy-Tek results PDF. You match the swimmers, check the '
              'relays, then save. Best times and records update by '
              'themselves.',
          at: _results,
          target: TourTarget.label('Upload Hy-Tek results'),
        ),
        const TourStep(
          'Or type one in',
          'For a time trial, or a meet without a PDF.',
          at: _results,
          target: TourTarget.label('Add a time'),
        ),
        const TourStep(
          'Made a mistake?',
          'Each upload is listed under Recent uploads. Undo takes back only '
              'that upload.',
          at: _results,
          target: TourTarget.words('Recent uploads'),
        ),
        TourStep(
          'Best times',
          'They are on each swimmer\'s page, for long course and short '
              'course. Tap an event to see how it improved.',
          at: _swimmer,
          target: const TourTarget.words('Personal bests'),
        ),
        const TourStep(
          'Times that look wrong',
          'Check times lists swims that are probably a mistake, so you can '
              'fix or delete them.',
          at: _menu,
          target: TourTarget.label('Check times'),
        ),
        TourStep(
          'Meet report',
          'Pick a meet for its medals, best times and most improved, as a '
              'PDF or Word file. Parents see it only if you share it here.',
          at: _meetReport,
        ),
      ],
    ),
    Lesson(
      id: 'rankings',
      icon: Icons.emoji_events_outlined,
      title: 'Rankings and records',
      about: 'Hall of Fame, rankings, leaderboards, standards',
      steps: [
        TourStep(
          'Hall of Fame',
          'The club\'s fastest times ever, by event, age and gender, relays '
              'too.',
          at: _hallOfFame,
        ),
        const TourStep(
          'Team Rankings',
          'Who is fastest in the club now, in each event.',
          at: _menu,
          target: TourTarget.label('Team Rankings'),
        ),
        TourStep(
          'Leaderboards',
          'The season\'s best attendance and most improved swimmers.',
          at: _leaderboards,
          target: const TourTarget.card('Most improved'),
        ),
        TourStep(
          'Saving it for the awards?',
          'Turn this on and swimmers and parents see the places without the '
              'names.',
          at: _leaderboards,
          target: const TourTarget.label('Hide names for the awards'),
        ),
        const TourStep(
          'Improvement points',
          'How a faster swim turns into points for Most improved. The head '
              'coach can change it, or keep the SwimHQ formula.',
          at: _menu,
          target: TourTarget.label('Improvement points'),
        ),
        TourStep(
          'Time standards',
          head
              ? 'Upload a standards PDF once. Every best time then shows the '
                    'level it reaches and the time for the next one.'
              : 'Every best time shows the level it reaches and the time for '
                    'the next one. The head coach uploads the standards.',
          at: _standards,
        ),
      ],
    ),
    Lesson(
      id: 'training-tools',
      icon: Icons.pool,
      title: 'Training tools',
      about: 'Race pace, relay squads, Saturday race',
      steps: [
        const TourStep(
          'Race pace sheet',
          'Pick a group to get goal splits and training zones for each '
              'swimmer, from their best times. You can print it for the '
              'pool deck.',
          at: _menu,
          target: TourTarget.label('Race pace sheet'),
        ),
        TourStep(
          'Relay squad maker',
          'Makes even relay teams from the swimmers who are at training. '
              'Take attendance first, then choose how many teams.',
          at: _relays,
        ),
        TourStep(
          'Saturday playday race',
          'Groups race each other with their attendance from Monday to '
              'Friday. Teams that reach the goal get a fun Saturday.',
          at: _playday,
        ),
      ],
    ),
    if (canManageDues)
      Lesson(
        id: 'dues',
        icon: Icons.payments_outlined,
        title: 'Monthly dues',
        about: 'Fees, reminders and who has paid',
        steps: [
          TourStep(
            'Payment summary',
            'How much came in this month, and who still has to pay. Only the '
                'head coach and secretaries see it.',
            at: _payments,
            target: const TourTarget.card('Payment summary'),
          ),
          TourStep(
            'Fee and reminders',
            head
                ? 'Set the monthly fee, the day it is due, and how many '
                      'reminders parents get and when.'
                : 'The fee, the day it is due and when parents are '
                      'reminded. The head coach sets these.',
            at: _dues,
            target: const TourTarget.card('Fee and reminders'),
          ),
          TourStep(
            'Different fees',
            'Add fees for some swimmers, such as varsity, a discount, or '
                'free.',
            at: _dues,
            target: const TourTarget.card('Other fees'),
          ),
          TourStep(
            'Tick who paid',
            'Tick a swimmer when their family pays, and their reminders '
                'stop. Unpaid only shows who is left. SwimHQ just keeps the '
                'list. It doesn\'t collect money.',
            at: _dues,
            target: const TourTarget.label('Unpaid only'),
          ),
        ],
      ),
    Lesson(
      id: 'club',
      icon: Icons.badge_outlined,
      title: head ? 'Your club and coaches' : 'Your club',
      about: head
          ? 'Logo, coaches and what they may do'
          : 'Who the coaches are, and the club\'s details',
      steps: [
        if (head) ...[
          const TourStep(
            'Club logo',
            'Everyone sees it at the top of the app, and it is on your '
                'reports.',
            at: _club,
            target: TourTarget.words('Club logo'),
          ),
          const TourStep(
            'Invite a coach',
            'Send them the code. They join as an assistant coach: they can '
                'take attendance, enter times and see every swimmer.',
            at: _club,
            target: TourTarget.label('Invite a coach'),
          ),
          const TourStep(
            'What each coach may do',
            'Use the switches under a coach\'s name to let them move '
                'swimmers, make groups or see dues. Tap their role to make '
                'them a secretary.',
            at: _club,
            target: TourTarget.label('Can move swimmers'),
          ),
          const TourStep(
            'Hand over the club',
            'There is one head coach. You can give the role to another '
                'coach here.',
            at: _club,
            target: TourTarget.label('Hand over head coach role'),
          ),
        ] else
          const TourStep(
            'Coaches',
            'Everyone who coaches at the club, and their groups. The head '
                'coach decides what each of you may do.',
            at: _club,
            target: TourTarget.words('Coaches'),
          ),
        const TourStep(
          'Team abbreviation',
          'The short name your team has in meet programs. SwimHQ uses it to '
              'find your swimmers.',
          at: _club,
          target: TourTarget.words(
            'Team Abbreviation (Short Name in Meet Programs)',
          ),
        ),
        const TourStep(
          'Organizations',
          'If a school or swim school runs several clubs, yours can join it '
              'with a code.',
          at: _club,
          target: TourTarget.words('Organizations'),
        ),
      ],
    ),
    if (head)
      const Lesson(
        id: setupLesson,
        icon: Icons.checklist,
        title: 'Set up your club',
        about:
            'Short name, swimmers, Hy-Tek best times, coaches and parents. '
            'What you add here is real',
        steps: [],
      ),
  ];
}
