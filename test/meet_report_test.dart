import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/export/report_doc.dart';
import 'package:swimbase/export/zip.dart';
import 'package:swimbase/meet_report.dart';
import 'package:swimbase/models.dart';

ReportSwim _swim(
  String id,
  String first,
  String last,
  String gender,
  String stroke,
  int distance,
  int timeCs, {
  int? seed,
  int? place,
  String? division,
}) => ReportSwim(
  swimmerId: id,
  firstName: first,
  lastName: last,
  gender: gender,
  course: 'scm',
  stroke: stroke,
  distance: distance,
  timeCs: timeCs,
  seedCs: seed,
  place: place,
  division: division,
);

MeetReport _report() => MeetReport(
  teamName: 'Sample Swim Club',
  meetName: 'PAI Champs <2026> & Co',
  start: DateTime(2026, 10, 3),
  end: DateTime(2026, 10, 5),
  boysOverall: '2nd place',
  swims: [
    // Ana: gold + silver, drops 1.00 in a 50 (2 pts) and 1.00 in a 100.
    _swim('a', 'Ana', 'Ng', 'female', 'free', 50, 3000, seed: 3100, place: 1),
    _swim('a', 'Ana', 'Ng', 'female', 'back', 100, 7000, seed: 7100, place: 2),
    // Bea: gold + silver too (ties Ana), no seed.
    _swim('b', 'Bea', 'Lim', 'female', 'fly', 50, 3500, place: 1),
    _swim('b', 'Bea', 'Lim', 'female', 'breast', 50, 4000, place: 2),
    // Cy: bronze, slower than seed (no points).
    _swim('c', 'Cy', 'Sy', 'female', 'free', 50, 3300, seed: 3200, place: 3),
    // Dan: 4th, drops 2.00 in a 200 (1 pt).
    _swim('d', 'Dan', 'Uy', 'male', 'im', 200, 15000, seed: 15200, place: 4),
  ],
);

