import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/last_meet.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/screens/meet_report_screen.dart';
import 'package:swimbase/widgets/report_view.dart';

import 'support/pretend_supabase.dart';

// Two things on the parents' Home tab: the "Last meet" card with the
// team's meet report behind it, and the coaches' notes with today's
// attendance. All names are made up.

Map<String, dynamic> _row(
  String first,
  String gender,
  String stroke, {
  int? time,
  int? seed,
  int? place,
}) => {
  'swimmer_id': first,
  'first_name': first,
  'last_name': 'Reefson',
  'gender': gender,
  'course': 'lcm',
  'stroke': stroke,
  'distance': 100,
  'time_cs': ?time,
  'seed_cs': seed,
  'place': place,
  'division': null,
  'event_group': null,
};

const _meet = {
  'meet_name': 'HARBOR CUP',
  'first_day': '2026-12-12',
  'last_day': '2026-12-13',
};

final _report = {
  ..._meet,
  'swims': [
    _row('Finn', 'male', 'free', time: 6400, seed: 6600, place: 1),
    _row('Marina', 'female', 'fly', time: 7000),
  ],
  'dqs': [_row('Marina', 'female', 'breast', seed: 9000)],
  'earlier': [
    {
      'swimmer_id': 'Marina',
      'course': 'lcm',
      'stroke': 'fly',
      'distance': 100,
      'time_cs': 7300,
    },
  ],
};

Swimmer _child(String id, String first) => Swimmer(
  id: id,
  firstName: first,
  lastName: 'Reefson',
  birthDate: DateTime(2014, 5, 3),
  gender: 'male',
  currentGroupId: null,
);

