import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/screens/attendance_screen.dart';
import 'package:swimbase/screens/club_screen.dart';
import 'package:swimbase/screens/club_view_screen.dart';
import 'package:swimbase/screens/dashboard_pages.dart';
import 'package:swimbase/screens/dues_screen.dart';
import 'package:swimbase/screens/leaderboards_screen.dart';
import 'package:swimbase/screens/team_bests_screen.dart';
import 'package:swimbase/screens/team_records_screen.dart';
import 'package:swimbase/screens/today_tab.dart';
import 'package:swimbase/tutorial/coach_tutorial.dart';
import 'package:swimbase/tutorial/tour.dart';

import 'package:swimbase/widgets/dashboard_cards.dart';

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
  functions['dues_list'] = [
    for (final (name, fee, owing, paid) in [
      (null, 4000, 40, 30),
      ('Non-Xavier', 4500, 32, 18),
      ('Varsity B', 2000, 8, 4),
      ('Varsity A (free this month)', 0, 7, 0),
    ])
      for (var i = 0; i < owing; i++)
        {
          'swimmer_id': '$name$i',
          'first_name': 'Coral',
          'last_name': 'Delgado',
          'fee_name': name,
          'monthly_fee': fee,
          'paid': i < paid,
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

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
  expect(tester.takeException(), isNull);
}

/// The dashboard, then the page behind one of its rows.
Future<void> _showPage(
  WidgetTester tester,
  Size size,
  String row, {
  double text = 1,
  bool dark = false,
}) async {
  await _show(tester, size, text: text, dark: dark);
  await _tap(tester, find.text(row));
}

/// The Leaderboards card, on a phone behind the last name at the top.
Future<void> _showLeaderboards(
  WidgetTester tester, {
  Size size = const Size(390, 6000),
  double text = 1,
}) async {
  await _showPage(tester, size, 'Records and rankings', text: text);
  await _tap(tester, find.widgetWithText(Tab, 'Leaderboards'));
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
    (760.0, 1.5, false),
    (820.0, 1.0, false),
    (1000.0, 1.5, false),
    (1180.0, 1.0, false),
    (1440.0, 1.0, true),
  ]) {
    testWidgets('Everything fits: $width wide, text x$text', (tester) async {
      await _show(tester, Size(width, 3000), text: text, dark: dark);
      expect(tester.takeException(), isNull);
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      expect(top('Earlier days'), greaterThan(top('Today')));
      final phone = width < 760;
      // Next to each other only on a tablet held upright.
      expect(top('Payments') > top('Attendance'), phone || width >= 1000);
      final records = phone ? 'Records and rankings' : 'Hall of Fame';
      expect(top(records), greaterThan(top('Payments')));
      // Under today's training, or beside it on wide screens.
      expect(top('Attendance') > top('Earlier days'), width < 1000);
      expect(
        find.text('Upcoming training'),
        phone ? findsNothing : findsOneWidget,
      );

      for (final (row, words) in [
        ('Earlier days', 'Attendance reminder'),
        ('Attendance', 'Upcoming training'),
        ('Payments', 'Payment summary'),
        (records, 'Individual'),
      ]) {
        await _tap(tester, find.text(row));
        expect(find.text(words), findsWidgets, reason: row);
        if (row == records) {
          expect(find.text('Coral Delgado-Villanueva'), findsWidgets);
          if (width < 1100) {
            for (final tab in ['Team Rankings', 'Leaderboards']) {
              await _tap(tester, find.widgetWithText(Tab, tab));
            }
          }
        }
        await tester.pageBack();
        await settle(tester);
        expect(tester.takeException(), isNull, reason: row);
      }
    });
  }

  testWidgets('The whole dashboard fits on one phone screen', (tester) async {
    functions['club_attendance_overview'] = [
      for (var i = 1; i <= 4; i++)
        _session('Group $i', i, 0, start: '00:00:00', end: '00:00:01'),
      _session('Group 1', 1, -1),
    ];
    await _show(tester, const Size(390, 844));
    expect(find.text('Records and rankings').hitTestable(), findsOneWidget);
    expect(find.textContaining('4 not taken', findRichText: true), findsOne);
    expect(find.text('Not taken'), findsNothing);
  });

  testWidgets('Buttons are big enough to tap', (tester) async {
    await _show(tester, const Size(390, 3000));
    for (final row in [
      null,
      'Earlier days',
      'Attendance',
      'Payments',
      'Records and rankings',
    ]) {
      if (row != null) await _tap(tester, find.text(row));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      if (row != null) {
        await tester.pageBack();
        await settle(tester);
      }
    }
  });

  group('Breaks and rest days', () {
    Map<String, dynamic> off(String group, int level) => {
      ..._session(group, level, 0, status: 'cancelled'),
      'cancel_reason': 'New year break',
    };
    void onBreak(List<Map<String, dynamic>> rows) => tables['sessions'] = [
      for (final r in rows) {'id': r['session_id']},
    ];

    for (final width in [360.0, 1366.0]) {
      testWidgets('Everyone on a break: one line, $width wide', (tester) async {
        final rows = [off('Seniors', 5), off('Devs 1', 2)];
        functions['club_attendance_overview'] = rows;
        onBreak(rows);
        await _show(tester, Size(width, 900));
        expect(
          find.textContaining('No scheduled training today.'),
          findsOneWidget,
        );
        expect(find.textContaining('Cancelled'), findsNothing);
        expect(find.textContaining('New year break'), findsNothing);
        expect(find.text('Seniors'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Only the groups on a break leave the card', (tester) async {
      final seniors = off('Seniors', 5);
      functions['club_attendance_overview'] = [
        seniors,
        _session('Juniors 1', 3, 0),
        _session('Devs 1', 2, 0, status: 'cancelled'),
      ];
      onBreak([seniors]);
      await _show(tester, const Size(390, 900));
      expect(find.text('Seniors'), findsNothing);
      expect(find.text('Juniors 1'), findsOneWidget);
      expect(find.text('Cancelled: Pool closed for cleaning'), findsOneWidget);
      expect(find.textContaining('No scheduled training'), findsNothing);
    });
  });

  testWidgets('Numbers: last month, dues and today', (tester) async {
    await _show(tester, const Size(1440, 3000));
    expect(find.text('Take attendance'), findsOneWidget);
    expect(find.text('Taken, 18 marked'), findsOneWidget);
    expect(find.text('Cancelled: Pool closed for cleaning'), findsOneWidget);
    expect(find.textContaining('1 not taken', findRichText: true), findsOne);
    // Not counting today's, which is in the same card.
    expect(find.text('2 sessions not taken in the last 7 days'), findsOne);
    expect(
      find.textContaining('52  of 80 paid for ', findRichText: true),
      findsOne,
    );
    expect(find.text('28 not paid, 5 days overdue'), findsOneWidget);
    expect(find.textContaining('Up from '), findsOneWidget);
    final rate = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((t) => t.text.toPlainText())
        .firstWhere((t) => t.contains('%  in '))
        .split('%')
        .first;

    await _tap(tester, find.text('Payments'));
    expect(find.text('28 not paid'), findsOneWidget);
    expect(find.text('5 days overdue'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);

    await _tap(tester, find.text('Attendance'));
    // The same number as on the dashboard.
    expect(find.text('$rate%'), findsWidgets);
    expect(find.textContaining('Up from '), findsWidgets);

    // Only months are compared.
    await tester.tap(find.text('Season'));
    await settle(tester);
    expect(find.textContaining('Up from '), findsNothing);
  });

  testWidgets('Phone rows: the same numbers, shorter', (tester) async {
    await _show(tester, const Size(390, 900));
    expect(
      find.text('52 of 80 paid, 28 overdue', findRichText: true),
      findsOne,
    );
    expect(find.textContaining('% in ', findRichText: true), findsOne);
  });

  for (final (name, dues, words) in [
    ('due today', {'due_date': dbDate(_day(0))}, 'due today'),
    ('due later', {'due_date': dbDate(_day(3))}, 'due in 3 days'),
    ('all paid', {'paid': 80}, 'Everyone has paid'),
    ('nobody pays', {'owing': 0, 'paid': 0}, 'Nobody has to pay'),
    ('not started', {'started': false}, 'Not started yet'),
  ]) {
    testWidgets('Laptop payments card: $name', (tester) async {
      functions['dues_summary'] = [
        {...(functions['dues_summary']! as List).first as Map, ...dues},
      ];
      await _show(tester, const Size(1366, 768));
      expect(find.textContaining(words, findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(1366, 768),
    const Size(1180, 820),
    const Size(820, 1180),
  ]) {
    testWidgets('Big screens show everything without scrolling: $size', (
      tester,
    ) async {
      functions['club_attendance_overview'] = [
        for (var i = 1; i <= 4; i++)
          _session('Group $i', i, 0, start: '00:00:00', end: '00:00:01'),
        _session('Group 1', 1, 1),
        _session('Group 2', 2, 1),
      ];
      await _show(tester, size);
      for (final words in [
        'Attendance',
        'Payments',
        'Leaderboards',
        'Upcoming training',
      ]) {
        expect(find.text(words).hitTestable(), findsOneWidget, reason: words);
      }
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        0,
      );
    });
  }

  testWidgets('Tablet: each record opens on its own card', (tester) async {
    for (final (title, card) in [
      ('Hall of Fame', HallOfFameCard),
      ('Team Rankings', TeamRankingsCard),
      ('Leaderboards', LeaderboardsCard),
    ]) {
      await _showPage(tester, const Size(820, 1180), title);
      expect(find.byType(card).hitTestable(), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
    }
  });

  testWidgets('Laptop: upcoming training opens from the dashboard', (
    tester,
  ) async {
    await _show(tester, const Size(1366, 768));
    await _tap(tester, find.byType(SessionAttendanceTile).last);
    expect(find.byType(AttendanceScreen), findsOneWidget);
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
    await _showPage(tester, const Size(1440, 3000), 'Attendance');
    expect(find.text('70% goal'), findsWidgets);
    expect(find.textContaining(' from '), findsNothing);
  });

  for (final width in [320.0, 1200.0]) {
    testWidgets('A new club with nothing in it yet, $width wide', (
      tester,
    ) async {
      functions.updateAll((name, _) => <Object>[]);
      await _show(tester, Size(width, 4000), text: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('Earlier days'), findsNothing);
      expect(
        find.textContaining('No scheduled training today.'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing marked in '), findsOneWidget);
      if (width > 1000) {
        expect(find.text('No training in the next two weeks.'), findsOne);
      }
      await _tap(tester, find.text('Attendance'));
      expect(find.textContaining('No attendance taken'), findsOneWidget);
      expect(find.text('No training in the next two weeks.'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await _tap(
        tester,
        find.text(width < 760 ? 'Records and rankings' : 'Hall of Fame'),
      );
      expect(find.textContaining('No LCM records'), findsOneWidget);
    });
  }

  for (final (name, dues, words) in [
    (
      'not started',
      {'started': false},
      'Dues haven\'t started yet this month.',
    ),
    ('all paid', {'paid': 80}, 'Everyone has paid'),
    ('due today', {'due_date': dbDate(_day(0))}, 'Due today'),
    ('due tomorrow', {'due_date': dbDate(_day(1))}, 'Due in 1 day'),
    ('one day late', {'due_date': dbDate(_day(-1))}, '1 day overdue'),
    ('nobody pays', {'owing': 0, 'paid': 0}, 'Everyone has paid'),
  ]) {
    testWidgets('Payment card: $name', (tester) async {
      functions['dues_summary'] = [
        {...(functions['dues_summary']! as List).first as Map, ...dues},
      ];
      await _showPage(tester, const Size(360, 5000), 'Payments', text: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text(words), findsOneWidget);
      expect(find.text('Open the dues list'), findsOneWidget);
    });
  }

  testWidgets('Payment card: paid count for each fee', (tester) async {
    await _showPage(tester, const Size(360, 5000), 'Payments', text: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Paid by fee'), findsOneWidget);
    for (final words in [
      'Club fee',
      '30/40',
      'Non-Xavier',
      '18/32',
      'Varsity A',
      '7/7',
      'Varsity B',
      '4/8',
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    Color? colour(String words) =>
        tester.widget<Text>(find.text(words)).style?.color;
    expect(colour('7/7'), BrandColors.success);
    expect(colour('4/8'), isNot(BrandColors.success));
  });

  testWidgets('Payment card still shows when the fees can\'t be read', (
    tester,
  ) async {
    functions['dues_list'] = (Map<String, dynamic> _) =>
        throw const FormatException('no signal');
    await _showPage(tester, const Size(390, 5000), 'Payments');
    expect(tester.takeException(), isNull);
    expect(find.text('Payment summary'), findsOneWidget);
    expect(find.text('Paid by fee'), findsNothing);
  });

  testWidgets('Coaches who can\'t see payments don\'t get the row', (
    tester,
  ) async {
    functions['dues_summary'] = [
      {
        ...(functions['dues_summary']! as List).first as Map,
        'expected': null,
        'collected': null,
      },
    ];
    await _show(tester, const Size(390, 5000));
    expect(find.text('Payments'), findsNothing);
    expect(called, isNot(contains('dues_list')));
    expect(find.text('Take attendance'), findsOneWidget);
  });

  group('Every button still goes where it did', () {
    for (final (path, page) in [
      (['Take attendance'], AttendanceScreen),
      (['Taken, 18 marked'], AttendanceScreen),
      (['Payments', 'Open the dues list'], DuesScreen),
      (['Records and rankings', 'See all'], TeamRecordsScreen),
      (['Records and rankings', 'Relays', 'See all'], TeamRecordsScreen),
      (['Records and rankings', 'Team Rankings', 'See all'], TeamBestsScreen),
      (['Records and rankings', 'Leaderboards', 'See all'], LeaderboardsScreen),
    ]) {
      testWidgets(path.join(' > '), (tester) async {
        await _show(tester, const Size(390, 3000));
        for (final words in path) {
          await _tap(tester, find.text(words));
        }
        expect(find.byType(page), findsOneWidget);
        if (path.contains('Relays')) {
          expect(
            tester
                .widget<TeamRecordsScreen>(find.byType(TeamRecordsScreen))
                .relays,
            isTrue,
          );
        }
      });
    }

    testWidgets('Upcoming training can be opened early', (tester) async {
      await _showPage(tester, const Size(390, 5000), 'Attendance');
      await _tap(tester, find.byType(SessionAttendanceTile));
      expect(find.byType(AttendanceScreen), findsOneWidget);
    });

    testWidgets('Reminder: open a group, then a session', (tester) async {
      await _showPage(tester, const Size(390, 5000), 'Earlier days');
      await _tap(tester, find.text('Juniors 2'));
      final sessions = find.descendant(
        of: find.byType(ReminderGroupTile),
        matching: find.byType(SessionAttendanceTile),
      );
      expect(sessions, findsNWidgets(2));
      await _tap(tester, sessions.last);
      expect(find.byType(AttendanceScreen), findsOneWidget);

      // Saved: both pages count again.
      functions['club_attendance_overview'] = <Object>[];
      Navigator.of(tester.element(find.byType(AttendanceScreen))).pop(true);
      await settle(tester);
      expect(find.text('All caught up for the last 7 days.'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Earlier days'), findsNothing);
    });

    testWidgets('A cancelled session doesn\'t open', (tester) async {
      await _show(tester, const Size(390, 5000));
      await _tap(tester, find.text('Cancelled: Pool closed for cleaning'));
      expect(find.byType(AttendanceScreen), findsNothing);
    });

    testWidgets('See all swimmers and Late / Early-Up', (tester) async {
      await _showPage(tester, const Size(390, 5000), 'Attendance');
      await _tap(tester, find.text('See all (2)'));
      expect(find.textContaining('Attendance, this month'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(TextButton, 'Late / Early-Up'));
      expect(
        find.textContaining('Late / Early-Up, this month'),
        findsOneWidget,
      );
    });

    testWidgets('Months: earlier, later, but never past this one', (
      tester,
    ) async {
      await _showPage(tester, const Size(390, 5000), 'Attendance');
      String asked() => calls
          .where((c) => c.name == 'club_attendance_summary')
          .map((c) => c.sent['p_from'] as String)
          .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      expect(asked(), dbDate(DateTime(_today.year, _today.month)));
      calls.clear();
      await _tap(tester, find.byTooltip('Earlier month'));
      expect(asked(), dbDate(DateTime(_today.year, _today.month - 1)));
      await _tap(tester, find.byTooltip('Later month'));
      final later = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Later month'),
          matching: find.byType(IconButton),
        ),
      );
      expect(later.onPressed, isNull);
    });

    testWidgets('Pulling down loads everything again', (tester) async {
      await _show(tester, const Size(390, 800));
      calls.clear();
      await tester.fling(find.text('Today'), const Offset(0, 400), 1500);
      await settle(tester);
      await settle(tester);
      expect(called, contains('club_attendance_overview'));
      expect(called, contains('club_attendance_summary'));
      expect(called, contains('dues_summary'));
    });
  });

  testWidgets('Nothing loads, then Try again brings everything back', (
    tester,
  ) async {
    final good = Map.of(functions);
    for (final name in functions.keys) {
      functions[name] = (Map<String, dynamic> _) =>
          throw const FormatException('no signal');
    }
    await _show(tester, const Size(390, 5000));
    expect(tester.takeException(), isNull);
    expect(find.text('Try again'), findsWidgets);
    functions.addAll(good);
    for (var left = 12; left > 0; left--) {
      final button = find.text('Try again');
      if (button.evaluate().isEmpty) break;
      await tester.tap(button.first);
      await settle(tester);
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Take attendance'), findsOneWidget);
    for (final (row, words) in [
      ('Attendance', 'See all (2)'),
      ('Payments', 'Open the dues list'),
      ('Records and rankings', 'See all'),
    ]) {
      await _tap(tester, find.text(row));
      expect(find.text(words), findsOneWidget, reason: row);
      await tester.pageBack();
      await settle(tester);
    }
  });

  testWidgets('A row still opens when its number can\'t be read', (
    tester,
  ) async {
    functions['club_attendance_summary'] = Exception();
    await _show(tester, const Size(390, 900));
    expect(find.text('See who is training'), findsOneWidget);
    await _tap(tester, find.text('Attendance'));
    expect(find.text('Try again'), findsOneWidget);
  });

  group('Records and rankings', () {
    const page = 'Records and rankings';
    int asked(String name) => called.where((c) => c == name).length;

    testWidgets('phone: swipe between cards, each loads when opened', (
      tester,
    ) async {
      await _show(tester, const Size(390, 900));
      calls.clear();
      await _tap(tester, find.text(page));
      expect(called, contains('team_records'));
      expect(called, isNot(contains('team_relay_records')));
      expect(called, isNot(contains('club_best_times')));
      expect(called, isNot(contains('season_attendance_leaderboard')));

      // Starting on the times: the swipe changes the card, not the event.
      Future<void> swipe(double by) async {
        await tester.flingFrom(const Offset(200, 450), Offset(by, 0), 1500);
        await settle(tester);
        expect(tester.takeException(), isNull);
      }

      await swipe(-300);
      expect(find.byType(TeamRankingsCard).hitTestable(), findsOneWidget);
      expect(asked('club_best_times'), 1);
      expect(called, isNot(contains('season_attendance_leaderboard')));
      await swipe(-300);
      expect(find.byType(LeaderboardsCard).hitTestable(), findsOneWidget);
      expect(asked('season_attendance_leaderboard'), 1);

      // And back, without loading again.
      await swipe(300);
      await swipe(300);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(asked('team_records'), 1);
      expect(asked('club_best_times'), 1);
    });

    testWidgets('phone: the arrows change the event', (tester) async {
      await _showPage(tester, const Size(390, 900), page);
      await _tap(tester, find.byTooltip('Next event'));
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('100 Free'), findsOneWidget);
    });

    testWidgets('relays: same card, loaded once, picks are kept', (
      tester,
    ) async {
      await _showPage(tester, const Size(390, 900), page);
      await _tap(tester, find.byTooltip('Next event'));
      await _tap(tester, find.text('Relays'));
      expect(find.text('No LCM relays here yet.'), findsOneWidget);
      expect(find.text('Hall of Fame'), findsNWidgets(2)); // and its tab
      await _tap(tester, find.text('Individual'));
      expect(find.text('2 / 2'), findsOneWidget);
      await _tap(tester, find.text('Relays'));
      expect(asked('team_relay_records'), 1);
      expect(asked('team_records'), 1);
    });

    testWidgets('computer: all three side by side, swiping changes the event', (
      tester,
    ) async {
      await _showPage(tester, const Size(1366, 768), 'Hall of Fame');
      final tops = {
        for (final card in [HallOfFameCard, TeamRankingsCard, LeaderboardsCard])
          tester.getTopLeft(find.byType(card)).dy,
      };
      expect(tops, hasLength(1));
      expect(find.byType(Tab), findsNothing);
      await tester.fling(
        find.byType(PageView).first,
        const Offset(-300, 0),
        1500,
      );
      await settle(tester);
      expect(find.text('2 / 2'), findsOneWidget);
    });

    testWidgets('pulling down loads the card again', (tester) async {
      await _showPage(tester, const Size(390, 1000), page);
      await tester.flingFrom(
        const Offset(200, 200),
        const Offset(0, 400),
        1500,
      );
      await settle(tester);
      await settle(tester);
      expect(asked('team_records'), 2);
    });
  });

  testWidgets('Taking attendance updates the Today card', (tester) async {
    functions['club_attendance_overview'] = [_session('Juniors 1', 3, 0)];
    await _show(tester, const Size(390, 900));
    // Without scrolling.
    expect(find.text('Take attendance').hitTestable(), findsOneWidget);
    functions['club_attendance_overview'] = [
      _session('Juniors 1', 3, 0, marked: 20),
    ];
    await _tap(tester, find.text('Take attendance'));
    Navigator.of(tester.element(find.byType(AttendanceScreen))).pop(true);
    await settle(tester);
    expect(find.text('Taken, 20 marked'), findsOneWidget);
    expect(find.textContaining('not taken', findRichText: true), findsNothing);
  });

  testWidgets('Some taken, some not: the row says which one is left', (
    tester,
  ) async {
    functions['club_attendance_overview'] = [
      _session('Seniors', 5, 0, marked: 18),
      _session('Juniors 1', 3, 0, end: '00:00:00'),
    ];
    await _show(tester, const Size(390, 900));
    expect(find.text('Not taken'), findsOneWidget);
    expect(find.textContaining('1 not taken', findRichText: true), findsOne);
  });

  for (final width in [320.0, 402.0, 1440.0]) {
    testWidgets('The status is under the time on every row, $width wide', (
      tester,
    ) async {
      functions['club_attendance_overview'] = [
        _session('Seniors', 5, 0, marked: 9),
        _session('Developmental Group 2', 3, 0, marked: 27),
        _session('Juniors 1', 4, 0, start: '23:59:00'),
        _session('Devs 1', 2, 0, status: 'cancelled'),
      ];
      await _show(tester, Size(width, 5000));
      final left = tester
          .getTopLeft(
            find.descendant(
              of: find.byType(SessionAttendanceTile),
              matching: find.text('Seniors'),
            ),
          )
          .dx;
      for (final (group, status) in [
        ('Seniors', find.text('Taken, 9 marked')),
        ('Developmental Group 2', find.text('Taken, 27 marked')),
        ('Devs 1', find.textContaining('Cancelled')),
      ]) {
        final tile = find.widgetWithText(SessionAttendanceTile, group);
        final name = find.descendant(of: tile, matching: find.text(group));
        expect(tester.getTopLeft(name).dx, left, reason: group);
        final under = tester.getRect(status);
        expect(under.top, greaterThan(tester.getRect(name).bottom + 10));
        // A tick is the only thing that may come before it.
        expect(under.left - left, lessThan(24), reason: group);
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('Hide names for the awards', () {
    // The switch saves to the club, like the real database.
    void saveable({bool hidden = false}) {
      tables['clubs'] = [
        {'leaderboard_names_hidden': hidden},
      ];
      functions['set_leaderboard_names_hidden'] = (Map<String, dynamic> sent) {
        tables['clubs'] = [
          {'leaderboard_names_hidden': sent['p_hidden']},
        ];
        return null;
      };
    }

    final onOff = find.widgetWithText(
      SwitchListTile,
      'Hide names for the awards',
    );
    bool isOn(WidgetTester tester) =>
        tester.widget<SwitchListTile>(onOff).value;
    Iterable<bool> blurred(WidgetTester tester) => tester
        .widgetList<LeaderboardLine>(find.byType(LeaderboardLine))
        .map((l) => l.blurred);

    testWidgets('the switch on the card hides and shows them', (tester) async {
      saveable();
      await _showLeaderboards(tester, size: const Size(360, 6000), text: 1.3);
      expect(isOn(tester), isFalse);
      expect(blurred(tester), everyElement(isFalse));

      await tester.tap(onOff);
      await settle(tester);
      expect(sent['set_leaderboard_names_hidden'], {
        'p_club_id': 'club',
        'p_hidden': true,
      });
      expect(isOn(tester), isTrue);
      expect(blurred(tester), everyElement(isTrue));

      // Tapping a name still reveals just that one.
      await tester.tap(find.byType(LeaderboardLine).first);
      await settle(tester);
      expect(blurred(tester).first, isFalse);

      await tester.tap(onOff);
      await settle(tester);
      expect(sent['set_leaderboard_names_hidden']!['p_hidden'], isFalse);
      expect(isOn(tester), isFalse);
      expect(blurred(tester), everyElement(isFalse));
      expect(tester.takeException(), isNull);
    });

    testWidgets('it stays as it was when saving fails', (tester) async {
      saveable();
      functions['set_leaderboard_names_hidden'] = Exception();
      await _showLeaderboards(tester);
      await tester.tap(onOff);
      await settle(tester);
      expect(isOn(tester), isFalse);
      expect(blurred(tester), everyElement(isFalse));
    });

    testWidgets('it is there before anyone is on the leaderboard', (
      tester,
    ) async {
      saveable();
      functions['season_attendance_leaderboard'] = <Object>[];
      await _showLeaderboards(tester);
      expect(onOff, findsOneWidget);
    });

    testWidgets('no switch inside Leaderboards, names still blurred', (
      tester,
    ) async {
      saveable(hidden: true);
      await _showLeaderboards(tester, size: const Size(360, 6000), text: 1.3);
      await tester.tap(find.text('See all'));
      await settle(tester);
      expect(find.byType(LeaderboardsScreen), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('Turn this off on the Team'), findsOneWidget);
      expect(blurred(tester), everyElement(isTrue));
      expect(tester.takeException(), isNull);
    });

    testWidgets('swimmers and parents get no switch', (tester) async {
      saveable(hidden: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: LeaderboardsCard(
                club: Membership(
                  clubId: 'club',
                  clubName: 'Bluefin',
                  clubStatus: 'approved',
                  role: 'swimmer',
                  canCreateGroups: false,
                  canMoveSwimmers: false,
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Names are hidden until the awards.'), findsOneWidget);
      expect(find.text('Hidden name'), findsWidgets);
      expect(find.textContaining('Turn this off'), findsNothing);
    });
  });

  testWidgets('The tutorial finds its cards on the new pages', (tester) async {
    tester.view.physicalSize = const Size(390, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final info = CoachTourInfo(club: _club);
    var checked = 0;
    for (final step in [
      for (final lesson in coachLessons(_club, canManageDues: true))
        ...lesson.steps,
    ]) {
      final at = step.at;
      if (at is! TourPage) continue;
      final page = at.make(info);
      if (page is! AttendancePage &&
          page is! MissedAttendancePage &&
          page is! PaymentsPage &&
          page is! RecordsPage) {
        continue;
      }
      await tester.pumpWidget(
        MaterialApp(key: UniqueKey(), theme: brandTheme(), home: page),
      );
      await settle(tester);
      final root = tester.element(find.byType(MaterialApp));
      expect(step.target!.find(root), isNotNull, reason: step.title);
      checked++;
    }
    expect(checked, 7);
  });

  testWidgets('The view-only club page keeps the attendance card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: const ClubViewScreen(
          clubId: 'club',
          clubName: 'Bluefin',
          clubStatus: 'approved',
        ),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Attendance summary'), findsOneWidget);
    expect(find.text('Hall of Fame'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(Card).first).dx, 16);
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
