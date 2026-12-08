import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/race_pace.dart';

SwimResult swim(
  String swimmer,
  String stroke,
  int distance,
  int cs, {
  String course = 'lcm',
}) => SwimResult(
  id: '$swimmer$stroke$distance$cs',
  swimmerId: swimmer,
  course: course,
  stroke: stroke,
  distance: distance,
  timeCs: cs,
  meetName: 'Meet',
  date: DateTime(2026, 11, 1),
);

Swimmer kid(String id, String last) => Swimmer(
  id: id,
  firstName: id,
  lastName: last,
  birthDate: DateTime(2013, 1, 1),
  gender: 'female',
);

void main() {
  test('25 splits always add up to the race time', () {
    for (final d in [50, 100, 200, 400, 800, 1500]) {
      for (final t in [2537, 6001, 13999, 99999]) {
        final s = splitsPer25(t, d);
        expect(s.length, d ~/ 25);
        expect(s.fold(0, (a, b) => a + b), t, reason: '$d $t');
        expect(splitsEvery(t, d, 50).fold(0, (a, b) => a + b), t);
        expect(splitsEvery(t, d, 100).fold(0, (a, b) => a + b), t);
      }
    }
  });

  test('first 50 fastest, then each 50 faster than the one before', () {
    final s = splitsEvery(24000, 400, 50); // 4:00.00 400
    expect(s.length, 8);
    expect(s[0] < s[1], isTrue);
    for (var i = 2; i < s.length; i++) {
      expect(s[i] < s[i - 1], isTrue, reason: 'split $i');
    }
    // 50: first 25 (dive) quicker than the second.
    final f = splitsPer25(3000, 50);
    expect(f[0] < f[1], isTrue);
  });

  test('100 split sizes for odd distances keep the last part', () {
    // 50 race: only 25s.
    expect(splitChoices(50), [25]);
    expect(splitChoices(100), [25, 50]);
    expect(splitChoices(200), [25, 50, 100]);
    expect(splitsEvery(6000, 100, 100), [6000]);
  });

  test('15 m only for 50s and 100s', () {
    expect(fifteenMetres(3000, 50), greaterThan(700));
    expect(fifteenMetres(3000, 50), lessThan(900));
    expect(fifteenMetres(6000, 100), isNotNull);
    expect(fifteenMetres(12000, 200), isNull);
  });

  test('goal and effort columns', () {
    expect(
      [for (final c in paceColumns) c.timeFrom(3000)],
      [3000, 2970, 2940, 2910, 2880, 2850, 3158, 3333, 3529, 3750],
    );
  });

  test('pace table rows with running totals', () {
    final rows = paceTable(6000, 100, 25);
    expect(rows.first.label, '15 m');
    expect(rows.first.totals, isNull);
    expect(
      [for (final r in rows.skip(1)) r.label],
      ['25 m', '50 m', '75 m', '100 m'],
    );
    expect(rows.last.totals!.first, 6000);
    expect(rows.last.totals![1], 5940);
  });

  test('group sheet: fastest first, swimmers without a time last', () {
    final lines = groupPaceLines(
      [kid('a', 'Cruz'), kid('b', 'Abad'), kid('c', 'Bato')],
      [
        swim('a', 'free', 50, 3100),
        swim('a', 'free', 50, 3050),
        swim('c', 'free', 50, 2900),
        swim('b', 'free', 50, 2500, course: 'scm'),
      ],
      'lcm',
      const SwimEvent('free', 50),
    );
    expect([for (final l in lines) l.best?.timeCs], [2900, 3050, null]);
    expect(groupSheetTime(12000, 200, 50), 3000);
    expect(groupSheetTime(3000, 50, 100), isNull);
  });

  test('printable sheets', () {
    final results = [
      swim('a', 'free', 50, 3000),
      swim('a', 'free', 100, 6000),
      swim('a', 'back', 200, 15000),
    ];
    final html = swimmerZonesHtml(
      swimmerName: 'Ana Cruz',
      course: 'lcm',
      results: results,
      every: 25,
    );
    expect(html, contains('<tr class="race"><td>100 m</td>'));
    expect(html, contains('Effort 80%'));
    expect(html, contains('landscape'));
    // By 25s: the 100 has 15 m + four 25s; the 50 has 15 m + two 25s.
    final free = goalsByStroke(results, 'lcm').first.$2;
    expect(
      [for (final r in goalRows(free[1], 25)) r.label],
      ['100 m', '15 m', '25 m', '50 m', '75 m', '100 m'],
    );
    expect(goalRows(free[1], 25).first.times.first, 6000);
    // By 50s: a 50 has only its 15 m; a 100 has two 50s.
    expect([for (final r in goalRows(free[0], 50)) r.label], ['50 m', '15 m']);
    expect(
      [for (final r in goalRows(free[1], 50)) r.label],
      ['100 m', '15 m', '50 m', '100 m'],
    );
    // Zones rows: 50 to 1500, like Miguel's sheet.
    final bases = zoneBases(results, 'lcm');
    expect(
      [for (final r in swimmerZoneRows(bases)) r.label],
      ['50', '100', '200', '400', '800', '1500'],
    );
    final g = groupPaceHtml(
      groupName: 'Varsity',
      course: 'lcm',
      event: const SwimEvent('free', 50),
      lines: [(name: 'Cruz, Ana', best: swim('a', 'free', 50, 3000))],
      per: null,
    );
    expect(g, contains('Cruz, Ana'));
    expect(g, contains('37.50'));
    expect(formatSwimTime(3750), '37.50');
  });

  test('Urbanchek zones from the best 400 Free', () {
    expect(
      [for (final z in urbanchekZones) z.label],
      [
        '91% (REC)(WHITE)',
        '94% (EN1)(PINK)',
        '96% (EN2)(RED)',
        '98% (EN3)(BLUE)',
        '102% (SP1)(PURPLE)',
        '105% (SP2)(GREEN)',
      ],
    );
    final b = zoneBase([swim('a', 'free', 400, 31020)], 'lcm')!;
    expect(b.per100Cs, 7755);
    expect(b.estimated, isFalse);
    // Red 100 = 77.55 x 1.047.
    expect(urbanchekZones[2].timeFor(b.per100Cs, 100), 8119);
    // Estimated from a 200 when there's no 400.
    final e = zoneBase([swim('a', 'free', 200, 14000)], 'lcm')!;
    expect(e.estimated, isTrue);
    expect(e.per100Cs, 7315);
    // Back from its own 200 (estimated); no 400 Back exists.
    final back = zoneBase([swim('a', 'back', 200, 14000)], 'lcm', 'back')!;
    expect(back.estimated, isTrue);
    expect(zoneBase([swim('a', 'back', 200, 14000)], 'lcm'), isNull);
    final results = [
      swim('a', 'free', 400, 31020),
      swim('a', 'back', 200, 15000),
    ];
    final bases = zoneBases(results, 'lcm');
    expect(bases.keys, ['free', 'back']);
    final html = swimmerZonesHtml(
      swimmerName: 'Ana',
      course: 'lcm',
      results: results,
    );
    // One zones table (Distance, then each stroke over its five zones),
    // then one goals table per stroke.
    expect('<table'.allMatches(html).length, 3);
    expect(html, contains('Goals by stroke'));
    expect(goalsByStroke(results, 'lcm').map((g) => g.$1), ['free', 'back']);
    expect(html, contains('<th colspan="6" class="stroke">Freestyle'));
    expect(html, contains('<th colspan="6" class="stroke">Backstroke'));
    expect(html, contains('>Red</th>'));
    expect(html, contains('>Green</th>'));
    expect(html, contains('400 m'));
    expect(html, isNot(contains('Breaststroke')));
    final g = groupZonesHtml(
      groupName: 'Varsity',
      course: 'lcm',
      rows: [
        (label: 'Cruz, Ana', bases: bases, metres: 100),
        (label: 'Bato, Kim', bases: {'free': b}, metres: 100),
      ],
      per: 100,
    );
    expect(g, contains('1:21.19'));
    expect(g, contains('No time'));
  });
}
