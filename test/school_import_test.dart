import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/school_import_screen.dart';

// Made-up results (same sample as hytek_test.dart).
const _sample = '''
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
1  Uy, II, Mateo Luis                7 Nueva Ecija Baby Sharks Swimmi       55.00             52.68   A         25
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

Membership _club(String name) => Membership.fromRow({
  'role': 'head_coach',
  'clubs': {'id': name, 'name': name, 'status': 'approved'},
});

void main() {
  final meet = parseHytekResults(_sample, today: DateTime(2026, 11, 28));

  test('a club is found by its team name', () {
    final c = clubInFile(
      club: _club('Xavier'),
      meet: meet,
      teamNames: ['XS Swim Club'],
      swimmers: const [],
      aliases: const {},
    );
    expect(c.inFile, isTrue);
    expect(c.teamListed, isTrue);
  });

  test('a club is found by its swimmers\' names', () {
    final c = clubInFile(
      club: _club('Sharks Branch'),
      meet: meet,
      teamNames: const [],
      swimmers: const [NamedSwimmer('s1', 'Paolo Miguel', 'Santos')],
      aliases: const {},
    );
    expect(c.swimmersFound, 1);
    expect(c.inFile, isTrue);
  });

  test('a club with nobody in the file is not found', () {
    final c = clubInFile(
      club: _club('Elsewhere'),
      meet: meet,
      teamNames: ['ELSW'],
      swimmers: const [NamedSwimmer('s2', 'Nobody', 'Here')],
      aliases: const {},
    );
    expect(c.inFile, isFalse);
  });
}
