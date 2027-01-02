import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/screens/race_pace_screen.dart';
import 'package:swimbase/screens/warm_up_screen.dart';
import 'package:swimbase/widgets/cant_make_it.dart';
import 'package:swimbase/widgets/home_overview.dart';

import 'support/pretend_supabase.dart';
import 'support/sample_warm_up.dart';

// What parents and swimmers can do on their pages, checked by what the app
// sends to the server and by what they can read. All names are made up.

final _today = dateOnly();
DateTime _day(int n) => DateTime(_today.year, _today.month, _today.day + n);

Map<String, dynamic> _row(
  String id,
  String first, {
  bool login = false,
  bool left = false,
  String? group = 'g',
}) => {
  'id': id,
  'first_name': first,
  'last_name': 'Aquino',
  'birth_date': '2014-05-03',
  'gender': 'male',
  'current_group_id': group,
  'user_id': login ? 'user-1' : null,
  'status': left ? 'left' : 'active',
};

Map<String, dynamic> _session(String id, int day) => {
  'session_id': id,
  'session_date': dbDate(_day(day)),
  'group_id': 'g',
  'group_name': 'Juniors 1',
  'status': 'scheduled',
  'start_time': '16:00:00',
  'end_time': '17:30:00',
  'label': 'PM',
  'venue': 'Main pool',
  'session_notes': 'Bring fins',
};

Map<String, dynamic> _event(String id, String title, int day) => {
  'event_id': id,
  'title': title,
  'kind': 'meet',
  'start_date': dbDate(_day(day)),
  'end_date': dbDate(_day(day)),
  'venue': 'City Aquatic Center',
};

Map<String, dynamic> _mark(int i, String status) => {
  'session_id': 'past$i',
  'session_date': dbDate(_today),
  'start_time': '05:0$i:00',
  'end_time': '06:00:00',
  'group_name': 'Juniors 1',
  'status': status,
};

Future<void> _show(
  WidgetTester tester,
  String role, {
  List<Swimmer>? preview,
}) async {
  tester.view.physicalSize = const Size(700, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() => pretendSignIn({'account_type': role}));
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: FamilyScreen(
        club: Membership.fromRow({
          'role': role,
          'clubs': {'id': 'club', 'name': 'Sample Club', 'status': 'approved'},
        }),
        previewSwimmers: preview,
        previewName: preview == null ? null : 'Someone',
      ),
    ),
  );
  await settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await settle(tester);
}

Future<void> _tab(WidgetTester tester, String name) =>
    _tap(tester, find.text(name).last);

