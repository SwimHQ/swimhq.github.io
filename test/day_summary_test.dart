import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/day_summary.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/day_summary_screen.dart';
import 'package:swimbase/widgets/attendance_dashboard.dart';

import 'support/pretend_supabase.dart';

// "Who trained": one day's summary by group. All names are made up.

Membership _club([String role = 'head_coach']) => Membership(
  clubId: 'club',
  clubName: 'Bluefin Swim Club',
  clubStatus: 'approved',
  role: role,
  canCreateGroups: true,
  canMoveSwimmers: true,
);

Map<String, dynamic> _session(
  String id,
  String group,
  int level,
  String start,
  String end, {
  int marked = 5,
  String status = 'scheduled',
}) => {
  'session_id': id,
  'group_id': group,
  'group_name': group,
  'group_level': level,
  'session_date': dbDate(dateOnly()),
  'start_time': start,
  'end_time': end,
  'marked': marked,
  'swimmers': 5,
  'status': status,
  'cancel_reason': status == 'cancelled' ? 'Pool closed' : null,
};

final _sessions = [
  _session('dev', 'Devs 1', 2, '15:00:00', '16:00:00', marked: 0),
  _session('pm', 'Seniors', 5, '16:00:00', '17:30:00'),
  _session('am', 'Seniors', 5, '05:00:00', '06:30:00'),
  _session('jr', 'Juniors 1', 3, '16:00:00', '17:30:00'),
  _session(
    'off',
    'Devs 2',
    1,
    '16:00:00',
    '17:00:00',
    marked: 0,
    status: 'cancelled',
  ),
];

Map<String, dynamic> _swimmer(String id, String first, String last) => {
  'id': id,
  'first_name': first,
  'last_name': last,
  'birth_date': '2012-05-03',
  'gender': 'female',
  'status': id == 'gone' ? 'left' : 'active',
};

final _swimmers = [
  _swimmer('coral', 'Coral', 'Delgado'),
  _swimmer('isla', 'Isla', 'Aquino'),
  _swimmer('wavy', 'Wavy', 'Torres'),
  _swimmer('reef', 'Reef', 'Mendoza'),
  _swimmer('gone', 'River', 'Santos'),
];

Map<String, dynamic> _mark(String session, String swimmer, String status) => {
  'id': '$session$swimmer',
  'session_id': session,
  'swimmer_id': swimmer,
  'status': status,
  'excuse_reason': status == 'excused' ? 'medical' : null,
};

final _marks = [
  _mark('am', 'coral', 'present'),
  _mark('pm', 'coral', 'late'),
  _mark('am', 'isla', 'absent'),
  _mark('pm', 'isla', 'present'),
  _mark('pm', 'wavy', 'competition'),
  // Coral also joined the Juniors: still one swimmer.
  _mark('jr', 'coral', 'present'),
  _mark('jr', 'gone', 'early_up'),
  _mark('jr', 'reef', 'excused'),
];

