// The Attendance report: one page per month, then an Overall page for the
// whole range. Each page ranks every swimmer who trained by how many
// training sessions they came to, with where they trained (venue columns) and how
// many times they were Late or Early-Up. Made to match the monthly report
// another club prints, so coaches can hand out the same thing.

import 'dart:convert';
import 'dart:typed_data';

import 'export/export.dart';
import 'export/report_doc.dart' show medalFill;
import 'logic.dart';

/// One attendance mark with the session it belongs to.
class ReportMark {
  ReportMark({
    required this.swimmerId,
    required this.firstName,
    required this.lastName,
    required this.date,
    required this.status,
    this.venue,
    this.groupId,
    this.sessionId,
    this.isExtra = false,
  });

  /// A row from `attendance` with `sessions(...)` and `swimmers(...)`.
  static ReportMark? fromRow(Map<String, dynamic> row) {
    final s = row['sessions'] as Map?;
    final sw = row['swimmers'] as Map?;
    if (s == null || sw == null) return null;
    return ReportMark(
      swimmerId: row['swimmer_id'] as String,
      firstName: sw['first_name'] as String? ?? '',
      lastName: sw['last_name'] as String? ?? '',
      date: DateTime.parse(s['session_date'] as String),
      status: row['status'] as String,
      venue: s['venue'] as String?,
      groupId: s['group_id'] as String?,
      sessionId: (row['session_id'] ?? s['id']) as String?,
      isExtra: s['is_extra'] == true,
    );
  }

  final String swimmerId;
  final String firstName;
  final String lastName;
  final DateTime date;
  final String status;
  final String? venue;
  final String? groupId;
  final String? sessionId;

  /// At an extra (optional) session: worth half if they came, and not
  /// counted if they didn't.
  final bool isExtra;

  /// Tells sessions apart (date + group when the id wasn't read).
  String get sessionKey => sessionId ?? '${date.toIso8601String()}|$groupId';

  /// Came to training: Present, Competition, Late, Early-Up or Did not
  /// finish. Absent and Excused did not.
  bool get trained => const {
    'present',
    'competition',
    'late',
    'early_up',
    'dnf',
  }.contains(status);
}

/// Whether a session on [day] ("2026-12-01") was for some swimmers only,
/// from its weekly session's `selected_from` and `selected_until`. The same
/// rule as is_extra_day in the database.
bool isExtraDay(String day, Map<String, dynamic>? weekly) {
  final from = weekly?['selected_from'] as String?;
  final until = weekly?['selected_until'] as String?;
  return from != null &&
      day.compareTo(from) >= 0 &&
      (until == null || day.compareTo(until) <= 0);
}

/// The column name for a venue. Sessions with no venue go under "Other".
String venueName(String? venue) {
  final v = venue?.trim() ?? '';
  return v.isEmpty ? 'Other' : v;
}

/// One swimmer's line on a page.
class AttendanceReportRow {
  AttendanceReportRow({
    required this.rank,
    required this.name,
    required this.attended,
    required this.outOf,
    required this.byVenue,
    required this.late,
    required this.earlyUp,
  });

  /// Place on the page; 0 = not ranked (too few sessions recorded).
  final int rank;

  /// Whether the swimmer has enough recorded sessions to be ranked.
  bool get ranked => rank > 0;

  /// "1", or "-" when not ranked.
  String get rankLabel => ranked ? '$rank' : '-';

  /// "Last, First".
  final String name;

  /// Sessions the swimmer came to (two sessions in a day count as two,
  /// extra sessions as half).
  final double attended;

  /// Sessions the swimmer was marked for, Excused left out. Extra sessions
  /// add half if they came and nothing if they didn't.
  final double outOf;

  /// "19/26", or "19.5/26.5" with an extra session.
  String get total => '${halfCount(attended)}/${halfCount(outOf)}';

  /// Sessions trained at each venue, in the page's venue order.
  final List<int> byVenue;
  final int late;
  final int earlyUp;

  /// Rounded like the printed report: 19 of 26 = 73%.
  int get percent => outOf == 0 ? 0 : (attended * 100 / outOf).round();
}

/// One page: a month, or the Overall page.
class AttendanceReportPage {
  AttendanceReportPage({
    required this.title,
    required this.sessions,
    required this.venues,
    required this.rows,
  });

  /// "August 2026" or "Overall: August - October 2026".
  final String title;

  /// Training sessions where attendance was taken (all groups on the page).
  final int sessions;
  final List<String> venues;
  final List<AttendanceReportRow> rows;
}

