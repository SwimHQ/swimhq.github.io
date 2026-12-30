import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/today_tab.dart';
import 'package:swimbase/widgets/dashboard_cards.dart';
import 'package:swimbase/widgets/place_badge.dart';

Swimmer swimmer(String id, String gender, DateTime birth) => Swimmer(
  id: id,
  firstName: id,
  lastName: 'X',
  birthDate: birth,
  gender: gender,
);

SwimResult swim(String id, String swimmer, String stroke, int d, int cs) =>
    SwimResult(
      id: id,
      swimmerId: swimmer,
      course: 'lcm',
      stroke: stroke,
      distance: d,
      timeCs: cs,
      meetName: 'Meet',
      date: DateTime(2026, 6, 1),
    );

SessionOverview session(
  String group,
  int level,
  DateTime date,
  int start, {
  bool cancelled = false,
  int marked = 0,
}) => SessionOverview(
  sessionId: '$group-$date-$start',
  groupId: group,
  groupName: group,
  groupLevel: level,
  date: date,
  start: start,
  end: start + 60,
  marked: marked,
  swimmers: 5,
  cancelled: cancelled,
);

void main() {
  final today = DateTime(2026, 11, 29);

  test('Team Rankings cards: top 5 per event, by gender and age group', () {
    final swimmers = [
      swimmer('ana', 'female', DateTime(2014, 1, 1)), // 12
      swimmer('bea', 'female', DateTime(2014, 5, 1)), // 12
      swimmer('cy', 'female', DateTime(2010, 1, 1)), // 16
      swimmer('dee', 'female', DateTime(2014, 2, 1)), // 12
      swimmer('eva', 'female', DateTime(2014, 3, 1)), // 12
      swimmer('fay', 'female', DateTime(2010, 3, 1)), // 16
      swimmer('gia', 'female', DateTime(2010, 4, 1)), // 16
      swimmer('eli', 'male', DateTime(2014, 1, 1)),
    ];
    final results = [
      swim('1', 'ana', 'free', 50, 3000),
      swim('2', 'bea', 'free', 50, 3100),
      swim('3', 'cy', 'free', 50, 2900),
      swim('4', 'dee', 'free', 50, 3100),
      swim('5', 'eva', 'free', 50, 3300),
      swim('6', 'eli', 'free', 50, 2800),
      swim('7', 'eli', 'back', 50, 3500),
      swim('8', 'fay', 'free', 50, 3400),
      swim('9', 'gia', 'free', 50, 3500), // 6th
    ];
    final all = teamBestsByEvent(
      results,
      swimmers,
      course: 'lcm',
      gender: 'female',
      today: today,
    );
    expect(all.single.$1.label, '50 Free');
    expect(all.single.$2.map((t) => '${t.place} ${t.swimmer.id}'), [
      '1 cy',
      '2 ana',
      '3 bea',
      '3 dee',
      '4 eva',
      '5 fay',
    ]);
    final elevenTwelve = teamBestsByEvent(
      results,
      swimmers,
      course: 'lcm',
      gender: 'female',
      ageGroup: 1, // 11-12
      today: today,
    );
    expect(elevenTwelve.single.$2.first.swimmer.id, 'ana');
    expect(
      teamBestsByEvent(
        results,
        swimmers,
        course: 'lcm',
        gender: 'male',
      ).map((p) => p.$1.label),
      ['50 Free', '50 Back'],
    );
  });

  test('upcoming training: the next 2 after today, not cancelled', () {
    final list = upcomingSessions([
      session('Gold', 3, today, 1000),
      session('Gold', 3, DateTime(2026, 12, 2), 300),
      session('Silver', 2, DateTime(2026, 11, 30), 900),
      session('Gold', 3, DateTime(2026, 11, 30), 300, cancelled: true),
      session('Silver', 2, DateTime(2026, 12, 1), 300),
    ], today: today);
    expect(list.map((s) => '${s.groupName} ${s.date.day}'), [
      'Silver 30',
      'Silver 1',
    ]);
  });

  test('attendance reminder is grouped by group, highest group first', () {
    final now = DateTime(2026, 11, 29, 20);
    final groups = needsAttendanceByGroup([
      session('Bronze', 1, DateTime(2026, 11, 27), 300),
      session('Gold', 3, DateTime(2026, 11, 28), 300),
      session('Gold', 3, DateTime(2026, 11, 26), 300),
      session('Gold', 3, DateTime(2026, 11, 25), 300, marked: 5),
      session('Silver', 2, DateTime(2026, 12, 1), 300), // not yet
    ], now: now);
    expect(groups.map((g) => '${g.$1} ${g.$2.length}'), ['Gold 2', 'Bronze 1']);
    expect(groups.first.$2.first.date.day, 28);
  });

  test('switch group: same day plus not taken, newest day, morning first', () {
    final now = DateTime(2026, 11, 29, 20);
    final current = session('Gold', 3, DateTime(2026, 11, 28), 960);
    final groups = switchGroupChoices(
      [
        current,
        session('Gold', 3, DateTime(2026, 11, 28), 360), // same day, AM
        session('Gold', 3, DateTime(2026, 11, 26), 960), // not taken
        session('Gold', 3, DateTime(2026, 11, 25), 960, marked: 5), // taken
        session(
          'Silver',
          2,
          DateTime(2026, 11, 28),
          960,
          marked: 5,
        ), // same day
        session('Bronze', 1, DateTime(2026, 11, 28), 960, cancelled: true),
        session('Bronze', 1, DateTime(2026, 11, 29), 960), // not taken
      ],
      current,
      now: now,
    );
    expect(groups.map((g) => g.$1), ['Gold', 'Silver', 'Bronze']);
    expect(groups[0].$2.map((s) => '${s.date.day} ${s.start}'), [
      '28 360',
      '28 960',
      '26 960',
    ]);
    expect(groups[2].$2.single.date.day, 29);
  });

  test('add group: other groups on the same day, not cancelled', () {
    final day = DateTime(2026, 11, 28);
    final gold = session('Gold', 3, day, 960);
    final groups = addGroupChoices(
      [
        gold,
        session('Gold', 3, day, 360), // same group, other session: offered
        session('Silver', 2, day, 990),
        session('Silver', 2, day, 900),
        session('Bronze', 1, day, 960, cancelled: true), // left out
        session('Bronze', 1, DateTime(2026, 11, 27), 960), // other day
      ],
      [gold],
    );
    expect(groups.map((g) => g.$1), ['Gold', 'Silver']);
    expect(groups[0].$2.single.start, 360);
    expect(groups[1].$2.map((s) => s.start), [900, 990]);
  });

  test('session tag adds the time only when a group is on the page twice', () {
    final day = DateTime(2026, 11, 28);
    final am = session('Gold', 3, day, 360);
    final pm = session('Gold', 3, day, 960);
    final silver = session('Silver', 2, day, 960);
    expect(sessionTag(silver, [am, silver]), 'Silver');
    expect(sessionTag(am, [am, pm, silver]), 'Gold ${formatTime(360)}');
  });

  testWidgets('attendance reminder groups start closed', (tester) async {
    final opened = <SessionOverview>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ReminderGroupTile(
                group: 'Gold',
                sessions: [
                  session('Gold', 3, DateTime(2026, 11, 28), 960),
                  session('Gold', 3, DateTime(2026, 11, 26), 960),
                ],
                onOpen: opened.add,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Gold'), findsOneWidget);
    expect(find.textContaining('2 sessions, oldest'), findsOneWidget);
    expect(find.byType(SessionAttendanceTile), findsNothing);
    await tester.tap(find.text('Gold'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionAttendanceTile), findsNWidgets(2));
    await tester.tap(find.byType(SessionAttendanceTile).first);
    expect(opened.single.date.day, 28);
  });

  testWidgets('event cards fit ties; swipe or pick another event', (
    tester,
  ) async {
    Widget line(int place) => placeLine(
      place: place,
      timeCs: 3000 + place,
      name: 'Swimmer with a long name number $place',
      meet: 'A meet with a very long name indeed',
      date: DateTime(2026, 6, 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: EventPages(
              empty: 'none',
              pages: [
                ('50 Free', [line(1), line(2), line(2), line(3)]),
                ('100 Free', [line(1)]),
              ],
            ),
          ),
        ),
      ),
    );
    Finder badges() => find.descendant(
      of: find.byType(PageView),
      matching: find.byType(PlaceBadge),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('50 Free'), findsOneWidget);
    expect(badges(), findsNWidgets(4));
    await tester.tap(find.text('50 Free'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100 Free').last);
    await tester.pumpAndSettle();
    expect(find.text('100 Free'), findsOneWidget);
    expect(badges(), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('50 Free'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('100 Free'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });

  test('relay Team Rankings: only today\'s swimmers, each line-up once', () {
    final team = [
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f'])
        swimmer(id, 'female', DateTime(2012, 1, 1)),
    ];
    RelayRecord relay(
      String id,
      int cs,
      List<String?> legs, {
      String stroke = 'free',
      DateTime? date,
    }) => RelayRecord.fromRelayRow({
      'id': id,
      'course': 'lcm',
      'stroke': stroke,
      'distance': 200,
      'leg_distance': 50,
      'gender': 'female',
      'time_cs': cs,
      'meet_name': 'Meet',
      'swim_date': (date ?? DateTime(2026, 6, 1)).toIso8601String().substring(
        0,
        10,
      ),
      'relay_legs': [
        for (final (i, id) in legs.indexed)
          {'leg': i + 1, 'swimmer_id': id, 'printed_name': 'P$i'},
      ],
    });
    final groups = teamRelayRankings(
      [
        relay('r1', 13000, ['a', 'b', 'c', 'd']),
        relay('r2', 12500, ['d', 'c', 'b', 'a']), // same line-up, faster
        relay('r3', 12900, ['a', 'b', 'c', 'e']),
        relay('r4', 12900, ['e', 'b', 'c', 'd']), // tie
        relay('r5', 12000, ['a', 'b', 'c', 'gone']), // left the club
        relay('r6', 11900, ['a', 'b', 'c', null]), // not in the app
        relay('r7', 13100, ['a', 'e', 'c', 'd']),
        relay('r8', 13200, ['a', 'e', 'b', 'd']),
        relay('r9', 13300, ['a', 'b', 'c', 'f']),
        relay('r10', 13400, ['a', 'b', 'd', 'f']), // 6th place
        relay('m1', 14000, ['a', 'b', 'c', 'd'], stroke: 'medley'),
      ],
      team,
      course: 'lcm',
      gender: 'female',
    );
    expect(groups.map((g) => g.$1), [
      '4x50 Freestyle Relay',
      '4x50 Medley Relay',
    ]);
    final free = groups.first.$2;
    expect(free.map((r) => '${r.place} ${r.id}'), [
      '1 r2',
      '2 r3',
      '2 r4',
      '3 r7',
      '4 r8',
      '5 r9',
    ]);
    expect(free.first.swimmers, ['d X', 'c X', 'b X', 'a X']);
  });

  testWidgets('two cards sit side by side when wide, stacked on phones', (
    tester,
  ) async {
    Future<void> show(double width) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const SideBySide(
                title: 'Relay events',
                left: Text('Left'),
                right: Text('Right'),
              ),
            ),
          ),
        ),
      ),
    );
    await show(1000);
    expect(
      tester.getTopLeft(find.text('Left')).dy,
      tester.getTopLeft(find.text('Right')).dy,
    );
    await show(380);
    expect(
      tester.getTopLeft(find.text('Right')).dy,
      greaterThan(tester.getTopLeft(find.text('Left')).dy),
    );
  });
}
