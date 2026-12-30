import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/playday.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/screens/playday_screen.dart';
import 'package:swimbase/widgets/family_schedule.dart';
import 'package:swimbase/widgets/fire_plate.dart';
import 'package:swimbase/widgets/playday_race.dart';
import 'package:swimbase/widgets/race_horse.dart';

import 'support/pretend_supabase.dart';

// The Saturday playday race. All names are made up.

final _saturday = DateTime(2026, 12, 12);
final _wednesday = DateTime(2026, 12, 9);

Playday _race({
  String id = 't1',
  int? percent = 45,
  bool isFinal = false,
  bool fun = false,
  bool own = true,
  List<String> training = const ['g1', 'g2'],
}) => Playday(
  teamId: id,
  groupIds: const ['g1', 'g2'],
  groupNames: const ['Dolphins', 'Marlins'],
  goal: 60,
  alwaysFun: fun,
  percent: percent,
  isFinal: isFinal,
  isPlayday: fun || (percent ?? 0) >= 60,
  saturday: _saturday,
  saturdayGroupIds: training,
  isOwn: own,
);

Map<String, dynamic> _row(
  String id,
  List<String> groups,
  int? percent, {
  bool own = false,
  bool fun = false,
}) => {
  'team_id': id,
  'group_ids': [for (final g in groups) 'id-$g'],
  'group_names': groups,
  'goal': 60,
  'always_fun': fun,
  'percent': percent,
  'is_final': false,
  'is_playday': fun || (percent ?? 0) >= 60,
  'saturday': dbDate(_nextSaturday),
  'saturday_group_ids': [for (final g in groups) 'id-$g'],
  'is_own': own,
};

/// This week's Saturday.
final _nextSaturday = weekStart(dateOnly()).add(const Duration(days: 5));

Map<String, dynamic> _swimmer(String id, String first, String group) => {
  'id': id,
  'first_name': first,
  'last_name': 'Aquino',
  'birth_date': '2014-05-03',
  'gender': 'male',
  'current_group_id': 'id-$group',
  'user_id': id == 'a' ? 'user-1' : null,
  'status': 'active',
};

Membership _club(String role) => Membership.fromRow({
  'role': role,
  'clubs': {'id': 'club', 'name': 'Sample Club', 'status': 'approved'},
});

Future<void> _show(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 3000),
  double text = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() => pretendSignIn({}));
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: home,
    ),
  );
  await settle(tester);
}

