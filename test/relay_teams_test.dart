import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/relay_teams.dart';
import 'package:swimbase/screens/relay_teams_screen.dart';

const _boys = ['Marco', 'Luis', 'Paolo', 'Diego', 'Rafa', 'Nico', 'Enzo'];
const _girls = ['Ana', 'Bea', 'Carla', 'Dani', 'Ella', 'Faye', 'Gia'];
const _last = ['Cruz', 'Reyes', 'Santos', 'Garcia', 'Lim', 'Tan', 'Ramos'];

/// [n] made-up swimmers aged 8 to 17, about half boys.
List<Swimmer> club(int n) => [
  for (var i = 0; i < n; i++)
    Swimmer(
      id: 's$i',
      firstName: i.isEven ? _boys[i ~/ 2 % 7] : _girls[i ~/ 2 % 7],
      lastName: _last[(i * 3 + i ~/ 7) % 7],
      birthDate: DateTime(dateOnly().year - 8 - (i * 7) % 10, 1, 1),
      gender: i.isEven ? 'male' : 'female',
    ),
];

SwimResult swim(
  String id,
  int cs, {
  String stroke = 'free',
  int distance = 50,
  String course = 'scm',
}) => SwimResult(
  id: '$id$stroke$distance$course',
  swimmerId: id,
  course: course,
  stroke: stroke,
  distance: distance,
  timeCs: cs,
  meetName: 'Meet',
  date: DateTime(2026, 5, 1),
);

/// Times for everyone except every sixth swimmer.
List<SwimResult> timesFor(List<Swimmer> swimmers) {
  final random = math.Random(4);
  return [
    for (final (i, s) in swimmers.indexed)
      if (i % 6 != 5)
        swim(s.id, 5200 - ageOn(s.birthDate) * 130 + random.nextInt(500)),
  ];
}

