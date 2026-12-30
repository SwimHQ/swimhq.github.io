// The Meet report (Team Performance Report): a medal tally, the most
// improved swimmers and every swim, for one meet. Laid out like the
// "Swim Meet Report Template" sheet, and saved as Word or PDF.

import 'dart:typed_data';

import 'export/report_doc.dart';
import 'improvement_rule.dart';
import 'logic.dart';
import 'models.dart';

/// One swim in the report.
class ReportSwim {
  ReportSwim({
    required this.swimmerId,
    required this.firstName,
    required this.lastName,
    required this.gender,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.timeCs,
    this.seedCs,
    this.place,
    this.division,
    this.eventGroup,
    this.seedFromBest = false,
    this.dq = false,
  });

  /// A swim_results row (read with `*`), with its swimmer.
  factory ReportSwim.fromRow(Map<String, dynamic> row, Swimmer swimmer) =>
      ReportSwim.fromReportRow({...row, ..._names(swimmer)});

  /// A dq_swims row: a disqualified swim, with its swimmer. It is listed
  /// with "DQ" as the time and rank, and nothing is worked out from it.
  factory ReportSwim.fromDqRow(Map<String, dynamic> row, Swimmer swimmer) =>
      ReportSwim.fromReportRow({...row, ..._names(swimmer)}, dq: true);

  /// A row with the swimmer's name in it (from club_last_meet_report).
  factory ReportSwim.fromReportRow(
    Map<String, dynamic> row, {
    bool dq = false,
  }) => ReportSwim(
    swimmerId: row['swimmer_id'] as String,
    firstName: row['first_name'] as String,
    lastName: row['last_name'] as String,
    gender: row['gender'] as String,
    course: row['course'] as String,
    stroke: row['stroke'] as String,
    distance: (row['distance'] as num).toInt(),
    timeCs: dq ? 0 : (row['time_cs'] as num).toInt(),
    seedCs: (row['seed_cs'] as num?)?.toInt(),
    place: dq ? null : (row['place'] as num?)?.toInt(),
    division: dq ? null : row['division'] as String?,
    eventGroup: row['event_group'] as String?,
    dq: dq,
  );

  static Map<String, dynamic> _names(Swimmer s) => {
    'swimmer_id': s.id,
    'first_name': s.firstName,
    'last_name': s.lastName,
    'gender': s.gender,
  };

  final String swimmerId;
  final String firstName;
  final String lastName;
  final String gender; // male or female
  final String course;
  final String stroke;
  final int distance;
  final int timeCs;
  final int? seedCs;
  final int? place;
  final String? division;

  /// "Women 11-12" as printed in the results, when it was saved.
  final String? eventGroup;

  /// True when the results had no seed time, so [seedCs] is the swimmer's
  /// best time in this event from before the meet.
  final bool seedFromBest;

  /// Disqualified: no time, no drop, no points, no medal; "DQ" as rank.
  final bool dq;

  /// This swim with [cs] (a best time from before the meet) as its seed.
  ReportSwim withBestSeed(int cs) => ReportSwim(
    swimmerId: swimmerId,
    firstName: firstName,
    lastName: lastName,
    gender: gender,
    course: course,
    stroke: stroke,
    distance: distance,
    timeCs: timeCs,
    seedCs: cs,
    place: place,
    division: division,
    eventGroup: eventGroup,
    seedFromBest: true,
  );

  /// "Women 11-12 100 Breast", or "Girls 100 Breast" when the age group
  /// wasn't saved.
  String get eventLabel =>
      '${eventGroup ?? (gender == 'male' ? 'Boys' : 'Girls')} ${event.label}';

  String get name => '$firstName $lastName'.trim();
  String get listName => listNameOf(firstName, lastName);
  SwimEvent get event => SwimEvent(stroke, distance);

  /// How much faster than the seed, in hundredths. Null when there was no
  /// seed or the swim wasn't faster.
  int? get dropCs =>
      !dq && seedCs != null && timeCs < seedCs! ? seedCs! - timeCs : null;

