import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/club_screen.dart';
import 'package:swimbase/screens/today_tab.dart';

import 'support/pretend_supabase.dart';

// The coaches' main screen on phones and computers, with large text and in
// dark mode: nothing may be cut off. All names are made up.

final _today = dateOnly();
DateTime _day(int n) => DateTime(_today.year, _today.month, _today.day + n);

final _club = Membership(
  clubId: 'club',
  clubName: 'Bluefin Competitive Swim Club of the Bay',
  clubStatus: 'approved',
  role: 'head_coach',
  canCreateGroups: true,
  canMoveSwimmers: true,
);

Map<String, dynamic> _session(
  String group,
  int level,
  int day, {
  String start = '00:00:00',
  String end = '23:59:00',
  int marked = 0,
  String status = 'scheduled',
}) => {
  'session_id': '$group$day$start',
  'group_id': group,
  'group_name': group,
  'group_level': level,
  'session_date': dbDate(_day(day)),
  'start_time': start,
  'end_time': end,
  'marked': marked,
  'swimmers': 20,
  'status': status,
  'cancel_reason': status == 'cancelled' ? 'Pool closed for cleaning' : null,
};

Map<String, dynamic> _marks(String group, int level, int present, int absent) =>
    {
      'swimmer_id': 's$level',
      'first_name': 'Coral',
      'last_name': 'Delgado',
      'group_id': group,
      'group_name': group,
      'group_level': level,
      'current_group_id': group,
      'current_group_name': group,
      'current_group_level': level,
      'present': present,
      'competition': 38,
      'late': 5,
      'dnf': 1,
      'absent': absent,
      'excused': 1,
    };

Map<String, dynamic> _record(int place, int distance) => {
  'place': place,
  'swimmer_id': 's$place',
  'swimmer_name': 'Coral Delgado-Villanueva',
  'course': 'lcm',
  'stroke': 'free',
  'distance': distance,
  'gender': 'female',
  'age': null,
  'time_cs': 2741 + place * 60,
  'meet_name': 'Lagoon Sprints National Championships',
  'swim_date': '2026-11-08',
};

void _fill() {
  functions['club_attendance_overview'] = [
    _session('Seniors', 5, 0, start: '00:00:00', marked: 18),
    _session('Juniors 1', 3, 0),
    _session('Devs 1', 2, 0, status: 'cancelled'),
    _session('Juniors 2', 4, -2, start: '16:00:00', end: '17:30:00'),
    _session('Juniors 2', 4, -3, start: '16:00:00', end: '17:30:00'),
    _session('Seniors', 5, 1, start: '05:00:00', end: '06:30:00'),
  ];
  functions['club_attendance_summary'] = (Map<String, dynamic> sent) {
    // The month before went a little worse.
    final before = DateTime.parse(sent['p_to'] as String)
        .isBefore(DateTime(_today.year, _today.month));
    return [
      _marks('Seniors', 5, 100, before ? 60 : 14),
      _marks('Developmental Group 2', 4, 20, 60),
    ];
  };
  functions['dues_summary'] = [
    {
      'month': dbDate(DateTime(_today.year, _today.month)),
      'due_date': dbDate(_day(-5)),
      'started': true,
      'owing': 80,
      'paid': 52,
      'free': 4,
      'expected': 200000,
      'collected': 130000,
    },
  ];
  functions['team_records'] = [
    for (final d in [50, 100])
      for (var p = 1; p <= 3; p++) _record(p, d),
  ];
  for (final f in [
    'club_best_times',
    'team_relay_records',
    'team_relay_category_records',
  ]) {
    functions[f] = <Object>[];
  }
  functions['season_attendance_leaderboard'] = [
    for (var p = 1; p <= 3; p++)
      {
        'place': p,
        'swimmer_id': 's$p',
        'swimmer_name': 'Coral Delgado-Villanueva',
        'group_name': 'Developmental Group 2',
        'percent': 98 - p,
        'on_time': 100,
        'counted': 102,
      },
  ];
  functions['season_improvement_leaderboard'] = <Object>[];
}