void main() {
  const free50 = RelayLeg('free', 50);

  group('leg times', () {
    final list = club(4);
    RelaySwimmer first(List<SwimResult> r, [RelayLeg leg = free50]) =>
        relaySwimmers(list, r, leg).first;

    test('the best time in the event is used as it is', () {
      final s = first([swim('s0', 3100), swim('s0', 3000)]);
      expect((s.legCs, s.estimated), (3000, false));
    });

    test('long course is compared fairly with short course', () {
      expect(first([swim('s0', 3000, course: 'lcm')]).legCs, 2940);
    });

    test('no time in the event: estimated from their other swims', () {
      final from100 = first([swim('s0', 6600, distance: 100)]);
      expect((from100.legCs, from100.estimated), (3000, true));
      final fromBack = first([swim('s0', 3450, stroke: 'back')]);
      expect((fromBack.legCs, fromBack.estimated), (3000, true));
      final all = first([swim('s0', 3000)], const RelayLeg(null, 50));
      expect((all.legCs, all.estimated), (3405, true));
    });

    test('no times at all: from age, gender and how fast the club is', () {
      final slow = relaySwimmers(list, [swim('s0', 6000)], free50);
      final fast = relaySwimmers(list, [swim('s0', 3600)], free50);
      expect(slow[1].estimated, isTrue);
      expect(slow[1].legCs, greaterThan(fast[1].legCs));
      // Nobody has a time: still works.
      expect(relaySwimmers(list, [], free50)[1].legCs, greaterThan(0));
    });
  });

  group('teams', () {
    for (final (n, k) in [(16, 4), (24, 6), (26, 6), (31, 7), (150, 37)]) {
      test('$n swimmers in $k teams are fair', () {
        final swimmers = club(n);
        final all = relaySwimmers(swimmers, timesFor(swimmers), free50);
        final teams = makeRelayTeams(all, k);
        expect(teams.length, k);
        expect({for (final t in teams) ...t.map((s) => s.id)}.length, n);
        int spread(int Function(List<RelaySwimmer>) f) {
          final v = teams.map(f).toList()..sort();
          return v.last - v.first;
        }

        expect(spread((t) => t.length), lessThanOrEqualTo(1));
        expect(spread((t) => t.where((s) => s.isBoy).length), lessThan(2));
        final girls = spread((t) => t.where((s) => !s.isBoy).length);
        expect(girls, lessThan(2));
        for (var band = 0; band < 6; band++) {
          expect(
            spread((t) => t.where((s) => relayAgeBand(s.age) == band).length),
            lessThanOrEqualTo(2),
          );
        }
        final averages = [
          for (final t in teams) t.fold(0, (a, s) => a + s.age) / t.length,
        ]..sort();
        expect(averages.last - averages.first, lessThan(2.5));
        // Expected times within 6% of each other.
        final totals = [for (final l in relayLineups(teams)) l.totalCs]..sort();
        expect(totals.last / totals.first, lessThan(1.06));
      });
    }

    for (final size in [6, 7, 8, 10]) {
      test('all strokes with teams of $size are fair', () {
        final swimmers = club(size * 4 - 1); // one team is one short
        final random = math.Random(9);
        final results = [
          for (final s in swimmers)
            for (final (stroke, slower) in const [
              ('free', 0),
              ('back', 500),
              ('breast', 1000),
              ('fly', 400),
            ])
              swim(
                s.id,
                5200 - ageOn(s.birthDate) * 130 + slower + random.nextInt(500),
                stroke: stroke,
              ),
        ];
        final all = relaySwimmers(swimmers, results, const RelayLeg(null, 50));
        expect(all.every((s) => !s.estimated), isTrue);
        final teams = makeRelayTeams(all, 4);
        final sizes = [for (final t in teams) t.length]..sort();
        expect(sizes, [size - 1, size, size, size]);
        final boys = [for (final t in teams) t.where((s) => s.isBoy).length]
          ..sort();
        expect(boys.last - boys.first, lessThan(2));
        final lineups = relayLineups(teams);
        expect(lineups.every((l) => l.order.length == size), isTrue);
        final totals = [for (final l in lineups) l.totalCs]..sort();
        expect(totals.last / totals.first, lessThan(1.03));
      });
    }

    test('training groups are spread evenly, strongest to weakest', () {
      const names = ['Devs 2', 'Devs 1', 'Juniors 1', 'Juniors 2', 'Seniors'];
      // Older swimmers in the stronger groups; no best times at all.
      final swimmers = club(30)
        ..sort((a, b) => b.birthDate.compareTo(a.birthDate));
      final groups = {
        for (final (i, s) in swimmers.indexed)
          s.id: (name: names[i ~/ 6], level: i ~/ 6 + 1),
      };
      for (final k in [5, 6, 7]) {
        final teams = makeRelayTeams(
          relaySwimmers(swimmers, [], free50, groups: groups),
          k,
        );
        final ranks = <double>[];
        for (final t in teams) {
          for (final n in names) {
            final count = t.where((s) => s.group!.name == n).length;
            expect(count, lessThanOrEqualTo(2), reason: '$k teams, $n');
          }
          ranks.add(t.fold(0, (n, s) => n + s.group!.level) / t.length);
        }
        ranks.sort();
        expect(ranks.last - ranks.first, lessThan(0.8), reason: '$k teams');
        final boys = [for (final t in teams) t.where((s) => s.isBoy).length]
          ..sort();
        expect(boys.last - boys.first, lessThan(2), reason: '$k teams');
      }
    });

    test('group line, strongest first', () {
      final list = club(3);
      final team = relaySwimmers(
        list,
        [],
        free50,
        groups: {
          's0': (name: 'Devs 2', level: 1),
          's1': (name: 'Seniors', level: 5),
          's2': (name: 'Devs 2', level: 1),
        },
      );
      expect(relayGroupLine(team), '1 Seniors, 2 Devs 2');
    });

    test('shuffle gives other teams; the same seed gives the same', () {
      final swimmers = club(24);
      final all = relaySwimmers(swimmers, timesFor(swimmers), free50);
      Set<String> ids(int seed) => {
        for (final t in makeRelayTeams(all, 6, seed: seed))
          ([for (final s in t) s.id]..sort()).join(','),
      };
      expect(ids(1), ids(1));
      expect(ids(1), isNot(ids(2)));
    });
  });

  test('order: second fastest starts, fastest ends, nobody back to back', () {
    final list = club(4);
    final all = relaySwimmers(list, [
      for (final (i, cs) in [3300, 3000, 3100, 3200].indexed) swim('s$i', cs),
    ], free50);
    expect(
      [for (final s in relayOrder(all, 4, 3150)) s.legCs],
      [3100, 3200, 3300, 3000],
    );
    final short = relayOrder(all.take(3).toList(), 4, 3150);
    expect(short.length, 4);
    expect(short.last.legCs, 3000);
    for (var i = 1; i < 4; i++) {
      expect(short[i].id, isNot(short[i - 1].id));
    }
  });

  test('suggested number of teams', () {
    expect(suggestedRelayTeams(4), 2);
    expect(suggestedRelayTeams(18), 5);
    expect(maxRelayTeams(18), 9);
  });

  test('print page escapes names and marks who swims again', () {
    final list = [
      Swimmer(
        id: 'x',
        firstName: '<b>',
        lastName: 'Cruz',
        birthDate: DateTime(2012),
        gender: 'male',
      ),
      ...club(4),
    ];
    final html = relayTeamsHtml(
      clubName: 'Club',
      day: DateTime(2026, 12, 22),
      leg: free50,
      teams: makeRelayTeams(relaySwimmers(list, [], free50), 2),
    );
    expect(html, contains('&lt;b&gt; Cruz'));
    expect(html, isNot(contains('<b> Cruz')));
    expect(html, contains('(again)'));
    expect(html, contains('Team 2'));
  });

  // ----- Screen -----

  SessionOverview session(String id, String group, int start, int marked) =>
      SessionOverview(
        sessionId: id,
        groupId: group,
        groupName: group,
        groupLevel: 2,
        date: dateOnly(),
        start: start * 60,
        end: (start + 2) * 60,
        marked: marked,
        swimmers: 12,
      );

  /// Gold: a morning and an afternoon session. Silver: afternoon.
  /// Bronze: attendance not taken.
  RelayDay day() {
    final swimmers = club(21);
    return (
      sessions: [
        session('am', 'Gold', 5, 2),
        session('pm', 'Gold', 16, 12),
        session('si', 'Silver', 16, 11),
        session('br', 'Bronze', 16, 0),
      ],
      marks: {
        'am': {'s0': 'present', 's20': 'present'},
        'pm': {
          for (var i = 0; i < 10; i++) 's$i': 'present',
          's19': 'late',
          's20': 'absent',
        },
        'si': {for (var i = 10; i < 19; i++) 's$i': 'present'},
      },
      swimmers: swimmers,
      results: timesFor(swimmers),
    );
  }

  Future<void> open(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: RelayTeamsScreen(
          key: UniqueKey(),
          club: Membership(
            clubId: 'c',
            clubName: 'Club',
            clubStatus: 'approved',
            role: 'head_coach',
            canCreateGroups: true,
            canMoveSwimmers: true,
          ),
          loader: (_) async => day(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('pick groups, make teams, edit them (${width.toInt()}px)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await open(tester, width);
      expect(find.text('Attendance not taken yet'), findsOneWidget);
      expect(find.text('Make teams'), findsNothing);

      // Afternoon replaces morning for the same group.
      await tester.tap(find.byType(Checkbox).at(0));
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.tap(find.byType(Checkbox).at(2));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox).at(0)).value, false);
      // 19 present and 1 late: late swimmers are included.
      expect(find.text('20 swimmers, 4 on each team'), findsOneWidget);
      expect(find.text('10 present, 1 late'), findsOneWidget);
      // All strokes can be picked, and big teams are fine.
      await tester.tap(find.text('All strokes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('average 50 m time'), findsOneWidget);

      await tester.tap(find.text('Make teams'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Team 5'), findsOneWidget);
      expect(find.text('Not on a team'), findsNothing);

      // Take someone off, then add them to another team.
      await tester.tap(find.textContaining(RegExp(r', \d+$')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take off the team'));
      await tester.pumpAndSettle();
      expect(find.text('Not on a team'), findsOneWidget);
      expect(find.textContaining('(again)'), findsOneWidget);
      await tester.tap(find.byType(ActionChip));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Team 1'));
      await tester.pumpAndSettle();
      expect(find.text('Not on a team'), findsNothing);
      expect(find.textContaining('(again)'), findsNothing);

      // The teams are still there after closing the page.
      await tester.pumpWidget(const SizedBox());
      await open(tester, width);
      expect(find.text('Team 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