  /// Personal best points, counted with the club's Most improved [rule].
  /// 0 without a drop.
  double points([ImprovementRule rule = ImprovementRule.standard]) =>
      dq ? 0 : rule.pointsX100(seedCs, timeCs, distance) / 100;

  /// "1st", "2nd"... When the results split the event into classes
  /// (A, B, C), the place with the class instead: 1st in Class B is "1B".
  String get rankLabel {
    if (dq) return 'DQ';
    final p = place;
    if (p == null) return '';
    return division == null ? ordinal(p) : '$p${division!}';
  }
}

/// 1 -> "1st", 2 -> "2nd", 11 -> "11th", 23 -> "23rd".
String ordinal(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  final suffix = teen
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$suffix';
}

/// A number of points for people: 1.5 -> "1.50".
String pointsText(double p) => p.toStringAsFixed(2);

/// One line of a medal tally.
class MedalLine {
  MedalLine(this.name, this.listName, this.gold, this.silver, this.bronze);
  final String name;
  final String listName;
  final int gold;
  final int silver;
  final int bronze;
  int place = 0;
  int get total => gold + silver + bronze;
}

/// One line of Most improved.
class ImprovedLine {
  ImprovedLine(this.name, this.listName, this.points);
  final String name;
  final String listName;
  final double points;
  int place = 0;
}

/// One swimmer's swims in the Performance summary.
class SwimmerBlock {
  SwimmerBlock(this.first, this.swims, this.points);
  final ReportSwim first;
  final List<ReportSwim> swims;

  /// All their personal best points together.
  final double points;
}

/// Everything in one meet's report.
class MeetReport {
  MeetReport({
    required this.teamName,
    required this.meetName,
    required this.start,
    this.end,
    required this.swims,
    this.boysOverall = '',
    this.girlsOverall = '',
    this.logo,
    this.schoolLogo,
    this.rule = ImprovementRule.standard,
  });

  /// How the club counts improvement (personal best) points.
  final ImprovementRule rule;

  double _total(List<ReportSwim> swims) =>
      (swims.fold<double>(0, (a, s) => a + s.points(rule)) * 100).round() / 100;

  /// The club's logo (PNG) for the right of the page header, or null.
  final Uint8List? logo;

  /// The school's (organisation's) logo for the left of the header, or null.
  final Uint8List? schoolLogo;

  final String teamName;
  final String meetName;
  final DateTime start;
  final DateTime? end;
  final List<ReportSwim> swims;

  /// What the coach typed for the team's overall ranking (e.g. "2nd
  /// place"); empty to leave it out.
  final String boysOverall;
  final String girlsOverall;

  static const genders = ['male', 'female'];
  static String genderTitle(String g) => g == 'male' ? 'Boys' : 'Girls';

  /// True when at least one swim has a place saved.
  bool get hasPlaces => swims.any((s) => s.place != null);

  /// How many swims were disqualified (listed with "DQ" as the rank).
  int get dqCount => swims.where((s) => s.dq).length;

  /// True when the results were split into divisions (A, B, C...).
  bool get hasDivisions => swims.any((s) => s.division != null);

  /// "Long course (LCM)", "Short course (SCM)" or both.
  String get courseLabel {
    final courses = {for (final s in swims) s.course};
    return [
      if (courses.contains('lcm')) 'Long course (LCM)',
      if (courses.contains('scm')) 'Short course (SCM)',
    ].join(' and ');
  }

  /// The divisions with medals for [gender], A first. A swim with a place
  /// but no division counts in A (as in the sheet) when others have one.
  List<String> divisions(String gender) {
    final out = <String>{};
    for (final s in swims) {
      if (s.gender == gender && s.place != null && s.place! <= 3) {
        out.add(s.division ?? 'A');
      }
    }
    return out.toList()..sort();
  }