/// Builds one page from [marks] (already only the page's dates and groups).
/// Counted by sessions (Miguel, 2026-12-10): two sessions in one day count
/// as two. Each swimmer's total is out of the sessions they were marked
/// for, Excused left out, so swimmers in groups that train less aren't
/// marked down. Extra (optional) sessions add half to both numbers if the
/// swimmer came and nothing if they didn't. Late and Early-Up count every session marked that way.
/// Swimmers who never came are left out. Ranked by percentage (then more
/// sessions first); the same percentage shares a rank (1, 2, 2, 4),
/// then A to Z. Swimmers with very few recorded sessions (see
/// [minSessionsToRank]) aren't ranked: they are listed at the bottom with
/// "-", so one recorded session doesn't put someone first at 100%.
AttendanceReportPage buildReportPage(
  String title,
  List<ReportMark> marks, {
  List<String>? venues,
  int? minToRank,
}) {
  final sessionCount = {for (final m in marks) m.sessionKey}.length;
  final venueList = venues ?? reportVenues(marks);
  final bySwimmer = <String, List<ReportMark>>{};
  for (final m in marks) {
    bySwimmer.putIfAbsent(m.swimmerId, () => []).add(m);
  }
  // Each swimmer's attended and out-of numbers are kept in half sessions
  // (whole numbers), and how many recorded sessions they come from.
  final unranked = <_Tally>[];
  for (final list in bySwimmer.values) {
    final trained = list.where((m) => m.trained).toList();
    if (trained.isEmpty) continue;
    // Everything that counts: not Excused, and not a missed extra session.
    final counting = list
        .where((m) => m.status != 'excused' && (m.trained || !m.isExtra))
        .toList();
    int halves(List<ReportMark> l) =>
        l.fold(0, (sum, m) => sum + (m.isExtra ? 1 : 2));
    final byVenue = [
      for (final v in venueList)
        trained.where((m) => venueName(m.venue) == v).length,
    ];
    unranked.add((
      swimmer: list.first,
      attended: halves(trained),
      outOf: halves(counting),
      recorded: counting.length,
      byVenue: byVenue,
      late: trained.where((m) => m.status == 'late').length,
      earlyUp: trained.where((m) => m.status == 'early_up').length,
    ));
  }
  // a/b compared with whole numbers, so 10/20 and 5/10 are equal.
  int byRate(int a1, int b1, int a2, int b2) => (a2 * b1).compareTo(a1 * b2);
  bool same(_Tally x, _Tally y) =>
      byRate(x.attended, x.outOf, y.attended, y.outOf) == 0;
  unranked.sort((a, b) {
    final r = byRate(a.attended, a.outOf, b.attended, b.outOf);
    if (r != 0) return r;
    final more = b.attended.compareTo(a.attended);
    if (more != 0) return more;
    final byLast = a.swimmer.lastName.toLowerCase().compareTo(
      b.swimmer.lastName.toLowerCase(),
    );
    return byLast != 0
        ? byLast
        : a.swimmer.firstName.toLowerCase().compareTo(
            b.swimmer.firstName.toLowerCase(),
          );
  });
  minToRank ??= minSessionsToRank([for (final u in unranked) u.recorded]);
  final ordered = [
    for (final u in unranked)
      if (u.recorded >= minToRank) u,
    for (final u in unranked)
      if (u.recorded < minToRank) u,
  ];
  final rows = <AttendanceReportRow>[];
  for (var i = 0; i < ordered.length; i++) {
    final u = ordered[i];
    final rank = u.recorded < minToRank
        ? 0
        : i > 0 && same(ordered[i - 1], ordered[i])
        ? rows[i - 1].rank
        : i + 1;
    rows.add(
      AttendanceReportRow(
        rank: rank,
        name: _listName(u.swimmer.firstName, u.swimmer.lastName),
        attended: u.attended / 2,
        outOf: u.outOf / 2,
        byVenue: u.byVenue,
        late: u.late,
        earlyUp: u.earlyUp,
      ),
    );
  }
  return AttendanceReportPage(
    title: title,
    sessions: sessionCount,
    venues: venueList,
    rows: rows,
  );
}

/// One swimmer's numbers while a page is being built. [attended] and
/// [outOf] are in half sessions: 2 for a session, 1 for an extra one.
typedef _Tally = ({
  ReportMark swimmer,
  int attended,
  int outOf,
  int recorded,
  List<int> byVenue,
  int late,
  int earlyUp,
});

/// Fewest recorded sessions (Excused left out) a swimmer needs to be
/// ranked: 5, or a tenth of the middle swimmer's count on long reports
/// (165 sessions -> 16). Only stops a handful of sessions (1/1, 3/3) from
/// topping the list; swimmers who missed part of the range (80/100) are
/// still ranked.
int minSessionsToRank(List<int> outOfs) {
  if (outOfs.isEmpty) return minSessionsFloor;
  final sorted = [...outOfs]..sort();
  final tenth = sorted[sorted.length ~/ 2] ~/ 10;
  return tenth > minSessionsFloor ? tenth : minSessionsFloor;
}

