/// A club's own Word templates for its attendance and meet reports.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'attendance_report.dart';
import 'export/report_doc.dart';
import 'export/word_template.dart';
import 'logic.dart';
import 'meet_report.dart';
import 'widgets/common.dart' show db;

/// The reports a club can have its own template for. The names are the ones
/// in the database.
enum TemplateKind {
  attendance('Attendance report', _attendanceSpots),
  meet('Meet report', _meetSpots);

  const TemplateKind(this.title, this.spots);
  final String title;
  final TemplateSpots spots;
}

/// The biggest template a club can upload (2 MB).
const maxTemplateSize = 2 * 1024 * 1024;

/// An uploaded template, without the file itself.
typedef TemplateInfo = ({String fileName, DateTime uploaded});

class ReportTemplates {
  ReportTemplates._();

  /// The club's templates; none before their SQL is run.
  static Future<Map<TemplateKind, TemplateInfo>> load(String clubId) async {
    try {
      final rows = await db
          .from('club_report_templates')
          .select('kind, file_name, updated_at')
          .eq('club_id', clubId);
      return {
        for (final r in rows)
          TemplateKind.values.byName(r['kind'] as String): (
            fileName: r['file_name'] as String,
            uploaded: DateTime.parse(r['updated_at'] as String).toLocal(),
          ),
      };
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205' || e.code == '42P01') return const {};
      rethrow;
    }
  }

  /// The Word file itself.
  static Future<Uint8List> file(String clubId, TemplateKind kind) async {
    final row = await db
        .from('club_report_templates')
        .select('content')
        .eq('club_id', clubId)
        .eq('kind', kind.name)
        .single();
    return base64Decode(row['content'] as String);
  }

  /// Checks a picked file and saves it (head coach only). Throws a
  /// [TemplateException] that says what to fix.
  static Future<void> save(
    String clubId,
    TemplateKind kind,
    String fileName,
    Uint8List docx,
  ) async {
    if (docx.length > maxTemplateSize) {
      throw const TemplateException(
        'That file is bigger than 2 MB. Please use smaller pictures in it.',
      );
    }
    WordTemplate(docx).check(kind.spots);
    await _send(clubId, kind, fileName, base64Encode(docx));
  }

  /// Back to SwimHQ's own report only.
  static Future<void> remove(String clubId, TemplateKind kind) =>
      _send(clubId, kind, null, null);

  static Future<void> _send(
    String clubId,
    TemplateKind kind,
    String? fileName,
    String? content,
  ) => db.rpc(
    'save_report_template',
    params: {
      'p_club_id': clubId,
      'p_kind': kind.name,
      'p_file_name': fileName,
      'p_content': content,
    },
  );
}

// ----- Attendance report -----------------------------------------------

const _attendanceSpots = TemplateSpots(
  anywhere: {
    'club name': 'The team name on the report',
    'period': 'All the months picked, like August - October 2026',
    'groups': 'The groups picked, or Whole club',
    'date': 'The day the report is made',
  },
  pageOnly: {
    'month': 'The month of this page, or Overall and the months',
    'training sessions': 'How many sessions were held',
    'number of swimmers': 'How many swimmers are listed',
  },
  lists: {
    'One row for each swimmer': {
      'rank': 'Their place, or - when not ranked',
      'swimmer': 'Last name, First name',
      'percent': 'Attendance, like 73%',
      'attendance': 'Like 19/26',
      'sessions attended': 'Like 19',
      'sessions counted': 'Like 26',
      'venues': 'Sessions at each venue',
      'late': 'Times late',
      'early up': 'Times out early',
    },
  },
);

