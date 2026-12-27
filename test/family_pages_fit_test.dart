import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/widgets/family_schedule.dart';
import 'package:swimbase/widgets/swimmer_bests.dart';
import 'package:swimbase/widgets/times_chart.dart';

import 'support/pretend_supabase.dart';

// Every page of a parent and of a swimmer, on small phones, with large
// text and in dark mode: nothing may be cut off. All names are made up.

final _today = dateOnly();
DateTime _day(int n) => DateTime(_today.year, _today.month, _today.day + n);

Swimmer _child(String id, String first) => Swimmer(
  id: id,
  firstName: first,
  lastName: 'Aquino-Villanueva',
  birthDate: DateTime(2014, 5, 3),
  gender: 'male',
  currentGroupId: 'g',
);

Map<String, dynamic> _session(int day, {String status = 'scheduled'}) => {
  'session_id': 's$day',
  'session_date': dbDate(_day(day)),
  'group_id': 'g',
  'group_name': 'Juniors 1',
  'status': status,
  'start_time': '23:00:00',
  'end_time': '23:59:00',
  'label': 'Late swim',
  'venue': 'Main pool',
  'note': status == 'cancelled' ? 'Pool closed' : null,
};

Map<String, dynamic> _swim(
  String stroke,
  int distance,
  int time,
  int day, {
  String course = 'lcm',
}) => {
  'id': '$course$stroke$distance$time',
  'swimmer_id': 'a',
  'course': course,
  'stroke': stroke,
  'distance': distance,
  'time_cs': time,
  'seed_cs': time + 100,
  'meet_name': 'Lagoon Sprints National Championships',
  'swim_date': dbDate(_day(day)),
};

void _fill() {
  functions['swimmer_schedule'] = [
    _session(0),
    _session(1),
    _session(2, status: 'cancelled'),
    _session(9),
  ];
  functions['swimmer_attendance'] = [
    for (final (i, status) in ['present', 'late', 'absent', 'excused'].indexed)
      {
        'session_id': 'past$i',
        'session_date': dbDate(_day(-i - 1)),
        'start_time': '16:00:00',
        'end_time': '17:30:00',
        'group_name': 'Juniors 1',
        'status': status,
      },
  ];
  functions['swimmer_events'] = [
    for (final (i, title) in [
      'Christmas Cup',
      'Party',
      'Camp',
      'Dry land',
    ].indexed)
      {
        'event_id': 'e$i',
        'title': title,
        'kind': i == 0 ? 'meet' : 'other',
        'start_date': dbDate(_day(4 + i)),
        'end_date': dbDate(_day(5 + i)),
        'venue': 'City Aquatic Center',
        'course': 'lcm',
      },
  ];
  functions['swimmer_meet_swims'] = [
    {
      'event_id': 'e0',
      'event_title': 'Christmas Cup',
      'session': 'DAY 1 AM',
      'event_number': '301',
      'race': '200 Med Relay',
      'heat': 12,
      'lane': 10,
      'relay_team': 'Sample Club A',
    },
  ];
  functions['child_dues_status'] = [
    {
      'month': dbDate(DateTime(_today.year, _today.month)),
      'due_date': dbDate(_day(-3)),
      'monthly_fee': 3000,
      'paid': false,
    },
  ];
  for (final f in [
    'swimmer_standard_cuts',
    'season_attendance_leaderboard',
    'season_improvement_leaderboard',
    'club_new_bests',
  ]) {
    functions[f] = <Object>[];
  }
  tables['groups'] = [
    {'id': 'g', 'name': 'Juniors 1', 'level': 3, 'colour': 'yellow'},
  ];
  tables['swim_results'] = [
    _swim('free', 50, 3380, -200),
    _swim('free', 50, 3202, -40),
    _swim('free', 50, 3140, -3),
    _swim('free', 50, 3095, -100, course: 'scm'),
    _swim('breast', 200, 18345, -60),
  ];
}