  /// The medal tally for one gender (and division when there are
  /// divisions): most golds first, then silvers, then bronzes. The same
  /// medals share a place, and the next place isn't skipped: 1, 2, 2, 3.
  List<MedalLine> medals(String gender, {String? division}) {
    final bySwimmer = <String, List<ReportSwim>>{};
    for (final s in swims) {
      if (s.gender != gender || s.place == null || s.place! > 3) continue;
      if (division != null && (s.division ?? 'A') != division) continue;
      bySwimmer.putIfAbsent(s.swimmerId, () => []).add(s);
    }
    final lines = [
      for (final list in bySwimmer.values)
        MedalLine(
          list.first.name,
          list.first.listName,
          list.where((s) => s.place == 1).length,
          list.where((s) => s.place == 2).length,
          list.where((s) => s.place == 3).length,
        ),
    ];
    lines.sort((a, b) {
      for (final c in [
        b.gold.compareTo(a.gold),
        b.silver.compareTo(a.silver),
        b.bronze.compareTo(a.bronze),
      ]) {
        if (c != 0) return c;
      }
      return a.listName.toLowerCase().compareTo(b.listName.toLowerCase());
    });
    var place = 0;
    MedalLine? prev;
    for (final l in lines) {
      if (prev == null ||
          prev.gold != l.gold ||
          prev.silver != l.silver ||
          prev.bronze != l.bronze) {
        place++;
      }
      l.place = place;
      prev = l;
    }
    return lines;
  }

  /// Most improved for one gender: total personal best points at this
  /// meet, highest first. Swimmers with no points aren't listed. The
  /// same points share a place: 1, 2, 2, 3.
  List<ImprovedLine> mostImproved(String gender) {
    final bySwimmer = <String, List<ReportSwim>>{};
    for (final s in swims) {
      if (s.gender == gender) {
        bySwimmer.putIfAbsent(s.swimmerId, () => []).add(s);
      }
    }
    final lines = <ImprovedLine>[];
    for (final list in bySwimmer.values) {
      final total = _total(list);
      if (total > 0) {
        lines.add(ImprovedLine(list.first.name, list.first.listName, total));
      }
    }
    lines.sort((a, b) {
      final c = b.points.compareTo(a.points);
      return c != 0
          ? c
          : a.listName.toLowerCase().compareTo(b.listName.toLowerCase());
    });
    var place = 0;
    double? prev;
    for (final l in lines) {
      if (prev == null || prev != l.points) place++;
      l.place = place;
      prev = l.points;
    }
    return lines;
  }

  /// Every swimmer with their swims: girls first, then boys, each by
  /// last name. Swims in event order (Free, Back, Breast, Fly, IM; short
  /// to long).
  List<SwimmerBlock> summary() {
    final bySwimmer = <String, List<ReportSwim>>{};
    for (final s in swims) {
      bySwimmer.putIfAbsent(s.swimmerId, () => []).add(s);
    }
    const strokeOrder = ['free', 'back', 'breast', 'fly', 'im'];
    final blocks = [
      for (final list in bySwimmer.values)
        SwimmerBlock(
          list.first,
          list..sort((a, b) {
            final c = strokeOrder
                .indexOf(a.stroke)
                .compareTo(strokeOrder.indexOf(b.stroke));
            if (c != 0) return c;
            final d = a.distance.compareTo(b.distance);
            if (d != 0) return d;
            return a.course.compareTo(b.course);
          }),
          _total(list),
        ),
    ];
    blocks.sort((a, b) {
      final g = (a.first.gender == 'female' ? 0 : 1).compareTo(
        b.first.gender == 'female' ? 0 : 1,
      );
      if (g != 0) return g;
      return a.first.listName.toLowerCase().compareTo(
        b.first.listName.toLowerCase(),
      );
    });
    return blocks;
  }