/// The club's own attendance report: a page for each month, then Overall.
Uint8List fillAttendanceTemplate(
  Uint8List template,
  AttendanceReport report,
  DateTime today,
) => WordTemplate(template).fill(
  _attendanceSpots,
  {
    'club name': report.teamName,
    'period': monthRangeLabel(report.from, report.to),
    'groups': report.groupsLabel ?? 'Whole club',
    'date': formatDate(today),
  },
  [
    for (final p in report.pages)
      TemplatePage(
        {
          'month': p.title,
          'training sessions': '${p.sessions}',
          'number of swimmers': '${p.rows.length}',
        },
        {
          'One row for each swimmer': (_) => [
            for (final r in p.rows)
              {
                'rank': r.rankLabel,
                'swimmer': r.name,
                'percent': '${r.percent}%',
                'attendance': r.total,
                'sessions attended': halfCount(r.attended),
                'sessions counted': halfCount(r.outOf),
                'venues': [
                  for (final (i, v) in p.venues.indexed)
                    if (r.byVenue[i] > 0) '$v ${r.byVenue[i]}',
                ].join(', '),
                'late': '${r.late}',
                'early up': '${r.earlyUp}',
              },
          ],
        },
      ),
  ],
);

// ----- Meet report ------------------------------------------------------

const _meetSpots = TemplateSpots(
  anywhere: {
    'club name': 'The team name on the report',
    'meet name': 'The name of the meet',
    'meet dates': 'Like 5 - 6 Dec 2026',
    'course': 'Long course (LCM) or Short course (SCM)',
    'boys overall ranking': 'What you typed for the boys',
    'girls overall ranking': 'What you typed for the girls',
    'number of swimmers': 'How many swimmers raced',
    'number of swims': 'How many swims they had',
    'number of medals': '1st, 2nd and 3rd places together',
    'date': 'The day the report is made',
  },
  lists: {
    'One row for each swim': {
      'number': 'Counts the swimmers',
      'swimmer': 'First and last name, on their first swim',
      'swimmer points': 'All their points, on their first swim',
      'event': 'Like Girls 100 Breast',
      'seed time': 'Time before the race, or NT',
      'finals time': 'Time in the race, or DQ',
      'improvement': 'Time dropped, like -1.25',
      'points': 'Improvement points for the swim',
      'place': 'Like 1st, or 1B in Class B',
    },
    'One row for each boy with a medal': {
      'boys medal rank': 'Place in the medal tally',
      'boys medal name': 'First and last name',
      'boys medal class': 'Splits the tally by class (A, B, C)',
      'boys gold': 'Gold medals',
      'boys silver': 'Silver medals',
      'boys bronze': 'Bronze medals',
      'boys medals': 'All their medals',
    },
    'One row for each girl with a medal': {
      'girls medal rank': 'Place in the medal tally',
      'girls medal name': 'First and last name',
      'girls medal class': 'Splits the tally by class (A, B, C)',
      'girls gold': 'Gold medals',
      'girls silver': 'Silver medals',
      'girls bronze': 'Bronze medals',
      'girls medals': 'All their medals',
    },
    'One row for each boy who improved': {
      'boys improved rank': 'Place in Most improved',
      'boys improved name': 'First and last name',
      'boys improved points': 'Improvement points at the meet',
    },
    'One row for each girl who improved': {
      'girls improved rank': 'Place in Most improved',
      'girls improved name': 'First and last name',
      'girls improved points': 'Improvement points at the meet',
    },
  },
);

