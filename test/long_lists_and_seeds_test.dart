import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/import_results_screen.dart';
import 'package:swimbase/screens/school_import_screen.dart';
import 'package:swimbase/screens/team_bests_screen.dart';
import 'package:swimbase/widgets/dashboard_cards.dart';

import 'support/pretend_supabase.dart';

// All names are made up.

final _club = Membership.fromRow({
  'role': 'head_coach',
  'clubs': {'id': 'club', 'name': 'XS Swim Club', 'status': 'approved'},
});

Map<String, dynamic> _swimmer(String id, String first, String last) => {
  'id': id,
  'club_id': 'club',
  'first_name': first,
  'last_name': last,
  'birth_date': '2013-01-01',
  'gender': 'male',
  'status': 'active',
};

HytekMeet _meet() => HytekMeet(
  meetName: 'Sample Challenge',
  startDate: DateTime(2026, 11, 21),
  dateIsGuess: false,
  skippedEvents: const [],
  swims: [
    HytekSwim(
      lastName: 'Santos',
      firstName: 'Paolo',
      age: 13,
      team: 'XS Swim Club',
      gender: 'male',
      course: 'lcm',
      stroke: 'free',
      distance: 50,
      timeCs: 3000,
      seedCs: 3100,
      eventTitle: '50 Free',
    ),
  ],
);