/// The names of the calls that change something.
List<String> get _changes => [
  for (final name in called)
    if (const [
      'report_absence',
      'cancel_absence',
      'update_child_details',
      'save_swim_goal',
      'delete_swim_goal',
      'save_unofficial_time',
      'give_high_five',
    ].contains(name))
      name,
];

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    tables['swimmers'] = [_row('a', 'Finn'), _row('b', 'Coral')];
    tables['parent_links'] = [
      {'swimmer_id': 'a'},
      {'swimmer_id': 'b'},
    ];
    tables['groups'] = [
      {'id': 'g', 'name': 'Juniors 1', 'level': 3, 'colour': 'yellow'},
    ];
    tables['group_coaches'] = [
      {'user_id': 'c1'},
      {'user_id': 'c2'},
    ];
    tables['profiles'] = [
      {'id': 'c1', 'full_name': 'Ana Reyes', 'nickname': null},
      {'id': 'c2', 'full_name': 'Ben Cruz', 'nickname': 'Benny'},
    ];
    functions['swimmer_schedule'] = (Map<String, dynamic> body) => [
      _session('s1', 1),
      _session('s2', 2),
    ];
    functions['swimmer_events'] = [_event('cup', 'Sample Cup', 9)];
    functions['swimmer_meet_swims'] = <Object>[];
    functions['child_dues_status'] = <Object>[];
    functions['swimmer_standard_cuts'] = <Object>[];
    functions['season_attendance_leaderboard'] = <Object>[];
    functions['season_improvement_leaderboard'] = <Object>[];
    functions['club_new_bests'] = <Object>[];
    functions['swimmer_attendance'] = [
      _mark(0, 'present'),
      _mark(1, 'late'),
      _mark(2, 'early_up'),
      _mark(3, 'dnf'),
      _mark(4, 'excused'),
    ];
  });

  void one({bool login = false, bool left = false, String? group = 'g'}) {
    tables['swimmers'] = [
      _row('a', 'Finn', login: login, left: left, group: group),
    ];
    tables['parent_links'] = [
      {'swimmer_id': 'a'},
    ];
  }

  for (final preview in [false, true]) {
    testWidgets('children go by group level, highest first'
        '${preview ? ' (View as)' : ''}', (tester) async {
      final rows = [
        _row('a', 'Coral', group: 'low'),
        _row('b', 'Dory', group: null),
        _row('c', 'Finn', group: 'high'),
        _row('d', 'Marina', group: 'g'),
      ];
      tables['swimmers'] = rows;
      tables['parent_links'] = [
        for (final r in rows) {'swimmer_id': r['id']},
      ];
      tables['groups'] = [
        {'id': 'low', 'name': 'Devs 2', 'level': 2},
        {'id': 'g', 'name': 'Juniors 1', 'level': 3},
        {'id': 'high', 'name': 'Juniors 2', 'level': 5},
      ];
      await _show(
        tester,
        'parent',
        preview: preview ? [for (final r in rows) Swimmer.fromRow(r)] : null,
      );
      // The name buttons, and the rows of the Next training card.
      final buttons = [
        for (final n in ['Finn', 'Marina', 'Coral', 'Dory'])
          tester.getTopLeft(find.text(n).first).dx,
      ];
      expect(buttons, [...buttons]..sort());
      expect(buttons.toSet(), hasLength(4));
      final lines = [
        for (final n in ['Finn', 'Marina', 'Coral', 'Dory'])
          tester.getTopLeft(find.text(n).at(1)).dy,
      ];
      expect(lines, [...lines]..sort());
      expect(lines.toSet(), hasLength(4));
    });
  }

  testWidgets('A parent says who can\'t make it, from All', (tester) async {
    await _show(tester, 'parent');
    for (final tab in ['Home', 'Schedule']) {
      calls.clear();
      await _tab(tester, tab);
      await _tap(tester, find.text('Can\'t make it'));
      final rows = find.descendant(
        of: find.byType(CantMakeItSheet),
        matching: find.byType(CheckboxListTile),
      );
      expect(rows, findsNWidgets(4));
      await _tap(
        tester,
        find.descendant(of: rows, matching: find.textContaining('Coral')).first,
      );
      await _tap(tester, find.text('School'));
      await tester.enterText(find.byType(TextField), 'Exam');
      await _tap(tester, find.text('Tell the coaches'));
      expect(_changes, ['report_absence']);
      expect(sent['report_absence'], {
        'p_swimmer_id': 'b',
        'p_session_ids': ['s1'],
        'p_reason': 'school',
        'p_note': 'Exam',
      });
    }
  });

  testWidgets('Parents read why, under the day it is about', (tester) async {
    tables['absence_notices'] = [
      {'session_id': 's1', 'reason': 'school', 'note': 'Exam until 5 PM'},
      {'session_id': 's2', 'reason': 'medical', 'note': null},
    ];
    // On the days of this week, whatever day the test runs.
    final monday = weekStart(_today);
    functions['swimmer_schedule'] = [
      for (var i = 0; i < 3; i++)
        {
          ..._session('s$i', 0),
          'session_date': dbDate(
            DateTime(monday.year, monday.month, monday.day + i),
          ),
        },
    ];
    functions['swimmer_attendance'] = <Object>[];
    final tuesday = DateTime(monday.year, monday.month, monday.day + 1);
    // Both children on All, then one child's own page.
    for (final only in [false, true]) {
      if (only) one();
      await tester.pumpWidget(const SizedBox());
      await _show(tester, 'parent');
      final n = only ? 1 : 2;
      expect(find.text('School'), findsNWidgets(n));
      expect(find.text('Medical'), findsNWidgets(n));
      expect(
        find.text(
          'Can\'t make it ${formatDayShort(tuesday)}, '
          '4:00-5:30 PM: School - Exam until 5 PM',
          findRichText: true,
        ),
        findsNWidgets(n),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('A swimmer takes it back, on Home and on Schedule', (
    tester,
  ) async {
    one(login: true);
    tables['absence_notices'] = [
      {'session_id': 's1', 'reason': 'medical', 'note': 'Fever'},
    ];
    await _show(tester, 'swimmer');
    for (final tab in ['Home', 'Schedule']) {
      calls.clear();
      await _tab(tester, tab);
      expect(
        find.textContaining('Can\'t make it (Medical): Fever'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Undo'));
      expect(sent['cancel_absence'], {
        'p_swimmer_id': 'a',
        'p_session_id': 's1',
      });
    }
  });

  testWidgets('A report or Undo on one tab shows on the other too', (
    tester,
  ) async {
    one(login: true);
    tables['absence_notices'] = [];
    functions['report_absence'] = (Map<String, dynamic> body) {
      tables['absence_notices'] = [
        for (final id in body['p_session_ids'] as List)
          {'session_id': id, 'reason': body['p_reason'], 'note': null},
      ];
    };
    functions['cancel_absence'] = (Map<String, dynamic> body) {
      tables['absence_notices'] = [];
    };
    final told = find.textContaining('Can\'t make it (Family)');
    await _show(tester, 'swimmer');
    await _tab(tester, 'Schedule');
    await _tab(tester, 'Home');
    // Home ticks the next training itself.
    await _tap(tester, find.text('Can\'t make it'));
    await _tap(tester, find.text('Family'));
    await _tap(tester, find.text('Tell the coaches'));
    expect(told, findsOneWidget);
    await _tab(tester, 'Schedule');
    expect(told, findsOneWidget);
    await _tap(tester, find.text('Undo'));
    expect(told, findsNothing);
    await _tab(tester, 'Home');
    expect(told, findsNothing);
    expect(find.text('Can\'t make it'), findsOneWidget);
  });

  testWidgets('What a parent reads and changes on their child\'s Home', (
    tester,
  ) async {
    one();
    functions['child_dues_status'] = [
      {
        'month': '2026-12-01',
        'due_date': '2026-12-05',
        'monthly_fee': 3000,
        'paid': true,
      },
    ];
    await _show(tester, 'parent');
    for (final words in [
      'Finn Aquino',
      'Juniors 1 with Coach Ana and Coach Benny',
      'PM  ·  Main pool  ·  Bring fins',
      'Sample Cup',
      'Monthly dues: Paid for December',
      'Finn has no login yet',
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    await _tap(tester, find.text('Edit'));
    await tester.enterText(find.byType(TextField).first, 'Finnley');
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(sent['update_child_details'], {
      'p_swimmer_id': 'a',
      'p_first_name': 'Finnley',
      'p_last_name': 'Aquino',
      'p_birth_date': '2014-05-03',
    });
    calls.clear();
    await _tap(tester, find.text('Make login link'));
    expect(sent.values.any((s) => s['p_swimmer_id'] == 'a'), isTrue);
  });

  for (final (dues, words) in [
    ({'monthly_fee': 0, 'paid': false}, 'Monthly dues: Free'),
    (
      {'monthly_fee': 0, 'paid': false, 'care_of': 'Reef'},
      'Monthly dues: Care of Reef',
    ),
    ({'monthly_fee': 3000, 'paid': false}, '₱3,000 dues not paid for Finn'),
  ]) {
    testWidgets('Dues: $words', (tester) async {
      one(login: true);
      functions['child_dues_status'] = [
        {'month': '2026-11-01', 'due_date': dbDate(_day(-9)), ...dues},
      ];
      await _show(tester, 'parent');
      expect(find.text(words), findsOneWidget);
      expect(find.text('Make login link'), findsNothing);
    });
  }

  testWidgets('A group without a coach, and no group at all', (tester) async {
    one(login: true);
    tables['group_coaches'] = [];
    await _show(tester, 'swimmer');
    expect(find.text('Juniors 1  ·  No coach assigned yet'), findsOneWidget);
    one(login: true, group: null);
    await tester.pumpWidget(const SizedBox());
    await _show(tester, 'swimmer');
    expect(find.text('No group yet'), findsOneWidget);
  });

  testWidgets('Every kind of mark is still counted by name', (tester) async {
    one(login: true);
    await _show(tester, 'swimmer');
    await _tab(tester, 'Schedule');
    expect(find.text('1 Late, 1 Early-Up, 1 Did not finish'), findsOneWidget);
    // Coaches' notes and the place stay on each session.
    expect(find.text('Main pool  ·  Bring fins'), findsNWidgets(2));
    await _tap(tester, find.text('How it counts'));
    expect(find.textContaining('Competition counts as present'), findsWidgets);
  });

  testWidgets('Children at different meets each keep their own', (
    tester,
  ) async {
    functions['swimmer_events'] = (Map<String, dynamic> body) => [
      if (body['p_swimmer_id'] == 'a')
        _event('cup', 'Sample Cup', 9)
      else
        _event('open', 'Sample Open', 5),
    ];
    functions['swimmer_meet_swims'] = (Map<String, dynamic> body) => [
      if (body['p_swimmer_id'] == 'a')
        {
          'event_id': 'cup',
          'title': 'Sample Cup',
          'event_number': '12',
          'race': '50 Free',
          'heat': 6,
          'lane': 5,
        },
    ];
    await _show(tester, 'parent');
    expect(find.text('Next meet'), findsOneWidget);
    expect(find.text('Sample Open'), findsOneWidget);
    expect(find.text('#12 50 Free', findRichText: true), findsOneWidget);
    // Soonest first.
    expect(
      tester.getTopLeft(find.text('Sample Open')).dy,
      lessThan(tester.getTopLeft(find.text('Sample Cup')).dy),
    );
  });

  void three() {
    tables['swimmers'] = [
      _row('a', 'Finn'),
      _row('b', 'Coral'),
      _row('c', 'Reef'),
    ];
    tables['parent_links'] = [
      for (final id in ['a', 'b', 'c']) {'swimmer_id': id},
    ];
  }

  Finder inMeetCard(String words) => find.descendant(
    of: find.byType(NextMeetCard),
    matching: find.text(words),
  );

  testWidgets('Three children: every name is on the Next meet card', (
    tester,
  ) async {
    three();
    functions['swimmer_events'] = (Map<String, dynamic> body) => [
      if (body['p_swimmer_id'] == 'a') _event('cup', 'Sample Cup', 9),
    ];
    await _show(tester, 'parent');
    expect(find.byType(NextMeetCard), findsOneWidget);
    expect(inMeetCard('Finn'), findsOneWidget);
    expect(inMeetCard('Coral and Reef'), findsOneWidget);
    expect(inMeetCard('No meet coming up'), findsOneWidget);
    // Each child's meet is right under their name.
    double top(String words) => tester.getTopLeft(inMeetCard(words)).dy;
    expect(top('Finn'), lessThan(top('Sample Cup')));
    expect(top('Sample Cup'), lessThan(top('Coral and Reef')));
    expect(top('Coral and Reef'), lessThan(top('No meet coming up')));

    await _tab(tester, 'Schedule');
    expect(find.textContaining('For Finn'), findsOneWidget);
  });

  testWidgets('Three children at the same meet, or at none, are all named', (
    tester,
  ) async {
    three();
    functions['swimmer_events'] = [_event('cup', 'Sample Cup', 9)];
    await _show(tester, 'parent');
    expect(inMeetCard('Coral, Finn and Reef'), findsOneWidget);
    expect(inMeetCard('Sample Cup'), findsOneWidget);
    await _tab(tester, 'Schedule');
    expect(find.textContaining('For Coral, Finn and Reef'), findsOneWidget);

    functions['swimmer_events'] = <Object>[];
    await tester.pumpWidget(const SizedBox());
    await _show(tester, 'parent');
    expect(inMeetCard('Coral, Finn and Reef'), findsOneWidget);
    expect(inMeetCard('No meet coming up'), findsOneWidget);
  });

  testWidgets('Parents join a meet on the web page the coach linked', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final opened = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url'] as String);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final join = find.text('Join this meet');

    // Two children at two meets: each button opens its own page.
    functions['swimmer_events'] = (Map<String, dynamic> body) => [
      body['p_swimmer_id'] == 'a'
          ? {..._event('cup', 'Cup', 9), 'link': 'https://example.com/boys'}
          : {
              ..._event('open', 'Open', 10),
              'link': 'https://example.com/girls',
            },
    ];
    await _show(tester, 'parent');
    expect(join, findsNWidgets(2));
    await _tap(tester, join.last);
    await _tap(tester, join.first);
    expect(opened, ['https://example.com/girls', 'https://example.com/boys']);

    // One child's own page has it too.
    tables['parent_links'] = [
      {'swimmer_id': 'a'},
    ];
    tables['swimmers'] = [_row('a', 'Finn')];
    await tester.pumpWidget(const SizedBox());
    await _show(tester, 'parent');
    expect(join, findsOneWidget);

    // No button without a link, or with one that is not a web address.
    for (final link in [null, 'javascript:alert(1)', 'https://']) {
      functions['swimmer_events'] = [
        {..._event('cup', 'Cup', 9), 'link': link},
      ];
      await tester.pumpWidget(const SizedBox());
      await _show(tester, 'parent');
      expect(find.text('Meet details'), findsOneWidget);
      expect(join, findsNothing);
    }
  });

  testWidgets('Join this meet goes away for children already going', (
    tester,
  ) async {
    functions['swimmer_events'] = [
      {
        ..._event('cup', 'Cup', 9),
        'link': 'https://example.com/cup',
        'sign_up_by': '2000-01-07',
      },
    ];
    final join = find.textContaining('Join this meet');
    Future<void> show(
      List<String> ticked, {
      List<String> swims = const [],
    }) async {
      functions['swimmer_going_to'] = (Map<String, dynamic> body) => [
        {'event_id': 'another'},
        if (ticked.contains(body['p_swimmer_id'])) {'event_id': 'cup'},
      ];
      functions['swimmer_meet_swims'] = (Map<String, dynamic> body) => [
        if (swims.contains(body['p_swimmer_id']))
          {'event_id': 'cup', 'title': 'Cup', 'race': '50 Free'},
      ];
      await tester.pumpWidget(const SizedBox());
      await _show(tester, 'parent');
      expect(find.text('Meet details'), findsOneWidget);
    }

    await show([]);
    expect(find.text('Join this meet'), findsOneWidget);
    final deadline = find.text('Sign-up closed Fri 7 Jan');
    expect(deadline, findsOneWidget);
    // One is ticked: the button says who it is still for.
    await show(['a']);
    expect(join, findsOneWidget);
    expect(find.text('Join this meet for Coral'), findsOneWidget);
    // Being in the heats counts as going too.
    await show(['a'], swims: ['b']);
    expect(join, findsNothing);
    await show(['a', 'b']);
    expect(join, findsNothing);
    expect(deadline, findsNothing);

    // The SQL update hasn't been run: parents can still join.
    functions['swimmer_going_to'] = Exception();
    await tester.pumpWidget(const SizedBox());
    await _show(tester, 'parent');
    expect(find.text('Join this meet'), findsOneWidget);
  });

  testWidgets('Swimmers can join a meet until they are going', (tester) async {
    one(login: true);
    functions['swimmer_events'] = [
      {..._event('cup', 'Cup', 9), 'link': 'https://example.com/cup'},
    ];
    await _show(tester, 'swimmer');
    expect(find.text('Join this meet'), findsOneWidget);

    functions['swimmer_going_to'] = [
      {'event_id': 'cup'},
    ];
    await tester.pumpWidget(const SizedBox());
    await _show(tester, 'swimmer');
    expect(find.text('Meet details'), findsOneWidget);
    expect(find.text('Join this meet'), findsNothing);
  });

  testWidgets('Heats at a meet that already started keep its name', (
    tester,
  ) async {
    one(login: true);
    functions['swimmer_events'] = <Object>[];
    functions['swimmer_meet_swims'] = [
      {
        'event_id': 'now',
        'title': 'Sample Finals',
        'event_number': '7',
        'race': '100 Fly',
        'heat': 2,
        'lane': 3,
      },
    ];
    await _show(tester, 'swimmer');
    expect(find.text('Sample Finals'), findsOneWidget);
    expect(find.text('#7 100 Fly', findRichText: true), findsOneWidget);
    expect(find.text('No meet coming up'), findsOneWidget);
  });

  testWidgets('One child that can\'t be read doesn\'t hide the other', (
    tester,
  ) async {
    functions['swimmer_schedule'] = (Map<String, dynamic> body) =>
        body['p_swimmer_id'] == 'a' ? Exception() : [_session('s1', 1)];
    await _show(tester, 'parent');
    expect(find.text('Coral Aquino'), findsOneWidget);
    expect(find.text('Finn Aquino'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    functions['swimmer_schedule'] = [_session('s1', 1)];
    await _tap(tester, find.text('Try again'));
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Open Finn\'s page'), findsOneWidget);
  });

  testWidgets('Events open their details and can go in a calendar', (
    tester,
  ) async {
    one(login: true);
    await _show(tester, 'swimmer');
    await _tap(tester, find.text('Meet details'));
    expect(find.text('Open in Maps'), findsOneWidget);
    expect(find.text('Add to my calendar'), findsWidgets);
    await tester.tapAt(const Offset(350, 10));
    await settle(tester);
    await _tab(tester, 'Schedule');
    expect(find.text('Meet  ·  City Aquatic Center'), findsOneWidget);
    await _tap(tester, find.text('Sample Cup').last);
    expect(find.text('Open in Maps'), findsOneWidget);
  });

  testWidgets('Goals, unofficial times, race pace and the warm-up', (
    tester,
  ) async {
    one(login: true);
    tables['swim_results'] = [
      for (final (i, time) in [3300, 3140].indexed)
        {
          'id': 'r$i',
          'swimmer_id': 'a',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 50,
          'time_cs': time,
          'meet_name': 'Sample Cup',
          'swim_date': dbDate(_day(-90 + i * 88)),
        },
    ];
    tables['swim_goals'] = [
      {
        'course': 'lcm',
        'stroke': 'free',
        'distance': 50,
        'target_cs': 3090,
        'start_cs': 3300,
      },
    ];
    await _show(tester, 'swimmer');
    await _tap(tester, find.text('Race pace'));
    expect(find.byType(RacePaceScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    saveSampleWarmUp();
    await _tap(tester, find.byIcon(Icons.directions_run));
    expect(find.byType(WarmUpScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);

    await _tap(tester, find.text('All best times'));
    expect(
      find.textContaining('New = best time set in the last 30 days.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('See every swim (2)'));
    expect(find.textContaining('(PB)'), findsOneWidget);
    expect(find.textContaining('33.00'), findsWidgets);
    await tester.pageBack();
    await settle(tester);

    await _tap(tester, find.text('30.90'));
    await tester.enterText(find.byType(TextField), '30.50');
    await tester.pump();
    await _tap(tester, find.text('Save goal'));
    expect(sent['save_swim_goal'], {
      'p_swimmer_id': 'a',
      'p_course': 'lcm',
      'p_stroke': 'free',
      'p_distance': 50,
      'p_target_cs': 3050,
    });
    await _tap(tester, find.text('30.90'));
    await _tap(tester, find.text('Remove this goal'));
    expect(_changes.last, 'delete_swim_goal');
    await _tap(tester, find.text('Set a goal'));
    expect(find.text('Save goal'), findsOneWidget);
  });

  testWidgets('A parent can add an unofficial time', (tester) async {
    one(login: true);
    await _show(tester, 'parent');
    await _tab(tester, 'Times');
    await _tap(tester, find.text('Add an unofficial time'));
    expect(find.text('Meet'), findsWidgets);
    // Race pace is for the swimmer and the coaches.
    expect(find.text('Race pace'), findsNothing);
  });

  testWidgets('A swimmer who left still sees their times, and only those', (
    tester,
  ) async {
    one(login: true, left: true);
    await _show(tester, 'swimmer');
    expect(find.textContaining('You have left this club'), findsOneWidget);
    expect(find.text('Your personal bests'), findsOneWidget);
    expect(find.byType(FamilyTabBar), findsNothing);
    expect(find.text('Next training'), findsNothing);
  });

  testWidgets('The owner\'s preview changes nothing', (tester) async {
    await _show(
      tester,
      'parent',
      preview: [Swimmer.fromRow(_row('a', 'Finn'))],
    );
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Make login link'), findsNothing);
    expect(called, isNot(contains('child_dues_status')));
    await _tap(tester, find.text('Can\'t make it'));
    await _tap(tester, find.text('Family'));
    await _tap(tester, find.text('Tell the coaches'));
    expect(_changes, isEmpty);
    expect(find.textContaining('Preview only'), findsOneWidget);
  });
}