/// The club's own meet report.
Uint8List fillMeetTemplate(
  Uint8List template,
  MeetReport report,
  DateTime today,
) {
  String medalCount(int n) => n == 0 ? '' : '$n';
  TemplateRows medals(String gender, String who) => (used) {
    final split = used.contains('$who medal class') && report.hasDivisions;
    return [
      for (final d in split ? report.divisions(gender) : [null])
        for (final l in report.medals(gender, division: d))
          {
            '$who medal rank': '${l.place}',
            '$who medal name': l.name,
            '$who medal class': d ?? '',
            '$who gold': medalCount(l.gold),
            '$who silver': medalCount(l.silver),
            '$who bronze': medalCount(l.bronze),
            '$who medals': '${l.total}',
          },
    ];
  };
  TemplateRows improved(String gender, String who) =>
      (_) => [
        for (final l in report.mostImproved(gender))
          {
            '$who improved rank': '${l.place}',
            '$who improved name': l.name,
            '$who improved points': pointsText(l.points),
          },
      ];
  final swimmers = report.summary();
  return WordTemplate(template).fill(
    _meetSpots,
    {
      'club name': report.teamName,
      'meet name': report.meetName,
      'meet dates': formatDateRange(report.start, report.end),
      'course': report.courseLabel,
      'boys overall ranking': report.boysOverall.trim(),
      'girls overall ranking': report.girlsOverall.trim(),
      'number of swimmers': '${swimmers.length}',
      'number of swims': '${report.swims.length}',
      'number of medals':
          '${report.swims.where((s) => s.place != null && s.place! <= 3).length}',
      'date': formatDate(today),
    },
    [
      TemplatePage(const {}, {
        'One row for each swim': (_) => [
          for (final (n, b) in swimmers.indexed)
            for (final (i, s) in b.swims.indexed)
              {
                'number': i == 0 ? '${n + 1}' : '',
                'swimmer': i == 0 ? s.name : '',
                'swimmer points': i == 0 && b.points > 0
                    ? pointsText(b.points)
                    : '',
                'event': s.eventLabel,
                'seed time': s.seedCs == null
                    ? 'NT'
                    : formatSwimTime(s.seedCs!),
                'finals time': s.dq ? 'DQ' : formatSwimTime(s.timeCs),
                'improvement': s.dropCs == null
                    ? ''
                    : '-${formatSwimTime(s.dropCs!)}',
                'points': s.dropCs == null
                    ? ''
                    : pointsText(s.points(report.rule)),
                'place': s.rankLabel,
              },
        ],
        'One row for each boy with a medal': medals('male', 'boys'),
        'One row for each girl with a medal': medals('female', 'girls'),
        'One row for each boy who improved': improved('male', 'boys'),
        'One row for each girl who improved': improved('female', 'girls'),
      }),
    ],
  );
}

// ----- Examples to start from -------------------------------------------

/// A ready template a club can open in Word and change.
Uint8List exampleTemplate(TemplateKind kind) => reportToDocx(
  ReportDoc(
    title: '${kind.title} template',
    headerLines: ['{{club name}}', kind.title],
    blocks: switch (kind) {
      TemplateKind.attendance => [
        _title('{{month}}'),
        ReportText(
          '{{groups}}, {{training sessions}} training sessions',
          center: true,
        ),
        _table(
          ['Rank', 'Swimmer', '%', 'Attendance', 'Venues', 'Late', 'Early Up'],
          [
            'rank',
            'swimmer',
            'percent',
            'attendance',
            'venues',
            'late',
            'early up',
          ],
          [9, 27, 12, 15, 21, 8, 9],
        ),
      ],
      TemplateKind.meet => [
        _title('{{meet name}}'),
        ReportText('{{meet dates}}', center: true),
        for (final who in ['boys', 'girls']) ...[
          _title('${who == 'boys' ? 'Boys' : 'Girls'} medals'),
          _table(
            ['Rank', 'Name', 'Gold', 'Silver', 'Bronze'],
            [
              '$who medal rank',
              '$who medal name',
              '$who gold',
              '$who silver',
              '$who bronze',
            ],
            [18, 34, 16, 16, 16],
          ),
        ],
        ReportPageBreak(),
        _title('Most improved'),
        _table(
          ['Rank', 'Boys', 'Points', 'Rank', 'Girls', 'Points'],
          [
            for (final who in ['boys', 'girls'])
              for (final what in ['rank', 'name', 'points'])
                '$who improved $what',
          ],
          [14, 22, 14, 14, 22, 14],
        ),
        ReportPageBreak(),
        _title('Every swim'),
        _table(
          ['Name', 'Event', 'Seed', 'Finals', 'Improvement', 'Points', 'Place'],
          [
            'swimmer',
            'event',
            'seed time',
            'finals time',
            'improvement',
            'points',
            'place',
          ],
          [21, 23, 10, 10, 15, 11, 10],
        ),
      ],
    },
  ),
);

ReportText _title(String text) =>
    ReportText(text, bold: true, center: true, size: 13, spaceBefore: 6);

ReportTable _table(List<String> header, List<String> spots, List<num> widths) =>
    ReportTable(
      header: [for (final h in header) ReportCell(h)],
      rows: [
        [for (final s in spots) ReportCell('{{$s}}')],
      ],
      widths: widths,
    );
