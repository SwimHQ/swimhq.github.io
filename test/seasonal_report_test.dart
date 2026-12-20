import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/seasonal_import.dart';

// A made-up Seasonal Spreadsheet Report page, laid out like Team
// Manager's: [text, x, y, width], y counting up from the bottom.
List<List<Object>> _columns(double y, List<String> distances) {
  const xs = [193.4, 227.1, 263.1, 298.4, 553.4, 659.1];
  const strokes = ['Free', 'Free', 'Free', 'Back', 'Fly', 'IM'];
  return [
    for (var i = 0; i < xs.length; i++) [distances[i], xs[i], y, 12.0],
    for (var i = 0; i < xs.length; i++) [strokes[i], xs[i] - 3, y - 12, 16.0],
  ];
}

final _page = <List<Object>>[
  ['Licensed To: Sample Swim School', 18, 566.5, 140],
  ["HY-TEK's TEAM MANAGER 8.0", 568.8, 566.5, 110],
  ['Seasonal Spreadsheet Report', 327.4, 502.7, 137],
  ['Times since: 01-Jan-26', 18, 490.9, 89],
  ['Show Short Course Only', 18, 478.1, 91],
  ..._columns(464.6, ['50', '100', '200', '100', '50', '100']),
  ['Dela Cruz, Maria Luisa', 24, 457.6, 96],
  // The meet name runs under the date, as in the real report.
  ['SAMPLE CITY INVITATIONAL MEET 2026', 24, 440.3, 150],
  ['Jun-06-26', 144, 440.3, 29],
  ['31.25', 199.6, 440.3, 16.5], // 50 Free
  ['1:10.40', 302.0, 440.3, 22], // 100 Back
  ['35.02', 559.6, 440.3, 16.5], // 50 Fly
  ['SAMPLE LEAGUE LEG 1', 24, 427.1, 80],
  ['Jul-04-26', 144, 427.1, 29],
  ['1:08.10', 230.0, 427.1, 22], // 100 Free
  ['1:20.55', 662.0, 427.1, 22], // 100 IM
  ..._columns(400.0, ['25', '50', '100', '50', '25', '100']),
  ['Santos, Juan', 24, 393.0, 50],
  ['SAMPLE LEAGUE LEG 1', 24, 375.0, 80],
  ['Jul-04-26', 144, 375.0, 29],
  ['19.80', 199.6, 375.0, 16.5], // 25 Free: not kept
  ['40.11', 230.0, 375.0, 16.5], // 50 Free
  ['49.90', 302.0, 375.0, 16.5], // 50 Back
];

String _text(List<List<List<Object>>> pages) =>
    'Seasonal Spreadsheet Report\n$seasonalWordsMarker${jsonEncode(pages)}';

void main() {
  test('reads every meet line into its event columns', () {
    final m = parseHytekResults(_text([_page]));
    expect(m.isSeasonal, isTrue);
    expect(m.isTopTimes, isTrue);
    final got = [
      for (final s in m.swims)
        '${s.lastName}/${s.firstName}|${s.meetName}|${s.date!.month}-${s.date!.day}|'
            '${s.course} ${s.distance} ${s.stroke} ${s.timeCs}',
    ];
    expect(got, [
      'Dela Cruz/Maria Luisa|SAMPLE CITY INVITATIONAL MEET 2026|6-6|scm 50 free 3125',
      'Dela Cruz/Maria Luisa|SAMPLE CITY INVITATIONAL MEET 2026|6-6|scm 100 back 7040',
      'Dela Cruz/Maria Luisa|SAMPLE CITY INVITATIONAL MEET 2026|6-6|scm 50 fly 3502',
      'Dela Cruz/Maria Luisa|SAMPLE LEAGUE LEG 1|7-4|scm 100 free 6810',
      'Dela Cruz/Maria Luisa|SAMPLE LEAGUE LEG 1|7-4|scm 100 im 8055',
      'Santos/Juan|SAMPLE LEAGUE LEG 1|7-4|scm 50 free 4011',
      'Santos/Juan|SAMPLE LEAGUE LEG 1|7-4|scm 50 back 4990',
    ]);
    expect(m.skippedEvents, ['25 Free SCM']);
    expect(m.swims.first.team, 'Sample Swim School');
    expect(m.meets.map((x) => x.name), [
      'SAMPLE CITY INVITATIONAL MEET 2026',
      'SAMPLE LEAGUE LEG 1',
    ]);
  });

  test('a swimmer carried on to the next page keeps their columns', () {
    final first = _page.sublist(
      0,
      _page.indexWhere((w) => w[0] == 'SAMPLE LEAGUE LEG 1'),
    );
    final second = <List<Object>>[
      ['Licensed To: Sample Swim School', 18, 566.5, 140],
      ['Seasonal Spreadsheet Report', 327.4, 502.7, 137],
      ['SAMPLE LEAGUE LEG 2', 24, 440.3, 80],
      ['Aug-01-26', 144, 440.3, 29],
      ['30.99', 199.6, 440.3, 16.5],
    ];
    final m = parseHytekResults(_text([first, second]));
    final last = m.swims.last;
    expect(last.lastName, 'Dela Cruz');
    expect(last.meetName, 'SAMPLE LEAGUE LEG 2');
    expect('${last.distance} ${last.stroke} ${last.timeCs}', '50 free 3099');
  });

  test('a meet cut short in the report is matched to the saved meet', () {
    final saved = [
      SavedMeet(
        '2026 Sample Country Club Gators Invitational',
        DateTime(2026, 7, 25),
        DateTime(2026, 7, 27),
      ),
      SavedMeet('Sample League Leg 1', DateTime(2026, 7, 4), null),
    ];
    expect(
      findSavedMeet(
        '2026 SAMPLE COUNTRY CLUB GATORS INVITATI',
        DateTime(2026, 7, 25),
        saved,
      )?.name,
      '2026 Sample Country Club Gators Invitational',
    );
    expect(
      findSavedMeet('SAMPLE LEAGUE LEG 1', DateTime(2026, 7, 4), saved)?.name,
      'Sample League Leg 1',
    );
    // Same name, other days: a different meet.
    expect(
      findSavedMeet('SAMPLE LEAGUE LEG 1', DateTime(2026, 8, 4), saved),
      isNull,
    );
    // Same day, other name.
    expect(
      findSavedMeet('Another Open Meet', DateTime(2026, 7, 4), saved),
      isNull,
    );
  });

  test('seed = best time from before the meet only', () {
    TimeOnRecord t(String id, int time, DateTime d, {int? seed}) =>
        TimeOnRecord(
          id: id,
          swimmerId: 's1',
          course: 'scm',
          stroke: 'free',
          distance: 50,
          timeCs: time,
          date: d,
          seedCs: seed,
        );
    final all = [
      t('mar', 3300, DateTime(2026, 3, 1)),
      t('may', 3200, DateTime(2026, 5, 20)),
      t('jun', 3100, DateTime(2026, 6, 6)),
      t('jul', 3000, DateTime(2026, 7, 4)), // after: not counted for June
      t('jun-seeded', 3150, DateTime(2026, 6, 6), seed: 3250),
    ];
    final seeds = bestsBeforeMeet(
      targets: [all[2], all[4]],
      all: all,
      meetStart: DateTime(2026, 6, 6),
    );
    expect(seeds, {'jun': 3200}); // the real seed stays
    expect(
      bestsBeforeMeet(
        targets: [all[0]],
        all: all,
        meetStart: DateTime(2026, 3, 1),
      ),
      isEmpty,
    );
  });
}
