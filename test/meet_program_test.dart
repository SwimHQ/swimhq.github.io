import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/meet_program.dart';
import 'package:swimbase/widgets/meet_files.dart';

// Made-up names only (the repo is public).

/// A page of words like the ones pdf.js gives: [text, x, y, width].
class _Page {
  final words = <List<Object>>[];
  void put(String text, double x, double y) =>
      words.add([text, x, y, text.length * 4.0]);

  /// One swimmer line. The team and seed sit 0.9 higher than the name,
  /// like in real programs.
  void lane(
    double x,
    double y,
    int lane,
    String name,
    int age,
    String team,
    String seed,
  ) {
    put('$lane', x + 10, y);
    put(name, x + 24, y);
    put('$age', x + 122, y);
    put(team, x + 138, y + 0.9);
    put(seed, x + 230, y + 0.9);
    put('_____', x + 258, y);
  }
}

String _program() {
  final p1 = _Page()
    ..put('Some Swim Team', 18, 750)
    ..put("HY-TEK's MEET MANAGER 8.0 - 6:34 PM 12/14/2026 Page 1", 333, 750)
    ..put(
      '2026 MADE UP CHAMPIONSHIP - cop - 12/13/2026 to 12/17/2026',
      140,
      738,
    )
    ..put('Meet Program - 2026 MADE UP CHAMPIONSHIP DAY 3 AM', 160, 727)
    // Left column.
    ..put('Event 301', 18, 702)
    ..put('Boys 8-9 50 LC Meter Freestyle', 64, 702)
    ..put('Lane', 18, 690)
    ..put('Name', 44, 690)
    ..put('Heat', 18, 678)
    ..put('1 of 2 Finals', 42, 678)
    ..lane(18, 666, 1, 'Dela Cruz, Juan Miguel', 9, 'Our City', 'NT')
    ..lane(18, 655, 2, 'Reyes, Paolo', 8, 'Far City', '55.60')
    ..lane(18, 644, 3, 'Santos, Marco Luis R', 9, 'Far City', '50.15')
    // Right column starts in the middle of the event, with a heat.
    ..put('Heat', 310, 709)
    ..put('2 of 2 Finals', 334, 709)
    ..lane(310, 698, 4, 'Lopez, Ana Marie', 9, 'Our City', '42.32')
    ..lane(310, 687, 5, 'Garcia, Rico', 9, 'Other Team', '41.00')
    ..lane(310, 676, 6, 'Bautista, Leo', 8, 'Other Team', '43.00')
    ..put('Event 311', 310, 650)
    ..put('Boys 8-11 200 LC Meter Medley Relay', 356, 650)
    ..put('Heat', 310, 638)
    ..put('1 of 1 Finals Starts at 09:40 AM', 334, 638)
    ..put('3', 320, 626)
    ..put('Our City', 340, 626)
    ..put('A', 420, 626)
    ..put('2:19.79', 540, 626)
    ..put('1) Dela Cruz, Juan Miguel 9', 334, 615)
    ..put('2) Bautista, Leo 8', 440, 615)
    ..put('3) Gomez, Tim 10', 334, 604)
    ..put('4) Ramos, Sam 11', 440, 604);
  return jsonEncode([p1.words]);
}

