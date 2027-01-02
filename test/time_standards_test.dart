import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/time_standards.dart';

// Lines as the app's PDF reader gives them for a national Age Band Time
// Standard (short course), shortened.
const _sample = r'''
AGE BAND NATIONAL TIME STANDARD 2026
19 YEARS OLD AND OVER
BOYS 19&OVER      50FR      100FR    200FR   400FR   800FR   1500FR    50BK     100BK    200BK     50BR     100BR    200BR     50BU    100BU    200BU    200IM    400IM
AAAA            00:23.2  00:51.3   01:54.1  04:00.2  08:38.7   16:20.5   00:26.2   00:57.9   02:04.8   00:28.5   01:03.1   02:18.5   00:24.4   00:55.0   02:03.5   02:02.9   04:29.0
BOYS-16         50FR      100FR    200FR   400FR   800FR   1500FR    50BK     100BK    200BK     50BR     100BR    200BR     50BU    100BU    200BU    200IM    400IM
AAAA            00:27.8  00:59.6   02:13.7  04:46.1  09:53.6   19:12.7   00:31.4   01:08.1   02:28.1   00:35.0   01:15.3   02:52.9   00:29.7   01:05.3   02:23.8   02:31.2   05:19.2
AAA            00:28.8  01:01.8   02:18.7  04:56.1  10:14.4   19:55.1   00:32.4   01:10.5   02:33.1   00:36.2   01:18.0   02:59.3   00:30.8   01:07.6   02:28.8   02:36.3   05:30.6
AA             00:29.8  01:03.8   02:23.4  05:06.1  10:35.2   20:34.5   00:33.4   01:12.8   02:38.3   00:37.5   01:20.6   03:05.5   00:31.8   01:09.9   02:34.4   02:42.1   05:41.9
A              00:30.8  01:05.9   02:28.1  05:16.0  10:55.9   21:14.2   00:34.6   01:15.1   02:43.5   00:38.8   01:23.3   03:11.7   00:32.9   01:11.9   02:39.3   02:47.9   05:53.2
BBBB            00:31.7  01:08.0   02:32.9  05:26.1  11:16.7   21:54.7   00:35.8   01:17.4   02:48.7   00:40.0   01:25.9   03:16.9   00:33.9   01:13.9   02:44.6   02:54.3   06:04.4
BBB            00:32.7  01:10.1   02:37.6  05:36.1  11:37.5   22:35.2   00:36.9   01:19.6   02:53.9   00:41.1   01:28.5   03:22.7   00:34.9   01:16.1   02:49.5   02:58.9   06:15.8
BB             00:33.7  01:12.2   02:42.3  05:46.2  11:58.3   23:15.7   00:38.0   01:21.9   02:59.0   00:42.4   01:31.3   03:28.6   00:36.0   01:18.6   02:54.7   03:03.1   06:27.1
B              00:34.7  01:14.3   02:47.0  05:56.3  12:19.1   23:56.2   00:39.1   01:24.2   03:04.3   00:43.6   01:33.9   03:34.4   00:37.0   01:21.6   02:59.7   03:07.2   06:38.4
CCCC            00:35.7  01:16.4   02:51.7  06:06.4  12:39.9   24:36.6   00:40.2   01:26.5   03:09.5   00:44.8   01:36.6   03:40.3   00:38.1   01:24.2   03:04.8   03:14.0   06:49.7
CCC             00:36.6  01:18.5   02:56.4  06:16.6  13:01.0   25:17.1   00:41.3   01:28.8   03:14.6   00:46.0   01:39.2   03:46.1   00:39.1   01:26.5   03:09.8   03:20.3   07:01.0
CC             00:37.6  01:20.6   03:01.6  06:28.7  13:11.3   25:56.1   00:42.3   01:31.0   03:20.0   00:46.1   01:40.0   03:46.1   00:40.1   01:26.8   03:15.9   03:24.9   07:15.1
GIRLS-6         50FR      100FR    200FR   400FR   800FR   1500FR    50BK     100BK    200BK     50BR     100BR    200BR     50BU    100BU    200BU    200IM    400IM
AAAA            00:44.0  01:44.7   03:49.7  08:24.0  17:19.7   33:40.0   00:55.1   01:59.8   04:27.4   00:56.2   02:15.6   04:24.1   00:52.3   01:55.8   04:10.3   04:11.3   09:37.0
AAA            00:49.8  01:47.8   04:02.2  08:32.9  17:50.2   34:40.1   00:56.7   02:03.4   04:36.3   00:58.0   02:20.0   04:32.1   00:54.0   01:59.0   04:20.6   04:19.4   09:43.4
AA             00:51.0  01:50.9   04:10.0  08:45.8  18:21.4   35:41.7   00:58.4   02:06.9   04:44.0   01:00.0   02:24.3   04:40.4   00:55.7   02:02.6   04:28.3   04:27.1   09:55.1
''';

