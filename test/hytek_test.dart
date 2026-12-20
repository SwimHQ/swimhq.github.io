import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/models.dart';

// Made-up results in the two Hy-Tek layouts seen so far (names invented).
const _classic = '''
Sample Aquatics                                HY-TEK's MEET MANAGER 8.0 - 4:03 PM 21/11/2026 Page 1
Sample Swim Challenge - 21/11/2026
Results - Afternoon Session
Event 201 Boys 12-13 200 LC Meter Backstroke Top 20 QTS
3:01.09 12-13 A Class A
-- 12-13 C Class C
Name                            Age Team                            Seed Time         Finals Time             Points
A - Division
1  Santos, Paolo Miguel             12 Sample Sharks Swim Club          2:57.00           2:56.11   A         25
42.07                              2:13.51 ( )      2:56.11 (42.60)
2  DE Leon, Maria Erlza             13 XS Swim Club                     3:01.00           3:03.27   B         23
r:+0.63 41.11      1:27.81 (46.70)     3:03.27 (1:35.46)
---  Reyes, Juan                    13 XS Swim Club                       NT              DQ DQ
---  Cruz, Ben                      12 XS Swim Club                     54.70           DQ 49.68
Event 203 Girls 6-7 50 LC Meter Butterfly
Name                            Age Team                            Seed Time         Finals Time             Points
1  Sy, II, Arvin Gian                7 Nueva Ecija Baby Sharks Swimmi       55.00             52.68   A         25
Sample Aquatics                                HY-TEK's MEET MANAGER 8.0 - 4:03 PM 21/11/2026 Page 2
Sample Swim Challenge - 21/11/2026
(Event 203 Girls 6-7 50 LC Meter Butterfly)
2  Ng, Ana                           6 XS Swim Club                      49.93           1:01.03   A         18
Event 239 Mixed 11 & Under 4x50 LC Meter Backstroke Relay
Team                                 Relay                            Seed Time         Finals Time             Points
1  XS Swim Club                          A                                 NT           2:49.28             50
41.20                              2:11.42 ( )      2:49.28 (37.86)
(Event 239 Mixed 11 & Under 4x50 LC Meter Backstroke Relay)
2  Sample Sharks Swim Club               A                                 NT           2:51.65             36
---  Other Swim Club                     A                                 NT                NS
''';

const _columns = '''
Sample Federation                                        HY-TEK's MEET MANAGER 7.0 - 3:52 PM 10/3/2026 Page 1
SCHOOLS MEET at SAMPLE - 10/3/2026
Results
#1 Boys 400 Meter IM
Name                 Age  Team       Finals Time
1  Garcia, Lorenzo Emmanuel 17  XSSJ            5:35.32
2  Lim, Marco           15  XSSJ            6:07.37
#3 Boys 50 Meter Fly
Name                 Age  Team       Finals Time
1  Tan, Andre              15  XSSJ             J29.98
---  Uy, Bea              16  FA                  NS
2  Villanueva, Santiago Emmanuel
17  XSSJ                 33.45
#13 Boys 200 Meter Medley 4 X 50m Relay
Team                   Relay          Finals Time
1  XSSJ                        A              2:08.93
Lim, Marco 15           Garcia, Lorenzo Emmanuel 17
Tan, Andre 15          Reyes, Paolo 16
---  FA                          B             X2:05.36
Uy, Bea 16          Sy, Tia 15
''';

const _prelimsAndFinals = '''
Sample Meet - 21/11/2026
Event 5 Girls 50 LC Meter Freestyle
Name                            Age Team           Seed Time   Finals Time
A - Final
*1  Ng, Ana                      12 XS Swim Club     31.00       30.10
2  Lim, Bea                      12 XS Swim Club     31.50       30.50
Preliminaries
1  Ng, Ana                       12 XS Swim Club     32.00       31.00
---  Sy, Cy                      12 XS Swim Club     33.00       X33.10
''';