void main() {
  test('reads two columns, a column starting with a heat, and relays', () {
    final p = parseMeetProgram(_program(), fileName: 'day3am.pdf');
    expect(p.meetName, '2026 MADE UP CHAMPIONSHIP');
    expect(p.session, 'DAY 3 AM');
    expect(p.entries, hasLength(7));
    expect(p.heats, [('301', 1), ('301', 2), ('311', 1)]);

    final first = p.entries.first;
    expect(first.name, 'Dela Cruz, Juan Miguel');
    expect(first.age, 9);
    expect(first.team, 'Our City');
    expect(first.seed, 'NT');
    expect(first.ageGroup, 'Boys 8-9');
    expect(first.race, '50 Free');
    expect(first.heatCount, 2);

    final lopez = p.entries[3];
    expect((lopez.heat, lopez.lane, lopez.seed), (2, 4, '42.32'));

    final relay = p.entries.last;
    expect(relay.isRelay, isTrue);
    expect(relay.team, 'Our City');
    expect(relay.relayLetter, 'A');
    expect(relay.seed, '2:19.79');
    expect(relay.race, '200 Med Relay');
    expect(relay.printedStart, 9 * 60 + 40);
    expect(relay.legs.map((l) => l.$1), [
      'Dela Cruz, Juan Miguel',
      'Bautista, Leo',
      'Gomez, Tim',
      'Ramos, Sam',
    ]);
  });

  test('finds our team, roster swimmers elsewhere and typed names', () {
    final p = parseMeetProgram(_program());
    final swims = findSwims(
      p,
      ProgramSearch(
        teamNames: const ['our city'],
        roster: [
          NamedSwimmer('r1', 'Rico', 'Garcia', DateTime(2017, 1, 5)),
          // Same name, wrong age: not our swimmer.
          NamedSwimmer('r2', 'Paolo', 'Reyes', DateTime(2012, 1, 5)),
        ],
        otherNames: const ['Leo Bautista'],
        meetDate: DateTime(2026, 12, 15),
      ),
    );
    expect(swims.map(swimmerLabel), [
      'Juan Miguel Dela Cruz (9)',
      'Ana Marie Lopez (9)',
      'Rico Garcia* (9)',
      'Leo Bautista* (8)',
      // The relay: every leg of our team's relay.
      'Juan Miguel Dela Cruz (9)',
      'Leo Bautista (8)',
      'Tim Gomez (10)',
      'Sam Ramos (11)',
    ]);
    expect(
      otherTeamNote([ProgramSection(p, swims, null)]),
      contains('Rico Garcia (Other Team)'),
    );

    final noRoster = findSwims(
      p,
      ProgramSearch(
        teamNames: const ['Our City'],
        roster: [NamedSwimmer('r1', 'Rico', 'Garcia', DateTime(2017, 1, 5))],
        matchRoster: false,
      ),
    );
    expect(noRoster.where((s) => s.otherTeam), isEmpty);
  });

  test('race and ready bench times', () {
    final p = parseMeetProgram(_program());
    final swims = findSwims(p, const ProgramSearch(teamNames: ['Our City']));
    estimateTimes(
      p,
      swims,
      7 * 60 + 30,
      rule: const BenchRule(heats50: 1, heats200: 1),
    );
    // Heat 1 starts the session.
    expect(swims[0].raceTime, 7 * 60 + 30);
    expect(swims[0].benchCall, 'Start of session');
    // Heat 2: heat 1's slowest seed is NT, so the event's slowest (55.60)
    // plus the change between heats.
    expect(swims[1].raceTime, 7 * 60 + 31);
    expect(swims[1].benchCall, 'Event 301, Heat 1');
    // The relay heat time is printed in the program.
    expect(swims[2].raceTime, 9 * 60 + 40);
    expect(swims[2].benchCall, 'Event 301, Heat 2');
  });

  test('small helpers', () {
    expect(parseSeconds('1:01.36'), closeTo(61.36, 0.001));
    expect(parseSeconds('NT'), isNull);
    expect(parseClock('7:30 AM'), 450);
    expect(parseClock('12:05 pm'), 725);
    expect(parseClock('13:15'), 795);
    expect(clockText(805), '1:25 PM');
    expect(fixLetters('Ibanñez'), 'Ibañez');
    final p = parseMeetProgram(_program());
    expect(eventLabel(p.entries.first), 'Event 301 Boys 50m Freestyle 8-9');
    expect(eventLabel(p.entries.last), 'Event 311 Boys 200m Medley Relay 8-11');
    expect(heatLaneLabel(p.entries.first), 'Heat 1, Lane 1');
    expect(firstLastOf('NG, Hannah Rose'), 'Hannah Rose Ng');
    expect(firstLastOf('DE Guzman, Leo III'), 'Leo III De Guzman');
    expect(
      describeEvent('Girls 12-15 200 LC Meter Freestyle').race,
      '200 Free',
    );
    expect(
      describeEvent('Mixed 10 & Under 100 SC Meter IM').ageGroup,
      'Mixed 10 & Under',
    );
  });

  test('matches the swimmers going, under any team, relay legs too', () {
    final p = parseMeetProgram(_program());
    final going = [
      NamedSwimmer('a', 'Juan', 'Dela Cruz', DateTime(2017, 5, 1)),
      NamedSwimmer('b', 'Rico', 'Garcia', DateTime(2017, 1, 5)),
      // Wrong age for the Paolo Reyes in the program.
      NamedSwimmer('c', 'Paolo', 'Reyes', DateTime(2010, 1, 5)),
    ];
    final swims = matchGoingSwimmers(
      p,
      going,
      meetDate: DateTime(2026, 12, 15),
    );
    expect(
      swims.map(
        (s) =>
            '${s.swimmerId} ${s.entry.eventNumber} H${s.entry.heat} L${s.entry.lane}',
      ),
      ['a 301 H1 L1', 'b 301 H2 L5', 'a 311 H1 L3'],
    );
    // No one ticked: the roster, but only lanes of our team names.
    final ours = matchGoingSwimmers(
      p,
      going,
      teamNames: const ['Our City'],
      meetDate: DateTime(2026, 12, 15),
    );
    expect(ours.map((s) => s.swimmerId), ['a', 'a']);
  });

  test('meet file helpers', () {
    expect(safeFileName('Day 3 (AM) program.pdf'), 'Day-3-AM-program.pdf');
    expect(titleCaseWords('DAY 3 AM'), 'Day 3 AM');
  });

  testWidgets('Heats and lanes, one line each', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: const Scaffold(
          body: MeetSwimsTable(
            rows: [
              {
                'session': 'DAY 3 AM',
                'event_number': '301',
                'race': '50 Free',
                'heat': 6,
                'lane': 5,
              },
              {
                'event_number': '311',
                'race': '200 Med Relay',
                'heat': 1,
                'lane': 3,
                'relay_team': 'Our City A',
              },
            ],
          ),
        ),
      ),
    );
    for (final line in [
      'Day 3 AM   #301 50 Free',
      'Heat 6   Lane 5',
      '#311 200 Med Relay',
      'Heat 1   Lane 3   Our City A',
    ]) {
      expect(find.text(line, findRichText: true), findsOneWidget);
    }
  });

  test('collated per swimmer', () {
    final p = parseMeetProgram(_program());
    final swims = findSwims(p, const ProgramSearch(teamNames: ['Our City']));
    final sec = ProgramSection(p, swims, null);
    final rows = swimsBySwimmer([sec]);
    expect(rows.map((r) => r.$2.swimmer), [
      'Leo Bautista',
      'Juan Miguel Dela Cruz',
      'Juan Miguel Dela Cruz',
      'Tim Gomez',
      'Ana Marie Lopez',
      'Sam Ramos',
    ]);
    final html = summaryHtml(
      title: 'T',
      subtitle: 'S',
      sections: [sec],
      bySwimmer: true,
    );
    expect(html, contains('By swimmer · 6 swims'));
    expect(html, contains('rowspan="2"'));
    expect(summaryRows([sec], bySwimmer: true)[1][1], 'Leo Bautista (8)');
  });
}