DaySummary _summary() => DaySummary(
  [for (final s in _sessions) SessionOverview.fromRow(s)],
  [
    for (final m in _marks)
      (
        sessionId: m['session_id'] as String,
        swimmerId: m['swimmer_id'] as String,
        status: m['status'] as String,
        excuseReason: m['excuse_reason'] as String?,
      ),
  ],
  {for (final s in _swimmers) s['id'] as String: Swimmer.fromRow(s)},
);

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('counts each swimmer once, however often they trained', () {
    final day = _summary();
    expect(day.count(DayResult.trained), 3); // Coral, Isla, River
    expect(day.count(DayResult.atMeet), 1);
    expect(day.count(DayResult.missed), 1);
  });

  testWidgets('who trains with another club is shown apart, not counted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    functions['club_attendance_overview'] = _sessions;
    tables['attendance'] = _marks;
    tables['swimmers'] = _swimmers;
    tables['training_elsewhere'] = [
      {'swimmer_id': 'isla'},
      {'swimmer_id': 'reef'},
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: DaySummaryScreen(club: _club()),
      ),
    );
    await settle(tester);
    expect(find.text('2 swimmers'), findsOneWidget); // Coral, River
    expect(find.text('1 at a meet'), findsOneWidget);
    expect(find.text('1 trained'), findsOneWidget); // Seniors: Coral
    expect(find.text('Trains with another club (1)'), findsNWidgets(2));
  });

  test('groups highest first, sessions earliest first, names A to Z', () {
    final day = _summary();
    expect(
      [for (final g in day.groups) g.first.groupName],
      ['Seniors', 'Juniors 1', 'Devs 1', 'Devs 2'],
    );
    final seniors = day.groups.first;
    expect([for (final s in seniors.sessions) s.sessionId], ['am', 'pm']);
    expect(
      [
        for (final s in seniors.of(DayResult.trained))
          '${s.swimmer.listName}: ${s.details(times: true)}',
      ],
      [
        'Aquino, Isla: 5:00-6:30 AM Absent, 4:00-5:30 PM Present',
        'Delgado, Coral: 5:00-6:30 AM Present, 4:00-5:30 PM Late',
      ],
    );
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    double width = 360,
    double text = 1,
  }) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: page,
      ),
    );
    await settle(tester);
  }

  for (final (width, text) in [(360.0, 1.3), (1200.0, 1.0)]) {
    testWidgets('shows who trained ($width wide, text x$text)', (tester) async {
      functions['club_attendance_overview'] = _sessions;
      tables['attendance'] = _marks;
      tables['swimmers'] = _swimmers;
      await open(
        tester,
        DaySummaryScreen(club: _club()),
        width: width,
        text: text,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3 swimmers'), findsOneWidget);
      expect(find.text("1 didn't train, 1 at a meet"), findsOneWidget);
      expect(find.text('Santos, River'), findsOneWidget);
      expect(find.textContaining('Attendance not taken'), findsOneWidget);
      expect(find.textContaining('Cancelled: Pool closed'), findsOneWidget);
      // Those who didn't train are behind a tap.
      expect(find.text('Mendoza, Reef'), findsNothing);
      await tester.tap(find.text("Didn't train (1)"));
      await tester.pumpAndSettle();
      expect(find.text('Mendoza, Reef'), findsOneWidget);
      expect(find.text('Excused (Medical)'), findsOneWidget);
    });
  }

  testWidgets('goes to the day before, never past today', (tester) async {
    functions['club_attendance_overview'] = <Object>[];
    await open(tester, DaySummaryScreen(club: _club()));
    expect(find.text('No training on this day.'), findsOneWidget);
    IconButton after() => tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.chevron_right),
        matching: find.byType(IconButton),
      ),
    );
    expect(after().onPressed, isNull);
    await tester.tap(find.byTooltip('Day before'));
    await settle(tester);
    final today = dateOnly();
    final before = DateTime(today.year, today.month, today.day - 1);
    expect(sent['club_attendance_overview'], {
      'p_club_id': 'club',
      'p_from': dbDate(before),
      'p_to': dbDate(before),
    });
    expect(after().onPressed, isNotNull);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    functions['club_attendance_overview'] = Exception();
    await open(tester, DaySummaryScreen(club: _club()));
    functions['club_attendance_overview'] = <Object>[];
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('No training on this day.'), findsOneWidget);
  });

  testWidgets('the attendance card opens it, but not for viewers', (
    tester,
  ) async {
    functions['club_attendance_summary'] = <Object>[];
    functions['club_attendance_overview'] = <Object>[];
    Widget card(String role) => Scaffold(
      body: ListView(children: [AttendanceDashboard(club: _club(role))]),
    );
    await open(tester, card(Membership.viewerRole));
    expect(find.text('See who trained on a day'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, card('assistant_coach'));
    await tester.tap(find.text('See who trained on a day'));
    await settle(tester);
    expect(find.byType(DaySummaryScreen), findsOneWidget);
  });
}
