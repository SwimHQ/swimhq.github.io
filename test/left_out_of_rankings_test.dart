import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/team_bests_screen.dart';
import 'package:swimbase/widgets/dashboard_cards.dart';

import 'support/pretend_supabase.dart';

// Alumni / Masters aren't in Team Rankings. All names are made up.

final _club = Membership(
  clubId: 'club',
  clubName: 'XS Swim Club',
  clubStatus: 'approved',
  role: 'head_coach',
  canCreateGroups: true,
  canMoveSwimmers: true,
);

Map<String, dynamic> _swimmer(String id, String last, String? group) => {
  'id': id,
  'club_id': 'club',
  'first_name': 'Sam',
  'last_name': last,
  'birth_date': '2000-01-01',
  'gender': 'female',
  'status': 'active',
  'current_group_id': group,
};

Map<String, dynamic> _time(String swimmer, int timeCs) => {
  'id': 'r$swimmer',
  'swimmer_id': swimmer,
  'course': 'lcm',
  'stroke': 'free',
  'distance': 100,
  'time_cs': timeCs,
  'meet_name': 'Sample Challenge',
  'swim_date': '2026-11-21',
  'created_at': '2026-11-21T00:00:00Z',
};

Map<String, dynamic> _relay(String id, int timeCs, List<String> swimmers) => {
  'id': id,
  'course': 'lcm',
  'stroke': 'free',
  'distance': 200,
  'leg_distance': 50,
  'gender': 'female',
  'age_group': '',
  'time_cs': timeCs,
  'meet_name': 'Sample Challenge',
  'swim_date': '2026-11-21',
  'relay_legs': [
    for (final (i, s) in swimmers.indexed)
      {'leg': i + 1, 'swimmer_id': s, 'printed_name': s},
  ],
};

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    tables['groups'] = [
      {'id': 'g1', 'name': 'Seniors', 'level': 2},
      {
        'id': 'g2',
        'name': 'Alumni / Masters',
        'level': 1,
        'left_out_of_attendance': true,
      },
    ];
    tables['swimmers'] = [
      _swimmer('old', 'Alumna', 'g2'),
      _swimmer('a', 'Senior', 'g1'),
      _swimmer('b', 'Nogroup', null),
      _swimmer('c', 'Third', 'g1'),
      _swimmer('d', 'Fourth', 'g1'),
    ];
    // The alumna is the fastest.
    final times = [_time('old', 5500), _time('a', 6000), _time('b', 6100)];
    tables['swim_results'] = times;
    functions['club_best_times'] = times;
    tables['relay_results'] = [
      _relay('r1', 11111, ['old', 'a', 'b', 'c']),
      _relay('r2', 12222, ['a', 'b', 'c', 'd']),
    ];
  });

  Future<void> show(WidgetTester tester, Widget card) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ListView(children: [card]))),
    );
    await settle(tester);
  }

  testWidgets('Team Rankings screen', (tester) async {
    await tester.pumpWidget(MaterialApp(home: TeamBestsScreen(club: _club)));
    await settle(tester);
    expect(find.textContaining('Alumn'), findsNothing);
    expect(find.text('55.00'), findsNothing);
    expect(find.text('Senior, Sam'), findsOneWidget);
    expect(find.text('Nogroup, Sam'), findsOneWidget);
  });

  testWidgets('Team Rankings card', (tester) async {
    await show(tester, TeamBestsCard(club: _club));
    expect(find.textContaining('Alumna', findRichText: true), findsNothing);
    expect(find.textContaining('Senior', findRichText: true), findsWidgets);
    expect(find.textContaining('Nogroup', findRichText: true), findsWidgets);
  });

  testWidgets('Relay rankings card', (tester) async {
    await show(tester, RelayRankingsCard(club: _club));
    expect(find.textContaining('1:51.11', findRichText: true), findsNothing);
    expect(find.textContaining('2:02.22', findRichText: true), findsWidgets);
  });
}