void main() {
  test('the horse gets stronger along the way', () {
    expect(
      [
        for (final p in [0, 19, 20, 39, 40, 59, 60, 79, 80, 100])
          horseMood(p, 60),
      ],
      [
        HorseMood.sleepy,
        HorseMood.sleepy,
        HorseMood.trotting,
        HorseMood.trotting,
        HorseMood.determined,
        HorseMood.determined,
        HorseMood.strong,
        HorseMood.strong,
        HorseMood.champion,
        HorseMood.champion,
      ],
    );
  });

  test('what the race says through the week', () {
    String says(Playday p, [DateTime? now]) =>
        p.message(groupId: 'g1', now: now ?? _wednesday);
    expect(says(_race(percent: null)), startsWith('Reach 60% by Friday'));
    expect(says(_race()), '15% more to make Saturday relay / playday!');
    expect(says(_race(percent: 61)), startsWith('Past the finish line!'));
    expect(
      says(_race(percent: 61, isFinal: true)),
      'You did it! Saturday is relay / playday!',
    );
    expect(
      says(_race(percent: 61, isFinal: true), _saturday),
      'You did it! Today is relay / playday!',
    );
    expect(
      says(_race(percent: 59, isFinal: true)),
      startsWith('Saturday is a regular training day.'),
    );
    expect(
      says(_race(percent: 59, isFinal: true), DateTime(2026, 12, 13)),
      startsWith('Saturday was regular training.'),
    );
    expect(says(_race(fun: true)), 'Every Saturday is a fun Saturday!');
    // No promise of a playday when their group doesn't train that day.
    expect(
      says(_race(percent: 90, isFinal: true, training: ['g2'])),
      contains('No training is on the schedule'),
    );
  });

  test('only this Saturday and these groups get a label', () {
    final done = _race(percent: 61, isFinal: true);
    expect(done.saturdayLabel(_saturday, 'g1'), 'Relay / playday!');
    expect(done.saturdayLabel(_saturday, 'other'), isNull);
    expect(done.saturdayLabel(DateTime(2026, 12, 19), 'g1'), isNull);
    expect(done.saturdayLabel(DateTime(2026, 12, 11), 'g1'), isNull);
    expect(
      _race(percent: 59, isFinal: true).saturdayLabel(_saturday, 'g1'),
      'Regular training day',
    );
    expect(
      _race(percent: 80).saturdayLabel(_saturday, 'g1'),
      'Relay / playday if your groups reach 60%',
    );
    expect(
      _race(fun: true).saturdayLabel(DateTime(2026, 12, 19), 'g1'),
      'Fun Saturday!',
    );
  });

  test('children in both teams: each team once, both are theirs', () {
    final merged = mergeRaces([
      [_race(id: 'x'), _race(id: 'y', own: false)],
      [_race(id: 'y'), _race(id: 'x', own: false)],
      [_race(id: 'y'), _race(id: 'z', own: false)],
    ]);
    expect(
      [for (final p in merged) '${p.teamId} ${p.isOwn}'],
      ['x true', 'y true', 'z false'],
    );
  });

  test('who trains with another club is in none of the totals', () {
    AttendanceCountRow row(String id, int present, int absent) =>
        AttendanceCountRow.fromRow({
          'swimmer_id': id,
          'first_name': id,
          'last_name': 'P',
          'swimmer_status': 'active',
          'current_group_id': 'g',
          'current_group_name': 'Dolphins',
          'current_group_level': 1,
          'group_id': 'g',
          'group_name': 'Dolphins',
          'group_level': 1,
          'present': present,
          'absent': absent,
        });
    final rows = [row('a', 9, 1), row('b', 1, 9)];
    expect(AttendanceDashboardData(rows).club.percent, 50);
    final without = AttendanceDashboardData(rows, leftOut: {'b'});
    expect(without.club.percent, 90);
    expect(without.groups.single.summary.percent, 90);
    expect([for (final s in without.swimmers) s.summary.percent], [90]);
  });

  group('screens', () {
    setUpAll(startPretendSupabase);
    setUp(() {
      clearPretendSupabase();
      tables['swimmers'] = [_swimmer('a', 'Finn', 'Dolphins')];
      tables['groups'] = [
        for (final (i, n) in ['Dolphins', 'Marlins', 'Otters'].indexed)
          {'id': 'id-$n', 'name': n, 'level': 3 - i, 'colour': 'blue'},
      ];
      for (final f in [
        'swimmer_schedule',
        'swimmer_events',
        'swimmer_meet_swims',
        'swimmer_attendance',
        'child_dues_status',
        'swimmer_standard_cuts',
        'season_attendance_leaderboard',
        'season_improvement_leaderboard',
        'club_new_bests',
      ]) {
        functions[f] = <Object>[];
      }
      functions['swimmer_playday'] = [
        _row('t1', ['Dolphins', 'Marlins'], 64, own: true),
        _row('t2', ['Otters'], 41),
      ];
      functions['club_playday'] = [
        _row('t1', ['Dolphins', 'Marlins'], 64),
      ];
    });

    for (final (width, text, dark) in [
      (320.0, 1.5, false),
      (390.0, 1.0, true),
      (1200.0, 1.0, false),
    ]) {
      testWidgets('Both horses on top of Home: $width wide, text x$text', (
        tester,
      ) async {
        await _show(
          tester,
          FamilyScreen(club: _club('swimmer')),
          size: Size(width, 3000),
          text: text,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        final horses = tester
            .widgetList<RaceHorse>(find.byType(RaceHorse))
            .toList();
        expect(
          [for (final h in horses) h.mood],
          [HorseMood.strong, HorseMood.determined],
        );
        expect(find.textContaining('Your team'), findsOneWidget);
        final race = tester.getRect(find.byType(PlaydayRaceCard));
        final name = tester.getRect(find.byType(FirePlate));
        if (width > 800) {
          // Side by side and equally tall on a computer.
          expect(name.left, greaterThan(race.right));
          expect(name.top, race.top);
          expect(name.height, race.height);
        } else {
          // Above everything else on the page.
          expect(race.bottom, lessThan(name.top + 17));
        }
      });
    }

    testWidgets('The horse runs, but not before the start or when the phone '
        'asks for less motion', (tester) async {
      Future<bool> runs({int? percent = 41, bool still = false}) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: brandTheme(Brightness.light),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: still),
                child: Scaffold(
                  body: PlaydayRaceCard(race: [_race(percent: percent)]),
                ),
              ),
            ),
          ),
        );
        // Long after it has reached its place on the track.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 5));
        return tester.hasRunningAnimations;
      }

      expect(await runs(), isTrue);
      expect(await runs(percent: 100), isTrue);
      expect(await runs(percent: null), isFalse);
      expect(await runs(still: true), isFalse);
    });

    testWidgets('Parents don\'t get the race, with one child or two', (
      tester,
    ) async {
      for (final kids in [1, 2]) {
        tables['swimmers'] = [
          _swimmer('b', 'Coral', 'Dolphins'),
          if (kids == 2) _swimmer('c', 'Reef', 'Otters'),
        ];
        tables['parent_links'] = [
          for (final s in tables['swimmers']!) {'swimmer_id': s['id']},
        ];
        await tester.pumpWidget(const SizedBox());
        await _show(tester, FamilyScreen(club: _club('parent')));
        expect(find.textContaining('Coral'), findsWidgets);
        expect(find.byType(RaceHorse), findsNothing);
        await tester.tap(find.text('Schedule').last);
        await settle(tester);
        // Not on Schedule either: their app doesn't even ask for it.
        expect(called, isNot(contains('swimmer_playday')));
      }
    });

    testWidgets('No race, or no SQL yet: Home looks the same as before', (
      tester,
    ) async {
      for (final answer in [<Object>[], Exception()]) {
        functions['swimmer_playday'] = answer;
        await tester.pumpWidget(const SizedBox());
        await _show(tester, FamilyScreen(club: _club('swimmer')));
        expect(find.byType(RaceHorse), findsNothing);
        expect(find.textContaining('Finn'), findsWidgets);
      }
    });

    testWidgets('Saturday on the schedule says what it will be', (
      tester,
    ) async {
      functions['swimmer_playday'] = [
        _row('t1', ['Dolphins'], null, own: true, fun: true),
      ];
      functions['swimmer_schedule'] = [
        for (var d = 0; d < 7; d++)
          {
            'session_id': 's$d',
            'session_date': dbDate(dateOnly().add(Duration(days: d))),
            'group_id': 'id-Dolphins',
            'group_name': 'Dolphins',
            'status': 'scheduled',
            'start_time': '23:00:00',
            'end_time': '23:30:00',
          },
      ];
      await _show(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: FamilyTraining(
              showPlayday: true,
              swimmers: [Swimmer.fromRow(_swimmer('a', 'Finn', 'Dolphins'))],
            ),
          ),
        ),
      );
      expect(find.text('Fun Saturday!'), findsOneWidget);
    });

    testWidgets('A coach adds a team and marks a swimmer', (tester) async {
      functions['save_playday_team'] = 't2';
      functions['set_training_elsewhere'] = null;
      await _show(tester, PlaydayScreen(club: _club('head_coach')));
      await tester.tap(find.text('Add a team'));
      await settle(tester);
      // Groups already in a team aren't offered.
      expect(find.widgetWithText(CheckboxListTile, 'Dolphins'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Tick at least one group.'), findsOneWidget);
      await tester.tap(find.text('Otters'));
      await tester.tap(find.text('Always fun Saturday').last);
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(sent['save_playday_team'], {
        'p_club_id': 'club',
        'p_team_id': null,
        'p_group_ids': ['id-Otters'],
        'p_goal': 60,
        'p_always_fun': true,
      });

      await tester.tap(find.text('Choose swimmers'));
      await settle(tester);
      await tester.tap(find.textContaining('Aquino'));
      await settle(tester);
      expect(sent['set_training_elsewhere'], {
        'p_swimmer_id': 'a',
        'p_on': true,
      });
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
    });

    testWidgets('The game can be turned off and on', (tester) async {
      functions['set_playday_on'] = null;
      functions['playday_is_on'] = true;
      await _show(tester, PlaydayScreen(club: _club('head_coach')));
      expect(find.text('The game is on'), findsOneWidget);
      expect(find.byType(PlaydayRaceCard), findsOneWidget);
      functions['playday_is_on'] = false;
      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      expect(sent['set_playday_on'], {'p_club_id': 'club', 'p_on': false});
      expect(find.text('The game is off'), findsOneWidget);
      expect(find.byType(PlaydayRaceCard), findsNothing);
      // The teams are kept.
      expect(find.text('Goal 60%'), findsOneWidget);
      functions['playday_is_on'] = true;
      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      expect(sent['set_playday_on'], {'p_club_id': 'club', 'p_on': true});
      expect(find.byType(PlaydayRaceCard), findsOneWidget);
    });

    testWidgets('No on/off button before its SQL has been run, and only for '
        'coaches who set up the game', (tester) async {
      functions['playday_is_on'] = Exception();
      await _show(tester, PlaydayScreen(club: _club('head_coach')));
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byType(PlaydayRaceCard), findsOneWidget);
      functions['playday_is_on'] = true;
      await tester.pumpWidget(const SizedBox());
      await _show(tester, PlaydayScreen(club: _club('assistant_coach')));
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
    });

    testWidgets('A plain assistant can mark swimmers but not change teams', (
      tester,
    ) async {
      await _show(tester, PlaydayScreen(club: _club('assistant_coach')));
      expect(find.text('Add a team'), findsNothing);
      expect(find.text('Choose swimmers'), findsOneWidget);
    });
  });
}
