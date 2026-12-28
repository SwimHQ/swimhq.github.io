import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/attendance_screen.dart';
import 'package:swimbase/screens/club_screen.dart';
import 'package:swimbase/screens/club_view_screen.dart';
import 'package:swimbase/screens/dues_screen.dart';
import 'package:swimbase/screens/leaderboards_screen.dart';
import 'package:swimbase/screens/team_bests_screen.dart';
import 'package:swimbase/screens/team_records_screen.dart';
import 'package:swimbase/screens/today_tab.dart';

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
  functions['dues_fee_types_get'] = [
    for (final (name, months) in [
      ('Varsity A', [_today.month % 12 + 1]),
      ('Varsity B', null),
      ('Non-Xavier', null),
    ])
      {
        'id': name,
        'name': name,
        'monthly_fee': 2000,
        'swimmers': 8,
        'charge_months': months,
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
          'Today', // first, because Juniors 1 isn't marked yet
          'Attendance summary',
          'Payment summary',
          'Individual events',
          'Relay events',
          'Leaderboards',
          'Upcoming training',
          'Attendance reminder',
        ])
          tester.getTopLeft(find.text(title)).dy,
      ];
      for (var i = 1; i < order.length; i++) {
        if (i == 2 && width >= 800) continue; // side by side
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

  for (final width in [320.0, 1200.0]) {
    testWidgets('A new club with nothing in it yet, $width wide', (
      tester,
    ) async {
      functions.updateAll((name, _) => <Object>[]);
      await _show(tester, Size(width, 4000), text: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No attendance taken'), findsOneWidget);
      expect(find.text('Payment summary'), findsNothing);
      expect(find.text('No training today.'), findsOneWidget);
      expect(find.text('No training in the next two weeks.'), findsOneWidget);
      expect(find.text('All caught up for the last 7 days.'), findsOneWidget);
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
      await _show(tester, const Size(360, 5000), text: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text(words), findsOneWidget);
      expect(find.text('Open the dues list'), findsOneWidget);
    });
  }

  testWidgets('Payment card: paid count for each fee', (tester) async {
    await _show(tester, const Size(360, 5000), text: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Paid by fee'), findsOneWidget);
    for (final words in [
      'Club fee',
      '30/40',
      'Non-Xavier',
      '18/32',
      'Varsity A',
      'Free in ${monthName(_today.month)}',
      'Varsity B',
      '4/8',
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
  });

  testWidgets('Payment card still shows when the fees can\'t be read', (
    tester,
  ) async {
    functions['dues_list'] = (Map<String, dynamic> _) =>
        throw const FormatException('no signal');
    await _show(tester, const Size(390, 5000));
    expect(tester.takeException(), isNull);
    expect(find.text('Payment summary'), findsOneWidget);
    expect(find.text('Paid by fee'), findsNothing);
  });

  testWidgets('Coaches who can\'t see payments don\'t get the card', (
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
    expect(find.text('Payment summary'), findsNothing);
    expect(called, isNot(contains('dues_list')));
    expect(find.text('Take attendance'), findsOneWidget);
  });

  group('Every button still goes where it did', () {
    Future<void> tapAndSettle(WidgetTester tester, Finder what) async {
      await tester.tap(what);
      await settle(tester);
      expect(tester.takeException(), isNull);
    }

    for (final (button, index, page) in [
      ('Open the dues list', 0, DuesScreen),
      ('See all', 0, TeamRecordsScreen),
      ('See all', 1, TeamBestsScreen),
      ('See all', 2, TeamRecordsScreen),
      ('See all', 3, LeaderboardsScreen),
      ('Take attendance', 0, AttendanceScreen),
      ('Taken, 18 marked', 0, AttendanceScreen),
    ]) {
      testWidgets('$button ($index)', (tester) async {
        await _show(tester, const Size(390, 5000));
        await tapAndSettle(tester, find.text(button).at(index));
        expect(find.byType(page), findsOneWidget);
      });
    }

    testWidgets('Reminder: open a group, then a session', (tester) async {
      await _show(tester, const Size(390, 5000));
      await tapAndSettle(tester, find.text('Juniors 2'));
      final sessions = find.descendant(
        of: find.byType(ReminderGroupTile),
        matching: find.byType(SessionAttendanceTile),
      );
      expect(sessions, findsNWidgets(2));
      await tapAndSettle(tester, sessions.last);
      expect(find.byType(AttendanceScreen), findsOneWidget);
    });

    testWidgets('A cancelled session doesn\'t open', (tester) async {
      await _show(tester, const Size(390, 5000));
      await tapAndSettle(
        tester,
        find.text('Cancelled: Pool closed for cleaning'),
      );
      expect(find.byType(AttendanceScreen), findsNothing);
    });

    testWidgets('See all swimmers and Late / Early-Up', (tester) async {
      await _show(tester, const Size(390, 5000));
      await tapAndSettle(tester, find.text('See all (2)'));
      expect(find.textContaining('Attendance, this month'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(
        tester,
        find.widgetWithText(TextButton, 'Late / Early-Up'),
      );
      expect(
        find.textContaining('Late / Early-Up, this month'),
        findsOneWidget,
      );
    });

    testWidgets('Months: earlier, later, but never past this one', (
      tester,
    ) async {
      await _show(tester, const Size(390, 5000));
      String asked() => calls
          .where((c) => c.name == 'club_attendance_summary')
          .map((c) => c.sent['p_from'] as String)
          .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      expect(asked(), dbDate(DateTime(_today.year, _today.month)));
      calls.clear();
      await tapAndSettle(tester, find.byTooltip('Earlier month'));
      expect(asked(), dbDate(DateTime(_today.year, _today.month - 1)));
      await tapAndSettle(tester, find.byTooltip('Later month'));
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

  testWidgets('Nothing loads, then Try again brings every card back', (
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
    expect(find.text('See all (2)'), findsOneWidget);
  });

  group('Today is first until attendance is taken', () {
    bool todayFirst(WidgetTester tester) =>
        tester.getTopLeft(find.text('Today')).dy <
        tester.getTopLeft(find.text('Attendance summary')).dy;

    for (final (name, sessions, first) in [
      (
        'one group is left',
        [_session('Seniors', 5, 0, marked: 18), _session('Juniors 1', 3, 0)],
        true,
      ),
      (
        'it has not started',
        [_session('Seniors', 5, 0, start: '23:59:00')],
        true,
      ),
      ('all are taken', [_session('Seniors', 5, 0, marked: 18)], false),
      (
        'the only one left is cancelled',
        [
          _session('Seniors', 5, 0, marked: 18),
          _session('Devs 1', 2, 0, status: 'cancelled'),
        ],
        false,
      ),
      (
        'the only one left has no swimmers',
        [
          {..._session('Seniors', 5, 0), 'swimmers': 0},
        ],
        false,
      ),
      ('only another day is left', [_session('Seniors', 5, -1)], false),
      ('there is no training', <Map<String, dynamic>>[], false),
    ]) {
      testWidgets('$name: ${first ? 'first' : 'usual place'}', (tester) async {
        functions['club_attendance_overview'] = sessions;
        await _show(tester, const Size(390, 5000));
        expect(todayFirst(tester), first);
        expect(find.text('Today'), findsOneWidget);
      });
    }

    testWidgets('it moves back when the last one is marked, and the picked '
        'week stays', (tester) async {
      functions['club_attendance_overview'] = [_session('Juniors 1', 3, 0)];
      await _show(tester, const Size(390, 900));
      // The first thing on the screen, without scrolling.
      expect(find.text('Take attendance').hitTestable(), findsOneWidget);
      expect(todayFirst(tester), isTrue);
      tester.view.physicalSize = const Size(390, 5000);
      await settle(tester);
      await tester.tap(find.text('Week'));
      await settle(tester);
      expect(find.byTooltip('Earlier month'), findsNothing);

      functions['club_attendance_overview'] = [
        _session('Juniors 1', 3, 0, marked: 20),
      ];
      await tester.tap(find.text('Take attendance'));
      await settle(tester);
      Navigator.of(tester.element(find.byType(AttendanceScreen))).pop(true);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(todayFirst(tester), isFalse);
      expect(find.text('Taken, 20 marked'), findsOneWidget);
      expect(find.byTooltip('Earlier month'), findsNothing);
    });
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
        ('Juniors 1', find.text('Starts 11:59 PM')),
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
      await _show(tester, const Size(360, 6000), text: 1.3);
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
      await _show(tester, const Size(390, 6000));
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
      await _show(tester, const Size(390, 6000));
      expect(onOff, findsOneWidget);
    });

    testWidgets('no switch inside Leaderboards, names still blurred', (
      tester,
    ) async {
      saveable(hidden: true);
      await _show(tester, const Size(360, 6000), text: 1.3);
      await tester.tap(find.text('See all').at(3));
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