const _divisionOverPage = '''
Sample Meet - 21/11/2026
Event 7 Boys 10-11 50 LC Meter Butterfly
Name                            Age Team           Seed Time   Finals Time
B - Division
1  Ng, Ben                       10 XS Swim Club     41.00       40.10   B
Sample Aquatics                HY-TEK's MEET MANAGER 8.0 - 4:03 PM 21/11/2026 Page 2
Sample Meet - 21/11/2026
(Event 7 Boys 10-11 50 LC Meter Butterfly)
2  Lim, Cy                       10 XS Swim Club     42.00       41.50   B
Event 8 Girls 10-11 50 LC Meter Butterfly
1  Sy, Dee                       10 XS Swim Club     41.00       40.10
''';

void main() {
  test(
    'a class (division) carries on to the next page, not the next event',
    () {
      final meet = parseHytekResults(
        _divisionOverPage,
        today: DateTime(2026, 11, 28),
      );
      expect(
        meet.swims.map((s) => '${s.lastName}:${s.place}${s.division ?? ''}'),
        ['Ng:1B', 'Lim:2B', 'Sy:1'],
      );
    },
  );

  test('heats/prelims places and exhibition swims get no place', () {
    final meet = parseHytekResults(
      _prelimsAndFinals,
      today: DateTime(2026, 11, 28),
    );
    expect(meet.swims.map((s) => '${s.lastName}:${s.place}').toList(), [
      'Ng:1',
      'Lim:2',
      'Ng:null',
      'Sy:null',
    ]);
  });

  group('classic layout', () {
    final meet = parseHytekResults(_classic, today: DateTime(2026, 11, 28));

    test('meet name and day-first date', () {
      expect(meet.meetName, 'Sample Swim Challenge');
      expect(meet.startDate, DateTime(2026, 11, 21));
      expect(meet.dateIsGuess, isFalse);
    });

    test('reads swims with times, skips DQs, standards and splits', () {
      expect(meet.swims.map((s) => s.displayName).toList(), [
        'Paolo Miguel Santos',
        'Maria Erlza De Leon',
        'Arvin Gian Sy II',
        'Ana Ng',
      ]);
      final first = meet.swims.first;
      expect(first.lastName, 'Santos');
      expect(first.age, 12);
      expect(first.team, 'Sample Sharks Swim Club');
      expect(first.gender, 'male');
      expect(first.course, 'lcm');
      expect(first.stroke, 'back');
      expect(first.distance, 200);
      expect(first.timeCs, 17611);
      expect(meet.swims[3].timeCs, 6103);
      expect(meet.swims[3].gender, 'female');
      expect(meet.swims[3].stroke, 'fly');
    });

    test('keeps DQ swims apart, with no time and the seed if printed', () {
      expect(meet.dqSwims.map((s) => s.displayName).toList(), [
        'Juan Reyes',
        'Ben Cruz',
      ]);
      expect(meet.dqSwims.every((s) => s.dq && s.timeCs == 0), isTrue);
      expect(meet.dqSwims.map((s) => s.seedCs).toList(), [null, 5470]);
      expect(meet.dqSwims.first.stroke, 'back');
      expect(meet.dqSwims.first.distance, 200);
      expect(meet.dqSwims.first.course, 'lcm');
      expect(meet.dqSwims.first.place, isNull);
      expect(meet.swims.any((s) => s.dq), isFalse);
    });

    test('reads seed times (none for NT or a one-time layout)', () {
      expect(meet.swims.map((s) => s.seedCs).toList(), [
        17700,
        18100,
        5500,
        4993,
      ]);
    });

    test('reads places and the division they are in', () {
      // Event 201 is split into "A - Division"; event 203 isn't.
      expect(meet.swims.map((s) => s.place).toList(), [1, 2, 1, 2]);
      expect(meet.swims.map((s) => s.division).toList(), [
        'A',
        'A',
        null,
        null,
      ]);
    });

    test('nothing left out, course known', () {
      expect(meet.skippedEvents, isEmpty);
      expect(meet.needsCourse, isFalse);
    });

    test('teams with counts', () {
      expect(meet.teams.first.key, 'XS Swim Club');
      expect(meet.teams.first.value, 3); // 2 swims and a relay
    });
  });

  group('side-by-side columns layout', () {
    final meet = parseHytekResults(_columns, today: DateTime(2026, 11, 28));

    test('no seed column, no seed times', () {
      expect(meet.swims.every((s) => s.seedCs == null), isTrue);
    });

    test('date that reads both ways takes the latest past one', () {
      expect(meet.meetName, 'SCHOOLS MEET at SAMPLE');
      expect(meet.startDate, DateTime(2026, 10, 3));
      expect(meet.dateIsGuess, isTrue);
    });

    test('reads #-events, J times and wrapped names; no course given', () {
      expect(meet.swims.map((s) => '${s.displayName} ${s.timeCs}').toList(), [
        'Lorenzo Emmanuel Garcia 33532',
        'Marco Lim 36737',
        'Andre Tan 2998',
        'Santiago Emmanuel Villanueva 3345',
      ]);
      expect(meet.swims.first.stroke, 'im');
      expect(meet.swims.first.distance, 400);
      expect(meet.needsCourse, isTrue);
    });

    test('a date in the future is not picked when the other way is past', () {
      final m = parseHytekResults(
        'A Meet - 3/10/2026\n',
        today: DateTime(2026, 5, 1),
      );
      expect(m.startDate, DateTime(2026, 3, 10));
    });
  });

  group('meet days', () {
    DateTime? start(String line) =>
        parseHytekResults(line, today: DateTime(2026, 11, 28)).startDate;
    HytekMeet read(String line) =>
        parseHytekResults(line, today: DateTime(2026, 11, 28));

    test('a range "to" gives the first and last day', () {
      final m = read('Big Meet - 10/2/2026 to 10/4/2026');
      expect(m.startDate, DateTime(2026, 10, 2));
      expect(m.endDate, DateTime(2026, 10, 4));
      // Day first would be 10 Feb to 10 Apr: too long for a meet.
      expect(m.dateIsGuess, isFalse);
    });

    test('day-first range', () {
      final m = read('Big Meet - 15/11/2026 to 17/11/2026');
      expect(m.startDate, DateTime(2026, 11, 15));
      expect(m.endDate, DateTime(2026, 11, 17));
    });

    test('one-day meet has no last day', () {
      final m = read('Small Meet - 21/11/2026');
      expect(m.endDate, isNull);
      expect(start('Small Meet - 21/11/2026'), DateTime(2026, 11, 21));
    });
  });

  group('relays', () {
    test('reads relay team, time and the swimmers in order', () {
      final meet = parseHytekResults(_columns, today: DateTime(2026, 11, 28));
      expect(meet.relays, hasLength(1));
      final r = meet.relays.single;
      expect(r.team, 'XSSJ');
      expect(r.letter, 'A');
      expect(r.gender, 'male');
      expect(r.stroke, 'medley');
      expect(r.distance, 200);
      expect(r.legDistance, 50);
      expect(r.timeCs, 12893);
      expect(r.course, isNull);
      expect(r.legs.map((l) => '${l.leg} ${l.displayName} ${l.age}'), [
        '1 Marco Lim 15',
        '2 Lorenzo Emmanuel Garcia 17',
        '3 Andre Tan 15',
        '4 Paolo Reyes 16',
      ]);
      expect(meet.skippedEvents, isEmpty);
    });

    test('relays without swimmer names, age groups, NS and exhibition', () {
      final meet = parseHytekResults(_classic, today: DateTime(2026, 11, 28));
      expect(meet.relays.map((r) => '${r.team} ${r.letter} ${r.timeCs}'), [
        'XS Swim Club A 16928',
        'Sample Sharks Swim Club A 17165',
      ]);
      final r = meet.relays.first;
      expect(r.gender, 'mixed');
      expect(r.ageGroup, '11 & Under');
      // "Backstroke Relay" in the PDF is read as a medley relay.
      expect(r.stroke, 'medley');
      expect(r.label, '4x50 Medley Relay');
      expect(r.course, 'lcm');
      expect(r.legs, isEmpty);
    });

    test('numbered relay swimmers', () {
      final meet = parseHytekResults('''
Event 5 Girls 13-14 200 SC Meter Freestyle Relay
1  XSSJ  B   2:01.00   1:59.50
1) Cruz, Ana 13    2) Lim, Bea 14
3) Uy, Cara 14     4) Go, Dee 13
''');
      final r = meet.relays.single;
      expect(r.letter, 'B');
      expect(r.ageGroup, '13-14');
      expect(r.course, 'scm');
      expect(r.timeCs, 11950);
      expect(r.legs.map((l) => l.displayName), [
        'Ana Cruz',
        'Bea Lim',
        'Cara Uy',
        'Dee Go',
      ]);
    });
  });

  group('names and teams', () {
    test('normalizeName ignores accents, capitals and dots', () {
      expect(normalizeName('  Niño  DE-León Jr. '), 'nino de leon jr');
    });

    test('isOurTeam takes exact names and cut-off long names', () {
      expect(isOurTeam('xssj', ['XSSJ', 'XSSC']), isTrue);
      expect(isOurTeam('XS Swim Club', ['XSSJ']), isFalse);
      expect(
        isOurTeam('Nueva Ecija Baby Sharks Swimmi', [
          'Nueva Ecija Baby Sharks Swimming Club',
        ]),
        isTrue,
      );
      expect(isOurTeam('XS', ['XS Swim Club']), isFalse);
    });

    HytekSwim swim(String first, String last) => HytekSwim(
      lastName: last,
      firstName: first,
      age: 12,
      team: 'XSSJ',
      gender: null,
      course: 'lcm',
      stroke: 'free',
      distance: 50,
      timeCs: 3000,
      eventTitle: '',
    );

    const swimmers = [
      NamedSwimmer('a', 'Maria', 'Dela Cruz'),
      NamedSwimmer('b', 'Jose', 'Santos'),
      NamedSwimmer('c', 'Jose Mari', 'Santos'),
      NamedSwimmer('d', 'Ana', 'Lim'),
    ];

    test('matches exact names, then first name + last name', () {
      expect(matchSwimmer(swim('Maria', 'DELA CRUZ'), swimmers, {}), 'a');
      expect(
        matchSwimmer(swim('Maria Luisa C', 'Dela Cruz'), swimmers, {}),
        'a',
      );
      expect(matchSwimmer(swim('Jose Mari', 'Santos'), swimmers, {}), 'c');
      // Two Jose Santos could be meant: no guess.
      expect(matchSwimmer(swim('Jose P', 'Santos'), swimmers, {}), isNull);
      expect(matchSwimmer(swim('Bea', 'Reyes'), swimmers, {}), isNull);
    });

    test('remembered names win', () {
      expect(
        matchSwimmer(swim('Annie', 'Lim'), swimmers, {'annie lim': 'd'}),
        'd',
      );
      expect(
        matchSwimmer(swim('Annie', 'Lim'), swimmers, {'annie lim': 'gone'}),
        isNull,
      );
    });

    test('likely swimmers: same last name first', () {
      final likely = likelySwimmers("Annie", "Lim", swimmers);
      expect(likely.map((s) => s.id), ['d']);
    });
  });
  group('Top Times reports', () {
    // Made-up Team Manager report (names invented).
    const report = '''
Licensed To: Sample Swim School                                        HY-TEK's TEAM MANAGER 8.0 11/29/2026 Page 1
Individual Top Times
Show Short Course Only
Time        P/F/S               Event
Lia Mae Dela Cruz (10) 10/17/2014 W                                        XSSC
18.68  S                F               25  Free                       4/26/2025   Spring Meet 2025
32.22  S                F               50  Free                        9/5/2026   City  Open
1:24.07  S                F              100  IM                        10/2/2026   National Short Course Champs
x44.63  S L              F               50  Back                      5/23/2026   Ultra Meet 2026
9:15.17  S S              F              800  Free                       3/17/2026   Seniors Meet
Carlo Von Benito Tan (13) 4/30/2012 M                                        XSSC
2:56.31  S                P              200  Free                       7/25/2026   Gators Invitational
Licensed To: Sample Swim School                                        HY-TEK's TEAM MANAGER 8.0 11/29/2026 Page 2
Individual Top Times
Show Short Course Only
Time        P/F/S               Event
Carlo Von Benito Tan (13) 4/30/2012 M                                        XSSC
1:43.07  S                F              100  Back                      7/25/2026   Gators Invitational
''';

    test('reads each best time with its own meet and date', () {
      final meet = parseHytekResults(report);
      expect(meet.isTopTimes, isTrue);
      expect(meet.meetName, 'Top times report (short course)');
      expect(meet.swims, hasLength(5));
      final lia = meet.swims.first;
      expect(lia.firstName, 'Lia Mae');
      expect(lia.lastName, 'Dela Cruz');
      expect(lia.birthDate, DateTime(2014, 10, 17));
      expect(lia.gender, 'female');
      expect(lia.team, 'XSSC');
      expect(lia.course, 'scm');
      expect(lia.stroke, 'free');
      expect(lia.distance, 50);
      expect(lia.timeCs, 3222);
      expect(lia.meetName, 'City Open');
      expect(lia.date, DateTime(2026, 9, 5));
      expect(meet.swims[1].stroke, 'im');
      // A lead-off swim counts; an exhibition swim is kept like in results.
      expect(meet.swims[2].timeCs, 4463);
      final carlo = meet.swims.where((s) => s.lastName == 'Tan').toList();
      expect(carlo, hasLength(2));
      expect(carlo.first.firstName, 'Carlo Von Benito');
      expect(carlo.first.gender, 'male');
      expect(meet.startDate, DateTime(2026, 5, 23));
      expect(meet.endDate, DateTime(2026, 10, 2));
    });

    test('leaves out 25s and splits', () {
      final meet = parseHytekResults(report);
      expect(meet.skippedEvents, ['25 Free SCM', '800 Free (split)']);
    });

    test('reads the "all times" report too', () {
      final meet = parseHytekResults('''
Licensed To: Sample Swim School                                        HY-TEK's TEAM MANAGER 8.0 11/29/2026 Page 1
Individual Top Times
Times since: 29-Nov-20
Number of Top Times: All Show Long Course Only
Time        P/F/S               Event
Lia Mae Dela Cruz (10) 10/17/2014 W                                        XSSC
33.84  L                F               50  Free                      11/21/2026   Swim Challenge
35.27  L                F               50  Free                        5/1/2026   Long Course Championship 2026
1:16.21  L                F              100  Free                      11/21/2026   Swim Challenge
''');
      expect(meet.isTopTimes, isTrue);
      expect(meet.meetName, 'Top times report (long course)');
      expect(meet.swims, hasLength(3));
      expect(meet.swims[1].timeCs, 3527);
      expect(meet.swims[1].date, DateTime(2026, 5, 1));
      expect(meet.swims.every((s) => s.course == 'lcm'), isTrue);
    });

    test('reads day-first dates', () {
      final meet = parseTopTimes('''
Individual Top Times
Show Long Course Only
Ana Reyes (9) 21/06/2016 W   XSSC
40.80  L   F   50  Free   21/05/2026   Best Times Editor
''');
      expect(meet.swims.single.birthDate, DateTime(2016, 6, 21));
      expect(meet.swims.single.date, DateTime(2026, 5, 21));
      expect(meet.swims.single.course, 'lcm');
    });

    test('finds a swimmer by birthday when the app has a shorter name', () {
      final meet = parseHytekResults(report);
      final carlo = meet.swims.last;
      final swimmers = [
        NamedSwimmer('c', 'Carlo', 'Tan', DateTime(2012, 4, 30)),
        NamedSwimmer('l', 'Lia', 'Cruz', DateTime(2014, 10, 17)),
      ];
      expect(matchSwimmer(carlo, swimmers, const {}), 'c');
      // Same birthday and surname: found even with a different first name.
      expect(matchSwimmer(meet.swims.first, swimmers, const {}), 'l');
      // A different birthday is not enough on its own.
      expect(
        matchSwimmer(meet.swims.first, [
          NamedSwimmer('l', 'Lia', 'Cruz', DateTime(2014, 10, 18)),
        ], const {}),
        isNull,
      );
    });
  });

  group('Relay Top Times reports', () {
    // Made-up names, laid out the way the app reads a Team Manager
    // "Relay Top Times" PDF.
    const report = '''
Licensed To: Sample Swim School                    HY-TEK's TEAM MANAGER 8.0 12/5/2026 Page 1
Relay Top Times
Show Long Course Only
Time        P/F/S  Relay
Women 12&U 200 Medley Relay
1    3:01.20 L          F      A Relay              SSC              7/25/2026    Summer Invitational 2026
Ana Reyes (11)                      Bea Santos (8)                   Cara Lim (10)              Dina Uy (11)
Men 13&O 400 Free Relay
1    4:16.01 L          F      A Relay              SSC              9/19/2026    Age Group LC Meet 2026
Eli Cruz (13)            Fred Go (16)              Gab Sy, II (16)          Hal Tan (17)
Men 300 Free Relay
1    2:47.50 L          F      A Relay              SSC               4/5/2025    Inter-School Games 2025
Ian Ong (13)       Jon Li (15)       Kim Ko (16)       Leo Lu (18)
Max Ma (18)        Ned Ng (17)
Mixed 11&U 200 Back Relay
1    3:09.01 L          F      A Relay              SSC             11/21/2026    10ft Swim Challenge
''';

    test('reads each relay with its own meet, date and swimmers', () {
      final meet = parseHytekResults(report, today: DateTime(2026, 12, 5));
      expect(meet.isTopTimes, isTrue);
      expect(meet.swims, isEmpty);
      expect(meet.relays.length, 4);
      final first = meet.relays.first;
      expect(first.gender, 'female');
      expect(first.ageGroup, '12&U');
      expect(first.label, '4x50 Medley Relay');
      expect(first.course, 'lcm');
      expect(first.timeCs, 18120);
      expect(first.team, 'SSC');
      expect(first.letter, 'A');
      expect(first.meetName, 'Summer Invitational 2026');
      expect(first.date, DateTime(2026, 7, 25));
      expect(first.legs.map((l) => '${l.displayName} ${l.age}'), [
        'Ana Reyes 11',
        'Bea Santos 8',
        'Cara Lim 10',
        'Dina Uy 11',
      ]);
      expect(meet.relays[1].label, '4x100 Freestyle Relay');
      expect(meet.relays[1].legs[2].lastName, 'Sy II');
      expect(meet.startDate, DateTime(2025, 4, 5));
      expect(meet.endDate, DateTime(2026, 11, 21));
    });

    test('swimmers over two lines, and a relay without swimmers', () {
      final meet = parseHytekResults(report, today: DateTime(2026, 12, 5));
      expect(meet.relays[2].legs.length, 6);
      expect(meet.relays[2].label, '6x50 Freestyle Relay');
      final back = meet.relays[3];
      expect(back.stroke, 'medley');
      expect(back.gender, 'mixed');
      expect(back.legs, isEmpty);
    });

    test('a result line it can\'t read doesn\'t add swimmers above', () {
      const odd = '''
Relay Top Times
Show Short Course Only
Mixed 13&O 100 Medley Relay
1    1:05.20 S          F      A Relay              SSC              3/1/2026    Spring Meet
Ana Reyes (13)        Bea Santos (14)        Cara Lim (13)        Dina Uy (15)
2    1:09.90 S          F      B Relay              SSC
Eli Cruz (13)        Fred Go (14)        Gab Sy (13)        Hal Tan (15)
Ian Ong (13)        Jon Li (14)        Kim Ko (13)        Leo Lu (15)
''';
      final meet = parseHytekResults(odd, today: DateTime(2026, 12, 5));
      expect(meet.relays.length, 1);
      expect(meet.relays.first.label, '4x25 Medley Relay');
      expect(meet.relays.first.legs.length, 4);
    });

    test('odd leg counts fall back to 4 legs', () {
      expect(relayEventName('medley', 100, 8), '4x25 Medley Relay');
      expect(relayEventName('free', 300, 50), '6x50 Freestyle Relay');
      expect(relayEventName('free', 200, 0), '4x50 Freestyle Relay');
    });

    test('age categories come from the age tag', () {
      expect(relayAgeCategory('12&U'), '12U');
      expect(relayAgeCategory('10&U'), '12U');
      expect(relayAgeCategory('7-10'), '12U');
      expect(relayAgeCategory('8 & Under'), '12U');
      expect(relayAgeCategory('13&U'), '13O');
      expect(relayAgeCategory('13&O'), '13O');
      expect(relayAgeCategory('11-14'), '13O');
      expect(relayAgeCategory(''), '13O');
    });
  });

  group('record and qualifying marks after a time', () {
    // Made-up lines in the layout of a national championship's results,
    // where a time that broke the meet record ends in "R".
    const text = '''
Sample Aquatics Swim Team HY-TEK's MEET MANAGER 8.0 - 6:00 PM 12/17/2026 Page 1
SAMPLE NATIONAL CHAMPIONSHIP - 12/13/2026 to 12/17/2026
Results
Event 109 Boys 14-15 100 LC Meter Freestyle
Meet Record: 54.10 R 10/26/2025 Some Swimmer
Name Age Team Finals Time
1 Reyes, Juan Paolo 15 Sample City 53.20R
25.99 27.21
2 Tan, Marco Luis 14 Sample City 53.93R
26.35 27.58
3 Cruz, Ben 14 Other City 55.00
26.80 28.20
4 Lim, Andre 15 Other City 55.30q
5 Uy, Leo 15 Other City 55.41 *
Event 509 Boys 14-15 200 LC Meter Freestyle
Name Age Team Finals Time
3 Tan, Marco Luis 14 Sample City 1:58.98R
28.45 30.87 30.67 28.99
''';
    final meet = parseHytekResults(text, today: DateTime(2026, 12, 18));

    test('a time ending in R (meet record) is still read, with its place', () {
      final tan = meet.swims.where((s) => s.lastName == 'Tan').toList();
      expect(tan.length, 2);
      expect(tan[0].timeCs, 5393);
      expect(tan[0].place, 2);
      expect(tan[1].timeCs, 11898);
      expect(tan[1].place, 3);
    });

    test('q and other marks are read too, and every swimmer is kept', () {
      expect(meet.swims.length, 6);
      expect(meet.swims.firstWhere((s) => s.lastName == 'Lim').timeCs, 5530);
      expect(meet.swims.firstWhere((s) => s.lastName == 'Uy').timeCs, 5541);
    });

    test('the course letter is still read before a mark', () {
      final m = parseHytekResults('''
Sample - 21/11/2026
Results
Event 1 Boys 50 Meter Freestyle
1 Reyes, Juan 15 Sample City 29.84LR
''', today: DateTime(2026, 12, 18));
      expect(m.swims.single.timeCs, 2984);
      expect(m.swims.single.course, 'lcm');
    });
  });
}