void main() {
  test('reads tables, ages, levels and times', () {
    final p = parseTimeStandards(_sample, fileName: 'TIME STANDARD SCM.pdf');
    expect(p.title, 'AGE BAND NATIONAL TIME STANDARD 2026');
    expect(p.course, 'scm');
    expect(p.tables.map((t) => t.label), [
      'Boys 19 & over',
      'Boys 16',
      'Girls 6',
    ]);
    expect(p.levels.take(4), ['AAAA', 'AAA', 'AA', 'A']);
    final boys16 = p.tables[1];
    expect(boys16.levels.length, 11);
    final cut = p.cuts.firstWhere(
      (c) =>
          c.gender == 'male' &&
          c.ageMin == 16 &&
          c.stroke == 'free' &&
          c.distance == 50 &&
          c.level == 'AA',
    );
    expect(cut.timeCs, 2980);
    expect(cut.ageMax, 16);
    final over = p.cuts.firstWhere((c) => c.ageMin == 19);
    expect(over.ageMax, isNull);
    // 17 events in every row.
    expect(p.cuts.where((c) => c.ageMin == 16).length, 17 * 11);
  });

  test('level reached and the next level', () {
    final p = parseTimeStandards(_sample);
    final s = SwimmerStandard('id', 'National', 'scm', p.levels)
      ..cuts.addAll(p.cuts.where((c) => c.gender == 'male'));
    const free50 = SwimEvent('free', 50);
    // 30.20 at 16: slower than AA (29.80), faster than A (30.80).
    final m = markFor(s, free50, 16, 3020)!;
    expect(m.level, 'A');
    expect(m.nextLevel, 'AA');
    expect(m.nextTimeCs, 2980);
    expect(m.dropCs, 40);
    // Exactly on the cut counts.
    expect(markFor(s, free50, 16, 2980)!.level, 'AA');
    // Faster than AAAA: top level.
    final top = markFor(s, free50, 16, 2700)!;
    expect(top.level, 'AAAA');
    expect(top.nextLevel, isNull);
    // Slower than every level: next is the slowest one (CC here).
    final none = markFor(s, free50, 16, 4000)!;
    expect(none.level, isNull);
    expect(none.nextLevel, 'CC');
    expect(none.dropCs, 4000 - 3760);
    // 19 & over covers 25.
    expect(markFor(s, free50, 25, 2300)!.level, 'AAAA');
    // No table for 12.
    expect(markFor(s, free50, 12, 3000), isNull);
  });

  test('age labels and missing ages', () {
    expect(ageLabel(19, null), '19 & over');
    expect(ageLabel(0, 10), '10 & under');
    expect(ageLabel(11, 12), '11-12');
    const text =
        'GIRLS 10&UNDER  50FR  100FR\nA  00:40.0  01:30.0\n'
        'GIRLS 13-14  50FR  100FR\nA  00:32.0  01:10.0';
    final p = parseTimeStandards(text);
    expect(p.tables.map((t) => t.label), ['Girls 10 & under', 'Girls 13-14']);
    expect(p.missingAges, ['Girls 11', 'Girls 12']);
    expect(p.course, isNull);
  });

  test('the age is the one on Dec 31 of the current year', () {
    final birth = DateTime(2013, 12, 31);
    expect(standardAge(birth, today: DateTime.utc(2026, 12, 31)), 13);
    expect(standardAge(birth, today: DateTime.utc(2027, 1, 1)), 14);

    // A time swum at 15 is held to the age 16 table the year after.
    final p = parseTimeStandards(_sample);
    final s = SwimmerStandard('id', 'National', 'scm', p.levels)
      ..cuts.addAll(p.cuts.where((c) => c.gender == 'male'));
    final age = standardAge(
      DateTime(2011, 5, 1),
      today: DateTime.utc(2027, 1, 2),
    );
    final marks = marksForTime(
      [s],
      'scm',
      const SwimEvent('free', 50),
      age,
      3020,
    );
    expect(marks.single.level, 'A');
    expect(hasCutsFor(s, 16), isTrue);
    expect(hasCutsFor(s, 12), isFalse);
  });

  test('times run together and a heading on the title line', () {
    const text =
        'NATIONAL STANDARD  BOYS-18  50FR  100FR  200FR\n'
        'AAAA  00:23.6 00:52.301:56.4\n'
        'AAA  00:24.500:54.2  02:00.7\n';
    final p = parseTimeStandards(text);
    expect(p.tables.single.label, 'Boys 18');
    expect(p.cuts.length, 6);
    expect(p.cuts[2].timeCs, 11640);
    expect(p.cuts[4].timeCs, 5420);
  });

  test('age stuck to the first event', () {
    const text =
        '19 YEARS OLD AND OVER\n'
        'BOYS 19&OVER  50FR  100FR\nA  00:25.0  00:55.0\n'
        'BOYS-1850FR  100FR\nA  00:26.0  00:56.0\n'
        'GIRLS 10&UNDER50FR 100FR\nA  00:40.0  01:30.0\n'
        'GIRLS 11-12 50FR 100FR\nA  00:35.0  01:20.0\n';
    final p = parseTimeStandards(text);
    expect(p.tables.map((t) => t.label), [
      'Boys 19 & over',
      'Boys 18',
      'Girls 10 & under',
      'Girls 11-12',
    ]);
    expect(p.cuts.length, 8);
    expect(p.cuts[2].distance, 50);
  });

  test('tables with only the age: boys first, girls second', () {
    const text =
        'AGE BAND NATIONAL TIME STANDARD\n'
        'BOYS 19&OVER  50FR  100FR\nAAAA  00:22.95  00:51.41\n'
        'GIRLS 19&OVER  50FR  100FR\nAAAA  00:25.68  00:55.59\n'
        'AGE BAND NATIONAL TIME STANDARD\n'
        '18  50FR  100FR\nAAAA  00:23.79  00:52.38\nAAA  00:24.67  00:54.32\n'
        '18  50FR  100FR\nAAAA  00:26.54  00:56.64\nAAA  00:27.52  00:58.73\n'
        '12  50FR  100FR\nAAAA  00:27.80  01:01.11\n'
        '12  50FR  100FR\nAAAA  00:30.00  01:06.07\n';
    final p = parseTimeStandards(text);
    expect(p.tables.map((t) => t.label), [
      'Boys 19 & over',
      'Girls 19 & over',
      'Boys 18',
      'Girls 18',
      'Boys 12',
      'Girls 12',
    ]);
    expect(p.cuts.length, 16);
    expect(
      p.cuts
          .firstWhere(
            (c) => c.gender == 'female' && c.ageMin == 18 && c.level == 'AAA',
          )
          .timeCs,
      2752,
    );
  });

  test('a misprinted level is skipped, not given to everyone', () {
    // As printed for age 8 in the national PDF: AA is 39:43.29.
    const text =
        'GIRLS 8  50FR  100FR  800FR\n'
        'AAAA  00:45.21  01:36.50  15:50.29\n'
        'AAA  00:46.68  01:39.64  16:21.27\n'
        'AA  39:43.29  24:46.68  05:46.85\n'
        'A  00:49.63  01:45.93  17:23.25\n'
        'BBBB  00:51.11  01:49.08  17:54.24\n';
    final p = parseTimeStandards(text);
    expect(p.misprints, ['Girls 8 (AA)']);
    final s = SwimmerStandard('id', 'National', 'scm', p.levels)
      ..cuts.addAll(p.cuts);
    const free50 = SwimEvent('free', 50);
    final m = markFor(s, free50, 8, 5110)!;
    expect(m.level, 'BBBB');
    expect(m.nextLevel, 'A');
    expect(markFor(s, free50, 8, 5300)!.level, isNull);
    final a = markFor(s, free50, 8, 4800)!;
    expect(a.level, 'A');
    expect(a.nextLevel, 'AAA');
    // Too fast instead of too slow.
    expect(
      markFor(s, const SwimEvent('free', 800), 8, 100000)!.nextLevel,
      'AAA',
    );
  });

  test('levels with the same time both count, and a draw keeps the faster', () {
    expect(soundLevels(['A', 'B', 'C'], {'A': 10, 'B': 20, 'C': 20}), [
      'A',
      'B',
      'C',
    ]);
    expect(
      soundLevels(
        ['AAAA', 'AAA', 'AA', 'A', 'B'],
        {'AAAA': 4030, 'AAA': 4060, 'AA': 3520, 'A': 3630, 'B': 4550},
      ),
      ['AAAA', 'AAA', 'B'],
    );
  });
}