  /// The report laid out like the "Print Report" tab of the Team
  /// Performance Report sheet: the medal tally (Boys Division, then Girls
  /// Division, one table per class that has medals), the most improved
  /// swimmers side by side, then every swimmer's events.
  ReportDoc toDoc() {
    final blocks = <ReportBlock>[];
    var firstPage = true;
    void newPage() {
      if (!firstPage) blocks.add(ReportPageBreak());
      firstPage = false;
    }

    ReportText heading(String t, {double size = 10, bool italic = false}) =>
        ReportText(
          t,
          bold: true,
          italic: italic,
          underline: true,
          center: true,
          size: size,
          spaceBefore: 6,
        );

    // ----- Medal tally: only the divisions and classes with medals -----
    for (final g in genders) {
      final overall = (g == 'male' ? boysOverall : girlsOverall).trim();
      final divs = divisions(g);
      if (divs.isEmpty && overall.isEmpty) continue;
      newPage();
      if (blocks.whereType<ReportPageBreak>().isEmpty) {
        blocks.add(heading(meetName.toUpperCase(), size: 11, italic: true));
      }
      blocks.add(heading('${genderTitle(g)} Division', size: 11));
      for (final d in divs) {
        final lines = medals(g, division: hasDivisions ? d : null);
        blocks.add(
          ReportText(
            hasDivisions ? 'Class $d' : '',
            bold: true,
            underline: true,
            spaceBefore: 6,
          ),
        );
        String n(int v) => v == 0 ? '' : '$v';
        final rows = <List<ReportCell>>[];
        int? lastPlace;
        for (final l in lines) {
          final top = medalFill(l.place);
          rows.add([
            ReportCell(l.place == lastPlace ? '' : '${l.place}', fill: top),
            ReportCell(l.name, bold: true, underline: true, fill: top),
            ReportCell(n(l.gold), fill: top),
            ReportCell(n(l.silver), fill: top),
            ReportCell(n(l.bronze), fill: top),
          ]);
          lastPlace = l.place;
        }
        blocks.add(
          ReportTable(
            header: const [
              ReportCell('Rank'),
              ReportCell('Name'),
              ReportCell('Gold'),
              ReportCell('Silver'),
              ReportCell('Bronze'),
            ],
            widths: const [7, 52, 8.4, 8.4, 8.4],
            widthPercent: 78,
            rows: rows,
          ),
        );
      }
      if (overall.isNotEmpty) {
        blocks.add(
          ReportText(
            'Over All Ranking – $overall',
            bold: true,
            underline: true,
            spaceBefore: 12,
          ),
        );
      }
    }

    // ----- Most improved: boys and girls side by side -----
    final boys = mostImproved('male');
    final girls = mostImproved('female');
    if (boys.isNotEmpty || girls.isNotEmpty) {
      newPage();
      if (blocks.whereType<ReportPageBreak>().isEmpty) {
        blocks.add(heading(meetName.toUpperCase(), size: 11, italic: true));
      }
      blocks.add(heading('MOST IMPROVED SWIMMERS', size: 11));
      final rows = <List<ReportCell>>[
        [
          const ReportCell('', border: false),
          ReportCell('BOYS', bold: true, underline: true, border: false),
          const ReportCell('', border: false),
          const ReportCell('', border: false),
          const ReportCell('', border: false),
          ReportCell('GIRLS', bold: true, underline: true, border: false),
          const ReportCell('', border: false),
        ],
        [
          for (final h in [
            'Rank',
            'Name',
            'PB. PTS',
            '',
            'Rank',
            'Name',
            'PB. PTS',
          ])
            h.isEmpty
                ? const ReportCell('', border: false)
                : ReportCell(h, bold: true, underline: true),
        ],
      ];
      final count = boys.length > girls.length ? boys.length : girls.length;
      List<ReportCell> side(ImprovedLine? l) {
        if (l == null) {
          return const [ReportCell(''), ReportCell(''), ReportCell('')];
        }
        final top = medalFill(l.place);
        return [
          ReportCell('${l.place}', fill: top),
          ReportCell(l.name, bold: true, underline: true, fill: top),
          ReportCell(pointsText(l.points), fill: top),
        ];
      }

      for (var i = 0; i < count; i++) {
        rows.add([
          ...side(i < boys.length ? boys[i] : null),
          const ReportCell('', border: false),
          ...side(i < girls.length ? girls[i] : null),
        ]);
      }
      blocks.add(
        ReportTable(
          header: const [
            ReportCell('', border: false),
            ReportCell('', border: false),
            ReportCell('', border: false),
            ReportCell('', border: false),
            ReportCell('', border: false),
            ReportCell('', border: false),
            ReportCell('', border: false),
          ],
          widths: const [7, 27, 9, 6, 7, 27, 9],
          rows: rows,
        ),
      );
    }

    // ----- Every swimmer's events -----
    newPage();
    if (blocks.whereType<ReportPageBreak>().isEmpty) {
      blocks.add(heading(meetName.toUpperCase(), size: 11, italic: true));
    }
    blocks.add(heading('PERFORMANCE REPORT SUMMARY', size: 11));
    final rows = <List<ReportCell>>[];
    var n = 0;
    for (final b in summary()) {
      n++;
      if (n > 1) {
        rows.add(const [
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
          ReportCell(''),
        ]);
      }
      // A second line holds the swimmer's total points, when they have
      // some (as in the sheet); otherwise one line per event.
      final lines = b.swims.length < 2 && b.points > 0 ? 2 : b.swims.length;
      for (var i = 0; i < lines; i++) {
        final s = i < b.swims.length ? b.swims[i] : null;
        final drop = s?.dropCs;
        final nameCell = switch (i) {
          0 => ReportCell(b.first.name, bold: true, underline: true),
          1 => ReportCell(
            b.points > 0 ? pointsText(b.points) : '',
            bold: true,
            underline: true,
          ),
          _ => const ReportCell(''),
        };
        rows.add([
          ReportCell(i == 0 ? '$n' : ''),
          nameCell,
          ReportCell(s == null ? '' : s.eventLabel),
          ReportCell(
            s == null
                ? ''
                : s.seedCs == null
                ? 'NT'
                : formatSwimTime(s.seedCs!),
          ),
          ReportCell(
            s == null
                ? ''
                : s.dq
                ? 'DQ'
                : formatSwimTime(s.timeCs),
          ),
          ReportCell(drop == null ? '' : '-${formatSwimTime(drop)}'),
          ReportCell(drop == null ? '' : pointsText(s!.points(rule))),
          ReportCell(s == null ? '' : s.rankLabel),
        ]);
      }
    }
    blocks.add(
      ReportTable(
        header: const [
          ReportCell(''),
          ReportCell('Name'),
          ReportCell('Event'),
          ReportCell('Seed time'),
          ReportCell('Finals Time'),
          ReportCell('Improve­ment'),
          ReportCell('Personal Best Points'),
          ReportCell('Rank'),
        ],
        widths: const [4.5, 24, 26, 9, 9, 9, 9.5, 9],
        rows: rows,
      ),
    );

    return ReportDoc(
      title: '$teamName - Team Performance Report - $meetName',
      headerLines: [teamName, 'Team Performance Report'],
      blocks: blocks,
      logo: logo,
      schoolLogo: schoolLogo,
    );
  }
}