/// Swimmers with fewer recorded sessions than this are never ranked.
const minSessionsFloor = 5;

String _listName(String first, String last) {
  final f = first.trim();
  final l = last.trim();
  if (l.isEmpty) return f;
  if (f.isEmpty) return l;
  return '$l, $f';
}

/// Every venue where someone trained, most-used first ("Other" last).
List<String> reportVenues(List<ReportMark> marks) {
  final count = <String, int>{};
  for (final m in marks) {
    if (m.trained) {
      count.update(venueName(m.venue), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final list = count.keys.toList()
    ..sort((a, b) {
      if (a == 'Other') return 1;
      if (b == 'Other') return -1;
      final byCount = count[b]!.compareTo(count[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return list;
}

/// The months from [from] to [to] (first days), oldest first.
List<DateTime> monthsBetween(DateTime from, DateTime to) => [
  for (
    var m = DateTime(from.year, from.month, 1);
    !m.isAfter(DateTime(to.year, to.month, 1));
    m = DateTime(m.year, m.month + 1, 1)
  )
    m,
];

/// "August - October 2026", "November 2026 - January 2027" or
/// "August 2026" for one month.
String monthRangeLabel(DateTime from, DateTime to) {
  final a = monthLabel(from);
  final b = monthLabel(to);
  if (a == b) return a;
  if (from.year == to.year) return '${a.split(' ').first} - $b';
  return '$a - $b';
}

/// The whole report: a page per month, then Overall (only when there is
/// more than one month). Months with no attendance are left out. The
/// venue columns are the same on every page.
class AttendanceReport {
  AttendanceReport({
    required this.teamName,
    required this.from,
    required this.to,
    required List<ReportMark> marks,
    this.groupsLabel,
    this.logo,
    this.schoolLogo,
  }) {
    final venues = reportVenues(marks);
    final months = monthsBetween(from, to);
    for (final m in months) {
      final inMonth = [
        for (final x in marks)
          if (x.date.year == m.year && x.date.month == m.month) x,
      ];
      if (inMonth.isEmpty) continue;
      pages.add(buildReportPage(monthLabel(m), inMonth, venues: venues));
    }
    if (months.length > 1 && marks.isNotEmpty) {
      pages.add(
        buildReportPage(
          'Overall: ${monthRangeLabel(from, to)}',
          marks,
          venues: venues,
        ),
      );
    }
  }

  final String teamName;
  final DateTime from;
  final DateTime to;

  /// "Seniors + Juniors" when only some groups are in it; null = whole club.
  final String? groupsLabel;
  final Uint8List? logo;
  final Uint8List? schoolLogo;
  final List<AttendanceReportPage> pages = [];

  String get title => '$teamName Attendance Report';

  String get fileName {
    final safe = '$title ${monthRangeLabel(from, to)}'
        .replaceAll(RegExp(r'[^A-Za-z0-9 \-]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return safe;
  }

  static const note =
      'Total Attendance = sessions attended out of the sessions each '
      'swimmer was marked for (Excused left out); two sessions in one day '
      'count as two. Extra sessions are optional: coming adds 0.5 to both '
      'numbers, and missing one is not counted. The venue columns show where each session was held. '
      'Late and Early-Up sessions are included in Total Attendance. '
      'Swimmers with no recorded sessions are not listed. Ranked by '
      'attendance; swimmers with equal attendance share a rank. Swimmers '
      'with fewer than 5 recorded sessions (on long reports, fewer than a '
      'tenth of most swimmers\' sessions) are not ranked and are listed '
      'last with "-".';

  /// A printable page (Save as PDF), one report page per sheet.
  String toHtml() {
    String img(Uint8List? png, String cls) => png == null
        ? '<div class="$cls"></div>'
        : '<img class="$cls" src="data:image/png;base64,${base64Encode(png)}">';
    final b = StringBuffer()
      ..write('<!doctype html><html><head><meta charset="utf-8">')
      ..write(
        '<title>${htmlEscape('$title - ${monthRangeLabel(from, to)}')}</title><style>',
      )
      ..write('@page{size:A4 portrait;margin:12mm}')
      ..write('body{font-family:Arial,sans-serif;color:#0B1220;margin:0}')
      ..write('.page{page-break-after:always;padding:4px 0}')
      ..write('.page:last-child{page-break-after:auto}')
      ..write(
        '.head{display:flex;align-items:center;justify-content:space-between;margin-bottom:10px}',
      )
      ..write('.logo{width:90px;height:60px;object-fit:contain}')
      ..write('.mid{text-align:center;flex:1}')
      ..write('h1{font-size:18px;margin:0 0 4px}')
      ..write('.sub{font-size:12px;color:#333}')
      ..write('.groups{font-size:11px;color:#555;margin-top:2px}')
      ..write('table{border-collapse:collapse;width:100%;font-size:10px}')
      ..write(
        'th{background:#0B1F3A;color:#fff;padding:5px 4px;border:1px solid #0B1F3A}',
      )
      ..write('td{border:1px solid #c8ced8;padding:4px;text-align:center}')
      ..write('td.name{text-align:left}')
      ..write('tr:nth-child(even) td{background:#f3f6fa}')
      ..write('th.late{background:#F6C445;color:#0B1220}')
      ..write('th.early{background:#3D8BFD}')
      ..write(
        'td.late{background:#FFF6D6!important}td.late.on{background:#F6C445!important;font-weight:bold}',
      )
      ..write(
        'td.early{background:#EAF2FF!important}td.early.on{background:#7FB0FF!important;font-weight:bold}',
      )
      ..write(
        '.key{display:flex;justify-content:center;gap:0;margin:10px 0 6px}',
      )
      ..write(
        '.key span{padding:4px 14px;font-size:10px;font-weight:bold;border:1px solid #c8ced8}',
      )
      ..write('.note{font-size:9px;color:#444}')
      ..write('*{-webkit-print-color-adjust:exact;print-color-adjust:exact}')
      ..write('</style></head><body>');
    for (final p in pages) {
      b
        ..write('<div class="page"><div class="head">')
        ..write(img(schoolLogo, 'logo'))
        ..write('<div class="mid"><h1>${htmlEscape(title)}</h1>')
        ..write('<div class="sub"><b>${htmlEscape(p.title)}</b> &nbsp;|&nbsp; ')
        ..write(
          '${p.sessions} training ${p.sessions == 1 ? 'session' : 'sessions'}</div>',
        );
      if (groupsLabel != null) {
        b.write('<div class="groups">${htmlEscape(groupsLabel!)}</div>');
      }
      b
        ..write('</div>${img(logo, 'logo')}</div>')
        ..write('<table><tr><th>Rank</th><th>Swimmer</th><th>%</th>')
        ..write('<th>Total Attendance</th>');
      for (final v in p.venues) {
        b.write('<th>${htmlEscape(v)}</th>');
      }
      b.write('<th class="late">Late</th><th class="early">Early Up</th></tr>');
      for (final r in p.rows) {
        b
          ..write('<tr>${_rankCell(r)}<b>${r.rankLabel}</b></td>')
          ..write('<td class="name">${htmlEscape(r.name)}</td>')
          ..write('<td>${r.percent}%</td><td>${r.total}</td>');
        for (final n in r.byVenue) {
          b.write('<td>$n</td>');
        }
        b
          ..write('<td class="late${r.late > 0 ? ' on' : ''}">${r.late}</td>')
          ..write(
            '<td class="early${r.earlyUp > 0 ? ' on' : ''}">${r.earlyUp}</td></tr>',
          );
      }
      b
        ..write('</table><div class="key">')
        ..write('<span style="background:#F6C445">Late</span>')
        ..write('<span style="background:#7FB0FF">Early Up</span></div>')
        ..write('<div class="note">${htmlEscape(note)}</div></div>');
    }
    b.write('</body></html>');
    return b.toString();
  }

  /// The same tables as a CSV file that opens in Excel, one block per page.
  String toCsv() {
    final rows = <List<Object?>>[];
    for (final p in pages) {
      if (rows.isNotEmpty) rows.add(const []);
      rows
        ..add([title])
        ..add(['${p.title} | ${p.sessions} training sessions'])
        ..add([
          'Rank',
          'Swimmer',
          '%',
          'Total Attendance',
          ...p.venues,
          'Late',
          'Early Up',
        ]);
      for (final r in p.rows) {
        rows.add([
          r.rankLabel,
          r.name,
          '${r.percent}%',
          // A leading space stops Excel turning "19/26" into a date.
          ' ${r.total}',
          ...r.byVenue,
          r.late,
          r.earlyUp,
        ]);
      }
    }
    return _csv(rows);
  }
}

/// The rank cell of a printed row: gold, silver or bronze for the top three.
String _rankCell(AttendanceReportRow r) {
  final medal = medalFill(r.rank);
  return medal == null ? '<td>' : '<td style="background:#$medal">';
}

/// [toCsv] from export.dart (the class has its own toCsv).
String _csv(List<List<Object?>> rows) => toCsv(rows);