void main() {
  test('ordinals', () {
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 103].map(ordinal).toList(), [
      '1st',
      '2nd',
      '3rd',
      '4th',
      '11th',
      '12th',
      '13th',
      '21st',
      '22nd',
      '103rd',
    ]);
  });

  test('PB points: drop in seconds / (distance / 100)', () {
    final r = _report();
    expect(r.swims[0].points(), 2.0); // 1.00 / 0.5
    expect(r.swims[1].points(), 1.0); // 1.00 / 1
    expect(r.swims[4].points(), 0); // slower than seed
    expect(r.swims[5].points(), 1.0); // 2.00 / 2
  });

  test('medal tally: same medals share a place (1, 1, 2)', () {
    final lines = _report().medals('female');
    expect(
      lines.map(
        (l) => '${l.place} ${l.listName} ${l.gold}${l.silver}${l.bronze}',
      ),
      ['1 Lim, Bea 110', '1 Ng, Ana 110', '2 Sy, Cy 001'],
    );
    expect(_report().medals('male'), isEmpty);
  });

  test('medal tally by division, places without one count in A', () {
    final r = MeetReport(
      teamName: 'T',
      meetName: 'M',
      start: DateTime(2026),
      swims: [
        _swim('a', 'Ana', 'Ng', 'female', 'free', 50, 3000, place: 1),
        _swim(
          'b',
          'Bea',
          'Lim',
          'female',
          'free',
          50,
          3100,
          place: 1,
          division: 'B',
        ),
      ],
    );
    expect(r.divisions('female'), ['A', 'B']);
    expect(r.swims[1].rankLabel, '1B'); // 1st in Class B
    expect(r.swims[0].rankLabel, '1st'); // no class printed
    expect(r.medals('female', division: 'B').single.name, 'Bea Lim');
    expect(r.medals('female', division: 'A').single.name, 'Ana Ng');
  });

  test('most improved: only swimmers with points, highest first', () {
    final girls = _report().mostImproved('female');
    expect(girls.map((l) => '${l.place} ${l.name} ${l.points}'), [
      '1 Ana Ng 3.0',
    ]);
    expect(_report().mostImproved('male').single.points, 1.0);
  });

  test('summary: girls first, by last name; events in order', () {
    final blocks = _report().summary();
    expect(blocks.map((b) => b.first.name), [
      'Bea Lim',
      'Ana Ng',
      'Cy Sy',
      'Dan Uy',
    ]);
    expect(blocks[0].swims.map((s) => s.stroke), ['breast', 'fly']);
    expect(blocks[1].points, 3.0);
  });

  test('printable page escapes text and has every section', () {
    final html = reportToHtml(_report().toDoc());
    expect(html, contains('PAI CHAMPS &lt;2026&gt; &amp; CO'));
    expect(html, contains('Girls Division'));
    expect(html, contains('MOST IMPROVED SWIMMERS'));
    expect(html, contains('PERFORMANCE REPORT SUMMARY'));
    expect(html, contains('Over All Ranking – 2nd place'));
    expect(html, contains('Girls 50 Free')); // no age group saved
    expect(html, contains('background:#F2BE22')); // 1st place gold
    // Empty cells aren't underlined (no stray "_").
    expect(
      html,
      isNot(contains('text-decoration:none;text-decoration:underline')),
    );
    expect(html, contains('-1.00')); // Ana's drop
    expect(html, contains('NT')); // Bea had no seed
    expect(html, contains('1st'));
    final out = Platform.environment['REPORT_HTML_OUT'];
    if (out != null) File(out).writeAsStringSync(html);
  });

  test('medal tables only for divisions and classes with medals', () {
    final r = MeetReport(
      teamName: 'T',
      meetName: 'M',
      start: DateTime(2026),
      swims: [
        _swim(
          'a',
          'Ana',
          'Ng',
          'female',
          'free',
          50,
          3000,
          place: 2,
          division: 'B',
        ),
        _swim(
          'b',
          'Bo',
          'Lim',
          'male',
          'free',
          50,
          3100,
          place: 5,
          division: 'A',
        ),
      ],
    );
    final html = reportToHtml(r.toDoc());
    expect(html, contains('Girls Division'));
    expect(html, contains('Class B'));
    expect(html, isNot(contains('Class A')));
    expect(html, isNot(contains('Boys Division'))); // Bo has no medal
    expect(html, isNot(contains('MOST IMPROVED'))); // no seeds
    expect(html, contains('5A')); // Bo's rank in the summary
  });

  test('Word file is a valid zip with the report inside', () {
    final bytes = reportToDocx(_report().toDoc());
    // Starts like every zip and ends with the end-of-directory record.
    expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
    final text = latin1.decode(bytes, allowInvalid: true);
    expect(text, contains('word/document.xml'));
    expect(text, contains('word/header1.xml'));
    expect(text, contains('PAI CHAMPS &lt;2026&gt; &amp; CO'));
    final out = Platform.environment['REPORT_DOCX_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });

  test('CRC-32 matches the standard check value', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
  });

  test('file name drops characters files can\'t have', () {
    expect(
      reportFileName('PAI: Champs/2026', 'docx'),
      'Team Report - PAI Champs 2026.docx',
    );
  });

  test('missing seeds use the best time from before the meet', () {
    final swims = [
      _swim('a', 'Ana', 'Cruz', 'female', 'free', 100, 6500),
      _swim('a', 'Ana', 'Cruz', 'female', 'back', 50, 3500, seed: 3600),
      _swim('b', 'Ben', 'Diaz', 'male', 'free', 50, 3000),
    ];
    final earlier = [
      {
        'swimmer_id': 'a',
        'course': 'scm',
        'stroke': 'free',
        'distance': 100,
        'time_cs': 6900,
      },
      {
        'swimmer_id': 'a',
        'course': 'scm',
        'stroke': 'free',
        'distance': 100,
        'time_cs': 6700,
      },
      {
        'swimmer_id': 'a',
        'course': 'lcm',
        'stroke': 'free',
        'distance': 100,
        'time_cs': 6000,
      },
      {
        'swimmer_id': 'a',
        'course': 'scm',
        'stroke': 'back',
        'distance': 50,
        'time_cs': 3300,
      },
    ];
    final out = fillSeedsFromBests(swims, earlier);
    expect(out[0].seedCs, 6700); // fastest same course, not the LCM time
    expect(out[0].seedFromBest, isTrue);
    expect(out[0].points(), 2.0);
    expect(out[1].seedCs, 3600); // had a seed: kept
    expect(out[1].seedFromBest, isFalse);
    expect(out[2].seedCs, isNull); // no earlier time
    final html = reportToHtml(
      MeetReport(
        teamName: 'T',
        meetName: 'M',
        start: DateTime(2026, 10, 3),
        swims: out,
      ).toDoc(),
    );
    expect(html, contains('1:07.00'));
    expect(html, isNot(contains('1:07.00*')));
    expect(html, isNot(contains('best time before the meet')));
  });

  test('DQ swims: listed with DQ as rank, nothing worked out', () {
    final dq = ReportSwim.fromDqRow(
      {
        'course': 'scm',
        'stroke': 'breast',
        'distance': 100,
        'seed_cs': 9000,
        'event_group': 'Boys 13-14',
      },
      Swimmer.fromRow({
        'id': 'd',
        'club_id': 'c',
        'first_name': 'Dan',
        'last_name': 'Uy',
        'birth_date': '2012-01-01',
        'gender': 'male',
        'status': 'active',
      }),
    );
    expect(dq.dq, isTrue);
    expect(dq.rankLabel, 'DQ');
    expect(dq.dropCs, isNull);
    expect(dq.points(), 0);
    // A best time from before the meet is not used for a DQ.
    final filled = fillSeedsFromBests(
      [
        ReportSwim(
          swimmerId: 'd',
          firstName: 'Dan',
          lastName: 'Uy',
          gender: 'male',
          course: 'scm',
          stroke: 'free',
          distance: 50,
          timeCs: 0,
          dq: true,
        ),
      ],
      [
        {
          'swimmer_id': 'd',
          'course': 'scm',
          'stroke': 'free',
          'distance': 50,
          'time_cs': 3000,
        },
      ],
    );
    expect(filled.single.seedCs, isNull);
    final r = MeetReport(
      teamName: 'T',
      meetName: 'M',
      start: DateTime(2026, 10, 3),
      swims: [..._report().swims, dq, filled.single],
    );
    expect(r.dqCount, 2);
    // Dan's 200 IM points only (the DQs add nothing).
    expect(r.mostImproved('male').single.points, 1.0);
    expect(r.medals('male'), isEmpty);
    final dan = r.summary().firstWhere((b) => b.first.swimmerId == 'd');
    expect(dan.swims.length, 3);
    final html = reportToHtml(r.toDoc());
    expect(html, contains('Boys 13-14 100 Breast'));
    expect(html, contains('>DQ<'));
    expect(html, contains('1:30.00')); // the printed seed is still shown
  });
}