Widget _family(
  String role, {
  int children = 1,
  bool dark = false,
  double text = 1,
}) => MaterialApp(
  theme: brandTheme(dark ? Brightness.dark : Brightness.light),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
    child: child!,
  ),
  home: FamilyScreen(
    club: Membership.fromRow({
      'role': role,
      'clubs': {
        'id': 'club',
        'name': 'Sample Swim Club of the Bay',
        'status': 'approved',
      },
    }),
    previewSwimmers: [
      _child('a', 'Finn'),
      if (children > 1) _child('b', 'Coral'),
    ],
    previewName: 'Someone',
  ),
);

/// Scrolls the page down to its end, so everything on it is drawn.
Future<void> _toEnd(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.dragFrom(const Offset(160, 400), const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    _fill();
  });

  void phone(WidgetTester tester, [double width = 360, double height = 720]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  for (final (role, children) in [('swimmer', 1), ('parent', 2)]) {
    for (final (width, text, dark) in [
      (320.0, 1.0, false),
      (360.0, 1.3, true),
      (320.0, 1.3, false),
      (1100.0, 1.0, true),
    ]) {
      testWidgets('$role pages fit $width wide, text x$text, dark: $dark', (
        tester,
      ) async {
        phone(tester, width);
        await tester.pumpWidget(
          _family(role, children: children, text: text, dark: dark),
        );
        await settle(tester);
        for (final tab in FamilyTab.values) {
          await tester.tap(find.text(tab.label).last);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: tab.label);
          expect(find.text('Try again'), findsNothing, reason: tab.label);
          await _toEnd(tester);
          expect(tester.takeException(), isNull, reason: tab.label);
        }
      });
    }
  }

  testWidgets('All shows every child, and their name opens their page', (
    tester,
  ) async {
    phone(tester, 360, 3000);
    await tester.pumpWidget(_family('parent', children: 2));
    await settle(tester);
    expect(find.text('Can\'t make it'), findsOneWidget);
    expect(find.textContaining('Finn'), findsWidgets);
    expect(find.textContaining('Coral'), findsWidgets);
    // A parent sees no rankings or points.
    expect(find.text('Improvement points'), findsNothing);

    await tester.tap(find.text('Schedule').last);
    await settle(tester);
    expect(
      tester.widget<FamilyTraining>(find.byType(FamilyTraining)).swimmers,
      hasLength(2),
    );
    // The meet is for both, so it shows once.
    expect(find.text('Christmas Cup'), findsOneWidget);

    await tester.tap(find.text('Coral').first);
    await settle(tester);
    expect(
      tester
          .widget<FamilyTraining>(find.byType(FamilyTraining))
          .swimmers
          .single
          .id,
      'b',
    );
  });

  testWidgets('Times: the graph follows the time you tap', (tester) async {
    phone(tester, 360, 2000);
    await tester.pumpWidget(_family('swimmer'));
    await settle(tester);
    await tester.tap(find.text('Times').last);
    await settle(tester);
    // It opens on the newest best time.
    expect(find.text('50 Free LCM'), findsOneWidget);
    expect(
      tester.widget<TimesChart>(find.byType(TimesChart)).swims,
      hasLength(3),
    );
    await tester.tap(find.text('3:03.45', findRichText: true));
    await settle(tester);
    expect(find.text('200 Breast LCM'), findsOneWidget);
    // One swim makes no graph.
    expect(find.byType(TimesChart), findsNothing);
    // Every time still says where and when.
    expect(find.byType(SwumAt), findsNWidgets(4));

    await tester.tap(find.text('Breast'));
    await tester.pump();
    expect(find.text('50 Free'), findsNothing);
    expect(find.text('200 Breast'), findsOneWidget);
    await tester.ensureVisible(find.text('Fly'));
    await tester.pump();
    await tester.tap(find.text('Fly'));
    await tester.pump();
    expect(find.text('No times in this stroke yet.'), findsOneWidget);
  });
}
