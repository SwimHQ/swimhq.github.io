// The Meet report (Team Performance Report): a medal tally, the most
// improved swimmers and every swim, for one meet. Laid out like the
// "Swim Meet Report Template" sheet, and saved as Word or PDF.

import 'export/report_doc.dart';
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
  });

  /// A swim_results row (read with `*`), with its swimmer.
  factory ReportSwim.fromRow(Map<String, dynamic> row, Swimmer swimmer) =>
      ReportSwim(
        swimmerId: swimmer.id,
        firstName: swimmer.firstName,
        lastName: swimmer.lastName,
        gender: swimmer.gender,
        course: row['course'] as String,
        stroke: row['stroke'] as String,
        distance: (row['distance'] as num).toInt(),
        timeCs: (row['time_cs'] as num).toInt(),
        seedCs: (row['seed_cs'] as num?)?.toInt(),
        place: (row['place'] as num?)?.toInt(),
        division: row['division'] as String?,
      );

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

  String get name => '$firstName $lastName'.trim();
  String get listName => listNameOf(firstName, lastName);
  SwimEvent get event => SwimEvent(stroke, distance);

  /// How much faster than the seed, in hundredths. Null when there was no
  /// seed or the swim wasn't faster.
  int? get dropCs =>
      seedCs != null && timeCs < seedCs! ? seedCs! - timeCs : null;

  /// Personal best points (the Most improved rule): the drop in seconds
  /// divided by distance / 100, to 2 decimals. 0 without a drop.
  double get points {
    final d = dropCs;
    if (d == null) return 0;
    return ((d / 100) / (distance / 100) * 100).round() / 100;
  }

  /// "1st", "2nd"... When the results split the event into classes
  /// (A, B, C), the place with the class instead: 1st in Class B is "1B".
  String get rankLabel {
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
  SwimmerBlock(this.first, this.swims);
  final ReportSwim first;
  final List<ReportSwim> swims;
  double get points =>
      (swims.fold<double>(0, (a, s) => a + s.points) * 100).round() / 100;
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
  });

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
      final total =
          (list.fold<double>(0, (a, s) => a + s.points) * 100).round() / 100;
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

  /// The report, ready to save as Word or print as PDF.
  ReportDoc toDoc() {
    final dates = formatDateRange(start, end);
    final mixedCourses = {for (final s in swims) s.course}.length > 1;
    final blocks = <ReportBlock>[];

    // ----- Medal tally -----
    blocks.add(ReportHeading('Medal tally'));
    if (!hasPlaces) {
      blocks.add(
        ReportParagraph(
          'No places are saved for this meet yet. Upload the Hy-Tek '
          'results PDF again to add them, or type the medals in here.',
          italic: true,
        ),
      );
    }
    for (final g in genders) {
      final overall = g == 'male' ? boysOverall : girlsOverall;
      final divs = divisions(g);
      if (!hasPlaces && overall.trim().isEmpty) continue;
      blocks.add(ReportHeading('${genderTitle(g)} Division', level: 2));
      if (hasPlaces && divs.isEmpty) {
        blocks.add(ReportParagraph('No medals.', italic: true));
      }
      for (final d in divs) {
        final lines = medals(g, division: hasDivisions ? d : null);
        if (hasDivisions) {
          blocks.add(ReportParagraph('Class $d', bold: true));
        }
        blocks.add(
          ReportTable(
            header: const ['Rank', 'Name', 'Gold', 'Silver', 'Bronze', 'Total'],
            widths: const [8, 44, 12, 12, 12, 12],
            rightAligned: const {2, 3, 4, 5},
            rows: [
              for (final l in lines)
                [
                  '${l.place}',
                  l.listName,
                  '${l.gold}',
                  '${l.silver}',
                  '${l.bronze}',
                  '${l.total}',
                ],
            ],
          ),
        );
      }
      if (overall.trim().isNotEmpty) {
        blocks.add(
          ReportParagraph('Overall ranking: ${overall.trim()}', bold: true),
        );
      }
    }

    // ----- Most improved -----
    blocks.add(ReportHeading('Most improved swimmers'));
    blocks.add(
      ReportParagraph(
        'Personal best points: for each swim, (seed time - finals time) '
        'divided by distance / 100 (50m = 0.5, 100m = 1, 200m = 2, '
        '400m = 4, 800m = 8, 1500m = 15), added up for the meet.',
        italic: true,
      ),
    );
    for (final g in genders) {
      final lines = mostImproved(g);
      blocks.add(ReportHeading(genderTitle(g), level: 2));
      if (lines.isEmpty) {
        blocks.add(
          ReportParagraph('No time drops from seed times.', italic: true),
        );
        continue;
      }
      blocks.add(
        ReportTable(
          header: const ['Rank', 'Name', 'PB points'],
          widths: const [10, 66, 24],
          rightAligned: const {2},
          rows: [
            for (final l in lines)
              ['${l.place}', l.listName, pointsText(l.points)],
          ],
        ),
      );
    }

    // ----- Every swim -----
    blocks.add(ReportPageBreak());
    blocks.add(ReportHeading('Performance report summary'));
    final rows = <List<String>>[];
    final bold = <int>{};
    final shaded = <int>{};
    var n = 0;
    for (final b in summary()) {
      n++;
      bold.add(rows.length);
      shaded.add(rows.length);
      final medalsWon = b.swims.where((s) => s.place != null && s.place! <= 3);
      rows.add([
        '$n',
        b.first.listName,
        genderTitle(b.first.gender),
        '',
        '',
        '',
        b.points > 0 ? pointsText(b.points) : '',
        medalsWon.isEmpty
            ? ''
            : '${medalsWon.length} medal${medalsWon.length == 1 ? '' : 's'}',
      ]);
      for (final s in b.swims) {
        final drop = s.dropCs;
        rows.add([
          '',
          '',
          '${s.event.label}${mixedCourses ? ' ${s.course.toUpperCase()}' : ''}',
          s.seedCs == null ? 'NT' : formatSwimTime(s.seedCs!),
          formatSwimTime(s.timeCs),
          drop == null ? '' : '-${formatSwimTime(drop)}',
          drop == null ? '' : pointsText(s.points),
          s.rankLabel,
        ]);
      }
    }
    blocks.add(
      ReportTable(
        header: const [
          '#',
          'Name',
          'Event',
          'Seed',
          'Finals',
          'Drop',
          'PB pts',
          'Rank',
        ],
        widths: const [5, 27, 15, 11, 11, 10, 10, 11],
        rightAligned: const {3, 4, 5, 6},
        rows: rows,
        boldRows: bold,
        shadedRows: shaded,
      ),
    );

    return ReportDoc(
      titleLines: [
        teamName,
        'Team Performance Report',
        meetName.toUpperCase(),
        [dates, courseLabel].where((s) => s.isNotEmpty).join('  ·  '),
      ],
      blocks: blocks,
      headerText: teamName,
      footerText: '$meetName  ·  $dates',
    );
  }
}

/// A file name for the report: "Team Report - PAI Champs 2026.docx".
String reportFileName(String meetName, String extension) {
  final safe = meetName
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return 'Team Report - ${safe.isEmpty ? 'Meet' : safe}.$extension';
}
