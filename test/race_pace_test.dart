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
    // LCM 50: times at 15, 25 and 40 m whatever the split choice.
    for (final every in [25, 50]) {
      expect(
        [for (final r in goalRows(free[0], every)) r.label],
        ['50 m', '15 m', '25 m', '40 m'],
      );
    }
    final marks = lcm50Marks(3000);
    expect(marks[1], splitsPer25(3000, 50).first);
    expect(
      marks[0] < marks[1] && marks[1] < marks[2] && marks[2] < 3000,
      isTrue,
    );
    // 400 and up: by 50s even when 25s are chosen.
    final f400 = goalRows(swim('a', 'free', 400, 31020), 25);
    expect(f400.length, 1 + 8);
    expect(f400[1].label, '50 m');
    // SCM 50 keeps just its 15 m (by 50s).
    expect(
      [
        for (final r in goalRows(
          swim('a', 'free', 50, 2700, course: 'scm'),
          50,
        ))
          r.label,
      ],
      ['50 m', '15 m'],
    );
    expect(
      [for (final r in goalRows(free[1], 50)) r.label],
      ['100 m', '15 m', '50 m', '100 m'],
    );
    // Zones rows: 50 to 1500, like Miguel's sheet.
    expect(
      [for (final r in swimmerZoneRows(results, 'lcm')) r.label],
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

  test('zones come from the best time in that stroke and distance', () {
    expect(
      [for (final z in urbanchekZones) z.heading],
      ['White', 'Pink', 'Red', 'Blue', 'Purple', 'Green'],
    );
    expect(
      [for (final z in energyZones) z.heading],
      ['REC', 'EN1', 'EN2', 'EN3', 'SP1', 'SP2', 'SP3'],
    );
    // Easiest (slowest) first within each anchor; Green = the best time.
    for (final set in [urbanchekZones, energyZones]) {
      for (final fromEvent in [false, true]) {
        final f = [
          for (final z in set)
            if (z.fromEvent == fromEvent) z.timeFactor,
        ];
        for (var i = 1; i < f.length; i++) {
          expect(f[i] < f[i - 1], isTrue);
        }
      }
    }
    expect(urbanchekZones.last.timeFrom(6000), 6000);
    final results = [
      swim('a', 'free', 100, 6000),
      swim('a', 'free', 100, 6200),
      swim('a', 'free', 400, 31020),
      swim('a', 'back', 200, 15000),
    ];
    // 100 row: only Free (best 1:00.00); Back has no 100.
    expect(bestsAt(results, 'lcm', 100), {'free': 6000});
    expect(bestsAt(results, 'lcm', 200), {'back': 15000});
    final rows = swimmerZoneRows(results, 'lcm');
    expect(zoneStrokesIn(rows), ['free', 'back']);
    // White-Red come from the 200/400 pace; Blue-Green from the event best.
    expect(basesIn(results, 'lcm'), {'free': 7755, 'back': 7837});
    final r100 = rows[1];
    expect(r100.metres, 100);
    // Red 100 Free = 400 pace 1:17.55 x 1.047.
    expect(urbanchekZones[2].cell(r100, 'free'), 8119);
    // Blue 100 Free = best 100 1:00.00 x 1.065.
    expect(urbanchekZones[3].cell(r100, 'free'), 6390);
    // Back: Red from its 200; no 100 Back best, so Blue is blank.
    expect(urbanchekZones[2].cell(r100, 'back'), 8205);
    expect(urbanchekZones[3].cell(r100, 'back'), isNull);
    expect(
      [for (final z in energyZones) z.fromEvent],
      [false, false, false, true, true, true, true],
    );
    final html = swimmerZonesHtml(
      swimmerName: 'Ana',
      course: 'lcm',
      results: results,
    );
    // One zones table, no "worked out from" line, then goals per stroke.
    expect('<table'.allMatches(html).length, 3);
    expect(html, contains('<th colspan="6" class="stroke">Freestyle</th>'));
    expect(html, contains('<th colspan="6" class="stroke">Backstroke</th>'));
    expect(html, isNot(contains('400 Free 5:10.20')));
    expect(html, isNot(contains('Urbanchek colour zones')));
    expect(html, contains('>Red</th>'));
    expect(html, contains('<td>1:21.19</td>'));
    expect(html, contains('<td>1:03.90</td>'));
    final energy = swimmerZonesHtml(
      swimmerName: 'Ana',
      course: 'lcm',
      results: results,
      zones: energyZones,
    );
    expect(energy, contains('<th colspan="7" class="stroke">Freestyle</th>'));
    expect(energy, contains('>SP3</th>'));
    final g = groupZonesHtml(
      groupName: 'Varsity',
      course: 'lcm',
      rows: [
        zoneRow('Cruz, Ana', results, 'lcm', 100),
        zoneRow('Bato, Kim', const [], 'lcm', 100),
      ],
      per: 100,
    );
    expect(g, contains('Cruz, Ana'));
    expect(g, contains('1:03.90'));
  });

  test('goal and effort dropdowns pick the columns', () {
    expect(shownColumns(), allIndexes);
    expect(shownColumns(goal: 3, effort: noColumns), [0, 3]);
    expect(shownColumns(goal: noColumns, effort: 7), [0, 7]);
    final r = swim('s', 'free', 100, 6000);
    final html = goalsHtmlTables([r], 'lcm', columns: [0, 3]);
    expect(html, contains('Goal -3%'));
    expect(html, isNot(contains('Goal -1%')));
    expect(html, isNot(contains('Effort')));
  });
}