Future<void> _show(
  WidgetTester tester,
  Size size, {
  double text = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: ClubScreen(club: _club),
    ),
  );
  await settle(tester);
}

void main() {
  setUpAll(() async {
    await startPretendSupabase();
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });
  setUp(() {
    clearPretendSupabase();
    _fill();
  });

  for (final (width, text, dark) in [
    (320.0, 1.0, false),
    (360.0, 1.3, true),
    (390.0, 1.5, false),
    (800.0, 1.3, false),
    (1440.0, 1.0, true),
  ]) {
    testWidgets('Everything fits: $width wide, text x$text', (tester) async {
      // Tall enough that every card is drawn.
      await _show(tester, Size(width, 9000), text: text, dark: dark);
      expect(tester.takeException(), isNull);
      // The cards stay in this order.
      final order = [
        for (final title in [
          'Attendance summary',
          'Payment summary',
          'Today',
          'Individual events',
          'Relay events',
          'Leaderboards',
          'Upcoming training',
          'Attendance reminder',
        ])
          tester.getTopLeft(find.text(title)).dy,
      ];
      for (var i = 1; i < order.length; i++) {
        if (i == 1 && width >= 800) continue; // side by side
        expect(order[i], greaterThan(order[i - 1]), reason: '$i');
      }
      expect(find.text('Coral Delgado-Villanueva'), findsWidgets);
    });
  }

  testWidgets('Buttons are big enough to tap', (tester) async {
    await _show(tester, const Size(390, 9000));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  testWidgets('Numbers: last month, dues and today', (tester) async {
    await _show(tester, const Size(1440, 3000));
    expect(find.textContaining('Up from '), findsWidgets);
    expect(find.text('28 not paid'), findsOneWidget);
    expect(find.text('5 days overdue'), findsOneWidget);
    expect(find.text('Take attendance'), findsOneWidget);
    expect(find.text('Taken, 18 marked'), findsOneWidget);
    expect(find.text('Cancelled: Pool closed for cleaning'), findsOneWidget);
    expect(find.text('3 sessions not taken in the last 7 days'), findsOne);

    // Only months are compared.
    await tester.tap(find.text('Season'));
    await settle(tester);
    expect(find.textContaining('Up from '), findsNothing);
  });

  testWidgets('No comparison when last month can\'t be read', (tester) async {
    final answer =
        functions['club_attendance_summary']!
            as Object? Function(Map<String, dynamic>);
    functions['club_attendance_summary'] = (Map<String, dynamic> sent) =>
        DateTime.parse(sent['p_to'] as String)
            .isBefore(DateTime(_today.year, _today.month))
        ? Exception()
        : answer(sent);
    await _show(tester, const Size(1440, 3000));
    expect(find.text('70% goal'), findsWidgets);
    expect(find.textContaining(' from '), findsNothing);
  });

  test('Training now: on, not marked, not cancelled', () {
    SessionOverview session({
      int marked = 0,
      bool cancelled = false,
      int swimmers = 5,
    }) => SessionOverview(
      sessionId: 's',
      groupId: 'g',
      groupName: 'g',
      groupLevel: 1,
      date: DateTime(2026, 12, 15),
      start: 960,
      end: 1050,
      marked: marked,
      swimmers: swimmers,
      cancelled: cancelled,
    );
    final now = DateTime(2026, 12, 15, 16, 30);
    expect(trainingNow(session(), now), isTrue);
    expect(trainingNow(session(marked: 3), now), isFalse);
    expect(trainingNow(session(cancelled: true), now), isFalse);
    expect(trainingNow(session(swimmers: 0), now), isFalse);
    expect(trainingNow(session(), DateTime(2026, 12, 15, 15, 59)), isFalse);
    expect(trainingNow(session(), DateTime(2026, 12, 15, 17, 30)), isFalse);
    expect(trainingNow(session(), DateTime(2026, 12, 16, 16, 30)), isFalse);
  });
}