Widget _family(String role, {int children = 1, bool dark = false}) =>
    MaterialApp(
      theme: brandTheme(dark ? Brightness.dark : Brightness.light),
      home: FamilyScreen(
        club: Membership.fromRow({
          'role': role,
          'clubs': {'id': 'club', 'name': 'Bluefin SC', 'status': 'approved'},
        }),
        previewSwimmers: [
          _child('a', 'Finn'),
          if (children > 1) _child('b', 'Coral'),
        ],
        previewName: 'Someone',
      ),
    );

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    for (final f in [
      'swimmer_schedule',
      'swimmer_attendance',
      'swimmer_events',
      'swimmer_meet_swims',
      'season_improvement_leaderboard',
    ]) {
      functions[f] = <Object>[];
    }
    functions['club_last_meet'] = [_meet];
    functions['club_last_meet_report'] = _report;
  });

  void screen(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  for (final children in [1, 2]) {
    for (final width in [320.0, 1100.0]) {
      testWidgets('$children child(ren), $width wide: the card is under Next '
          'meet and opens the team report', (tester) async {
        screen(tester, width, 2600);
        await tester.pumpWidget(
          _family('parent', children: children, dark: width > 1000),
        );
        await settle(tester);
        expect(find.text('Last meet'), findsOneWidget);
        expect(find.text('Harbor Cup'), findsOneWidget);
        expect(find.text('12-13 Dec 2026'), findsOneWidget);
        final next = tester.getRect(find.text('Next meet'));
        final last = tester.getRect(find.text('Last meet'));
        expect(last.top, greaterThan(next.top));
        expect(last.left, next.left);

        await tester.tap(find.text('View meet report'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(ReportView), findsOneWidget);
        expect(find.text('Boys Division'), findsOneWidget);
        expect(find.text('MOST IMPROVED SWIMMERS'), findsOneWidget);
        expect(find.text('PERFORMANCE REPORT SUMMARY'), findsOneWidget);
        // A teammate, with the DQ and the best time as the seed.
        expect(find.text('Marina Reefson'), findsNWidgets(2));
        expect(find.text('DQ'), findsNWidgets(2));
        expect(find.text('1:13.00'), findsOneWidget);
        expect(find.text('Save as PDF'), findsOneWidget);
      });
    }
  }

  testWidgets('swimmers don\'t get the card', (tester) async {
    screen(tester, 360, 2600);
    await tester.pumpWidget(_family('swimmer'));
    await settle(tester);
    expect(find.text('Next meet'), findsOneWidget);
    expect(find.text('Last meet'), findsNothing);
    expect(called, isNot(contains('club_last_meet')));
  });

  testWidgets('no card without a meet or before the database update', (
    tester,
  ) async {
    screen(tester, 360, 2600);
    for (final answer in [<Object>[], Exception('missing')]) {
      functions['club_last_meet'] = answer;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_family('parent', children: 2));
      await settle(tester);
      expect(find.text('Next meet'), findsOneWidget);
      expect(find.text('Last meet'), findsNothing);
    }
  });

  testWidgets('a report that can\'t load says so, and can be tried again', (
    tester,
  ) async {
    screen(tester, 360, 2600);
    functions['club_last_meet_report'] = Exception('down');
    await tester.pumpWidget(_family('parent'));
    await settle(tester);
    await tester.tap(find.text('View meet report'));
    await settle(tester);
    functions['club_last_meet_report'] = _report;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byType(ReportView), findsOneWidget);
  });

  test('no report once the upload was taken back', () async {
    functions['club_last_meet_report'] = null;
    expect(await loadLastMeetReport('club'), isNull);
  });

  Map<String, dynamic> mark(int daysAgo, String status, String? note) {
    final today = dateOnly();
    return {
      'session_id': 's$daysAgo',
      'session_date': dbDate(
        DateTime(today.year, today.month, today.day - daysAgo),
      ),
      'start_time': '16:00:00',
      'end_time': '18:00:00',
      'group_name': 'Juniors 2',
      'status': status,
      'note': note,
    };
  }

  for (final children in [1, 2]) {
    testWidgets('$children child(ren): today\'s note shows, other days\' are '
        'in the full attendance', (tester) async {
      screen(tester, 320, 2600);
      functions['swimmer_attendance'] = (Map<String, dynamic> sent) =>
          sent['p_swimmer_id'] == 'a'
          ? [mark(0, 'late', '5pm arrive'), mark(1, 'dnf', 'sore shoulder')]
          : [mark(0, 'present', null)];
      await tester.pumpWidget(_family('parent', children: children));
      await settle(tester);
      expect(
        find.text('Late today: 5pm arrive', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('sore shoulder', findRichText: true),
        findsNothing,
      );

      await tester.tap(find.text('Late today: 5pm arrive', findRichText: true));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Finn\'s attendance'), findsOneWidget);
      expect(find.textContaining('Note: 5pm arrive'), findsOneWidget);
      // On 1 January, yesterday was last season.
      if (dateOnly().month > 1 || dateOnly().day > 1) {
        expect(find.textContaining('Note: sore shoulder'), findsOneWidget);
      }
    });
  }

  testWidgets('the link on a child\'s card still opens their page', (
    tester,
  ) async {
    screen(tester, 360, 2600);
    await tester.pumpWidget(_family('parent', children: 2));
    await settle(tester);
    await tester.tap(find.text('Open Finn\'s page'));
    await settle(tester);
    expect(find.text('Finn\'s attendance'), findsNothing);
    expect(find.text('This week'), findsOneWidget);
  });

  Widget coachReport() => MaterialApp(
    theme: brandTheme(Brightness.light),
    home: MeetReportScreen(
      club: Membership.fromRow({
        'role': 'assistant_coach',
        'clubs': {'id': 'club', 'name': 'Bluefin SC', 'status': 'approved'},
      }),
      meet: ReportMeet(
        'HARBOR CUP',
        DateTime(2026, 12, 12),
        DateTime(2026, 12, 13),
      ),
    ),
  );

  testWidgets('a coach shares the report with parents for 7 days', (
    tester,
  ) async {
    screen(tester, 700, 2600);
    tables['swim_results'] = [
      _row('Finn', 'male', 'free', time: 6400, seed: 6600, place: 1),
    ];
    tables['swimmers'] = [
      {
        'id': 'Finn',
        'first_name': 'Finn',
        'last_name': 'Reefson',
        'birth_date': '2014-05-03',
        'gender': 'male',
        'status': 'active',
      },
    ];
    final now = DateTime.now();
    String daysAgo(int n) =>
        now.subtract(Duration(days: n)).toUtc().toIso8601String();
    // Shared before, but its 7 days are over.
    tables['shared_meet_reports'] = [
      {'shared_at': daysAgo(8)},
    ];
    functions['share_meet_report'] = Exception('down');
    const button = 'Share with parents for 7 days';
    await tester.pumpWidget(coachReport());
    await settle(tester);
    expect(find.text('Not shared with parents'), findsOneWidget);

    // When it can't be saved, it doesn't say it was shared.
    await tester.tap(find.text(button));
    await settle(tester);
    expect(find.text('Not shared with parents'), findsOneWidget);

    functions['share_meet_report'] = null;
    await tester.tap(find.text(button));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(sent['share_meet_report'], {
      'p_club_id': 'club',
      'p_meet_name': 'HARBOR CUP',
      'p_first_day': '2026-12-12',
      'p_last_day': '2026-12-13',
    });
    expect(find.text('Shared with parents'), findsOneWidget);
    expect(find.text(button), findsNothing);

    // Shared 2 days ago: 5 more days.
    tables['shared_meet_reports'] = [
      {'shared_at': daysAgo(2)},
    ];
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(coachReport());
    await settle(tester);
    final end = formatDayShort(now.add(const Duration(days: 5)));
    expect(find.textContaining('see it until $end'), findsOneWidget);
    expect(find.text(button), findsNothing);
  });
}