/// Fills in missing seed times with each swimmer's best time in the same
/// event and course from before the meet. [earlier] are swim_results rows
/// (swimmer_id, course, stroke, distance, time_cs) swum before the meet.
/// Swims that already have a seed are left as they are.
List<ReportSwim> fillSeedsFromBests(
  List<ReportSwim> swims,
  List<Map<String, dynamic>> earlier,
) {
  final best = <String, int>{};
  for (final r in earlier) {
    final key =
        '${r['swimmer_id']}|${r['course']}|${r['stroke']}|${r['distance']}';
    final t = (r['time_cs'] as num?)?.toInt();
    if (t == null || t <= 0) continue;
    final old = best[key];
    if (old == null || t < old) best[key] = t;
  }
  return [
    for (final s in swims)
      if (!s.dq &&
          s.seedCs == null &&
          best['${s.swimmerId}|${s.course}|${s.stroke}|${s.distance}'] != null)
        s.withBestSeed(
          best['${s.swimmerId}|${s.course}|${s.stroke}|${s.distance}']!,
        )
      else
        s,
  ];
}

/// A file name for the report: "Team Report - PAI Champs 2026.docx".
String reportFileName(String meetName, String extension) {
  final safe = meetName
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return 'Team Report - ${safe.isEmpty ? 'Meet' : safe}.$extension';
}