/// A different last name for each number, in letters only (names are
/// compared without digits): "Santosaa", "Santosab", ...
String _lastName(int i) =>
    'Santos${String.fromCharCodes([97 + i ~/ 26, 97 + i % 26])}';

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  testWidgets('Team Rankings counts times after the first 1000', (
    tester,
  ) async {
    tables['swimmers'] = [_swimmer('s1', 'Paolo', 'Santos')];
    tables['swim_results'] = [
      for (var i = 0; i < 1201; i++)
        {
          'id': 'r$i',
          'swimmer_id': 's1',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 100,
          // The fastest one comes last.
          'time_cs': i == 1200 ? 5555 : 9000,
          'meet_name': 'Sample Challenge',
          'swim_date': '2026-11-21',
          'created_at': '2026-11-21T00:00:00Z',
        },
    ];
    await tester.pumpWidget(MaterialApp(home: TeamBestsScreen(club: _club)));
    await settle(tester);
    expect(find.text('55.55'), findsOneWidget);
  });

  testWidgets('School upload finds swimmers after the first 1000', (
    tester,
  ) async {
    tables['clubs'] = [
      {'id': 'club', 'name': 'XS Swim Club', 'status': 'approved'},
    ];
    tables['swimmers'] = [
      for (var i = 0; i < 1200; i++) _swimmer('x$i', 'Nobody', 'Number$i'),
      _swimmer('s1', 'Paolo', 'Santos'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: SchoolImportScreen(
          schoolId: 'school',
          schoolName: 'Sample School',
          meet: _meet(),
          fileName: 'results.pdf',
        ),
      ),
    );
    await settle(tester);
    expect(find.text('1 of its swimmers found in this file'), findsOneWidget);
  });

  Future<void> upload(WidgetTester tester) async {
    tables['swimmers'] = [_swimmer('s1', 'Paolo', 'Santos')];
    tables['clubs'] = [
      {
        'team_names': ['XS Swim Club'],
      },
    ];
    functions['import_swim_results'] = {'added': 1, 'import_id': 'i1'};
    await tester.pumpWidget(
      MaterialApp(
        home: ImportResultsScreen(
          club: _club,
          meet: _meet(),
          fileName: 'results.pdf',
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('Next: check 1 swimmer'));
    await settle(tester);
    await tester.tap(find.text('Next: relays (0)'));
    await settle(tester);
    await tester.tap(find.text('Save 1 time'));
    await settle(tester);
    expect(find.text('Results saved'), findsOneWidget);
    expect(called, contains('set_seed_times'));
  }

  testWidgets('says so when the seed times could not be saved', (tester) async {
    functions['set_seed_times'] = Exception();
    await upload(tester);
    expect(
      find.textContaining('Seed times couldn\'t be saved'),
      findsOneWidget,
    );
  });

  testWidgets('says nothing about seed times when they were saved', (
    tester,
  ) async {
    functions['set_seed_times'] = 1;
    await upload(tester);
    expect(find.textContaining('Seed times'), findsNothing);
  });

  testWidgets('Relay rankings count relays after the first 1000', (
    tester,
  ) async {
    tables['swimmers'] = [
      for (var i = 1; i <= 4; i++) _swimmer('s$i', 'Swimmer', 'Number$i'),
    ];
    tables['relay_results'] = [
      for (var i = 0; i < 1201; i++)
        {
          'id': 'r$i',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 200,
          'leg_distance': 50,
          'gender': 'female',
          'age_group': '',
          // The fastest one comes last.
          'time_cs': i == 1200 ? 11111 : 15000,
          'meet_name': 'Sample Challenge',
          'swim_date': '2026-11-21',
          'relay_legs': [
            for (var leg = 1; leg <= 4; leg++)
              {
                'leg': leg,
                'swimmer_id': 's$leg',
                'printed_name': 'Swimmer Number$leg',
              },
          ],
        },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [RelayRankingsCard(club: _club)]),
        ),
      ),
    );
    await settle(tester);
    expect(find.textContaining('1:51.11', findRichText: true), findsWidgets);
  });

  group('Seasonal report', () {
    HytekMeet seasonal(int swimmers) => HytekMeet(
      meetName: 'Seasonal report',
      startDate: DateTime(2026, 11, 21),
      dateIsGuess: false,
      skippedEvents: const [],
      isTopTimes: true,
      isSeasonal: true,
      swims: [
        for (var i = 0; i < swimmers; i++)
          HytekSwim(
            lastName: _lastName(i),
            firstName: 'Swimmer',
            age: 13,
            team: 'XS Swim Club',
            gender: 'male',
            course: 'lcm',
            stroke: 'free',
            distance: 50,
            timeCs: 3000,
            eventTitle: '50 Free',
            meetName: 'Sample Challenge',
            date: DateTime(2026, 11, 21),
          ),
      ],
    );

    Map<String, dynamic> result(String id, String meet, String day, int time) =>
        {
          'id': id,
          'swimmer_id': 's0',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 50,
          'time_cs': time,
          'swim_date': day,
          'meet_name': meet,
          'seed_cs': null,
        };

    /// Uploads a report whose times were all saved by an earlier upload.
    Future<void> uploadAgain(WidgetTester tester, {int swimmers = 1}) async {
      tables['swimmers'] = [
        for (var i = 0; i < swimmers; i++)
          _swimmer('s$i', 'Swimmer', _lastName(i)),
      ];
      tables['clubs'] = [
        {
          'team_names': ['XS Swim Club'],
        },
      ];
      tables['swim_results'] = [
        result('old', 'Earlier Meet', '2026-06-06', 3100),
        result('new', 'Sample Challenge', '2026-11-21', 3000),
      ];
      functions['import_swim_results'] = {
        'added': 0,
        'already_saved': swimmers,
        'import_id': 'i1',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: ImportResultsScreen(
            club: _club,
            meet: seasonal(swimmers),
            fileName: 'seasonal.pdf',
          ),
        ),
      );
      await settle(tester);
      final many = swimmers == 1 ? '' : 's';
      await tester.tap(find.text('Next: check $swimmers swimmer$many'));
      await settle(tester);
      await tester.tap(find.text('Next: relays (0)'));
      await settle(tester);
      await tester.tap(find.text('Save $swimmers time$many'));
      await settle(tester);
      expect(find.text('Nothing new to save'), findsOneWidget);
    }

    testWidgets('fills in missing seeds when it is uploaded again', (
      tester,
    ) async {
      functions['set_seed_times'] = 1;
      await uploadAgain(tester);
      final rows = sent['set_seed_times']!['p_rows'] as List;
      expect(rows, hasLength(1));
      expect(rows.single, containsPair('time_cs', 3000));
      // The swimmer's best from before that meet.
      expect(rows.single, containsPair('seed_cs', 3100));
      expect(find.textContaining('Seed times'), findsNothing);
    });

    testWidgets('says so when the seed times could not be saved', (
      tester,
    ) async {
      functions['set_seed_times'] = Exception();
      await uploadAgain(tester);
      expect(
        find.textContaining('Seed times couldn\'t be saved'),
        findsOneWidget,
      );
    });

    testWidgets('asks for a big team 150 swimmers at a time', (tester) async {
      functions['set_seed_times'] = 1;
      await uploadAgain(tester, swimmers: 160);
      final asked = [
        for (final url in reads)
          if (url.pathSegments.last == 'swim_results')
            url.queryParameters['swimmer_id']!.split(',').length,
      ];
      expect(asked, [150, 10]);
    });

    testWidgets('warns about wrong-looking times in every meet', (
      tester,
    ) async {
      tables['swimmers'] = [_swimmer('s0', 'Swimmer', _lastName(0))];
      tables['clubs'] = [
        {
          'team_names': ['XS Swim Club'],
        },
      ];
      // Faster than the world record in both meets of the report. The old
      // time is just as wrong, but isn't from this upload.
      tables['swim_results'] = [
        {
          ...result('old', 'Earlier Meet', '2026-05-06', 1800),
          'import_id': 'upload of an older file',
        },
        {
          ...result('a', 'June Cup', '2026-06-06', 1900),
          'import_id': 'upload of June Cup',
        },
        {
          ...result('b', 'Sample Challenge', '2026-11-21', 1900),
          'import_id': 'upload of Sample Challenge',
        },
      ];
      functions['set_seed_times'] = 1;
      functions['import_swim_results'] = (Map<String, dynamic> sent) => {
        'added': 1,
        'import_id': 'upload of ${sent['p_meet_name']}',
      };
      HytekSwim swim(String meet, DateTime date) => HytekSwim(
        lastName: _lastName(0),
        firstName: 'Swimmer',
        age: 13,
        team: 'XS Swim Club',
        gender: 'male',
        course: 'lcm',
        stroke: 'free',
        distance: 50,
        timeCs: 1900,
        eventTitle: '50 Free',
        meetName: meet,
        date: date,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ImportResultsScreen(
            club: _club,
            meet: HytekMeet(
              meetName: 'Seasonal report',
              startDate: DateTime(2026, 6, 6),
              endDate: DateTime(2026, 11, 21),
              dateIsGuess: false,
              skippedEvents: const [],
              isTopTimes: true,
              isSeasonal: true,
              swims: [
                swim('June Cup', DateTime(2026, 6, 6)),
                swim('Sample Challenge', DateTime(2026, 11, 21)),
              ],
            ),
            fileName: 'seasonal.pdf',
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Next: check 1 swimmer'));
      await settle(tester);
      await tester.tap(find.text('Next: relays (0)'));
      await settle(tester);
      await tester.tap(find.text('Save 2 times'));
      await settle(tester);
      expect(find.textContaining('2 times look wrong'), findsOneWidget);
      expect(find.text('Check times'), findsOneWidget);
    });
  });
}
