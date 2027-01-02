import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/club_extras.dart';
import 'package:swimbase/open_club.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/club_extras_screen.dart';
import 'package:swimbase/widgets/child_summary_card.dart';
import 'package:swimbase/widgets/new_bests.dart';

import 'support/pretend_supabase.dart';

// The head coach turns the fun extras on or off.

const _allOff = {'streaks': false, 'high_fives': false, 'leaderboards': false};

Future<void> _show(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: brandTheme(), home: child));
  await settle(tester);
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  /// Opens a club with [extras] for one test.
  void openClub(Map<String, dynamic>? extras) {
    if (extras != null) tables['club_extras'] = [extras];
    OpenClub.enter('club');
    addTearDown(() => OpenClub.leave('club'));
  }

  testWidgets('all on to start; saves what is turned off', (tester) async {
    functions['set_club_extras'] = null;
    await _show(tester, const ClubExtrasScreen(clubId: 'club', canEdit: true));
    final switches = tester.widgetList<Switch>(find.byType(Switch));
    expect(switches.map((s) => s.value), [true, true, true]);
    await tester.tap(find.text('High fives'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_club_extras'], {
      'p_club_id': 'club',
      'p_streaks': true,
      'p_high_fives': false,
      'p_leaderboards': true,
    });
  });

  testWidgets('other coaches only look', (tester) async {
    await _show(tester, const ClubExtrasScreen(clubId: 'club', canEdit: false));
    expect(find.text('Save'), findsNothing);
    for (final s in tester.widgetList<Switch>(find.byType(Switch))) {
      expect(s.onChanged, isNull);
    }
  });

  for (final off in [false, true]) {
    testWidgets('leaderboards and high fives, off: $off', (tester) async {
      openClub(off ? _allOff : null);
      functions['club_new_bests'] = [
        {
          'result_id': 'r', 'swimmer_id': 's', 'first_name': 'Coral', //
          'last_name': 'Reef', 'course': 'lcm', 'stroke': 'free',
          'distance': 50, 'time_cs': 3100, 'dropped_cs': 100,
          'meet_name': 'Cup', 'swim_date': '2026-12-20', 'claps': 0,
          'fires': 0, 'my_kind': null, 'is_me': false,
        },
      ];
      await _show(
        tester,
        const Scaffold(
          body: Column(
            children: [
              NewBestsCard(clubId: 'club'),
              FamilyLeaderboards(child: Text('the boards')),
            ],
          ),
        ),
      );
      // The new best time shows either way.
      expect(find.text('New best times (1)'), findsOneWidget);
      expect(find.text('👏'), off ? findsNothing : findsOneWidget);
      expect(find.text('the boards'), off ? findsNothing : findsOneWidget);
    });

    test('streaks, off: $off', () async {
      openClub(off ? _allOff : null);
      functions['swimmer_schedule'] = <Object>[];
      functions['swimmer_events'] = <Object>[];
      functions['swimmer_attendance'] = <Object>[];
      final summary = await loadChildSummary(
        Swimmer(
          id: 's',
          firstName: 'Coral',
          lastName: 'Reef',
          birthDate: DateTime(2014),
          gender: 'female',
        ),
      );
      expect(summary.streak, off ? isNull : isNotNull);
    });
  }
}
