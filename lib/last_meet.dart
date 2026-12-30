import 'logic.dart';
import 'meet_report.dart';
import 'widgets/common.dart';

// The newest meet whose report a coach shared with parents, for the "Last
// meet" card on the parents' Home tab and the team report behind it. The
// database picks the meet, so parents can only open that one report.

/// How long parents see a report after a coach shares it (the database
/// counts it too).
const reportSharedFor = Duration(days: 7);

/// The meet on the "Last meet" card.
class LastMeet {
  const LastMeet({required this.name, required this.start, required this.end});

  factory LastMeet.fromRow(Map<String, dynamic> row) => LastMeet(
    name: tidyMeetName(row['meet_name'] as String? ?? ''),
    start: DateTime.parse(row['first_day'] as String),
    end: DateTime.parse(row['last_day'] as String),
  );

  final String name;
  final DateTime start;
  final DateTime end;

  String get when => formatDateRange(start, end);
}

/// Null when no meet report was shared yet, or the database update hasn't been
/// run: the card is then left out.
Future<LastMeet?> loadLastMeet(String clubId) async {
  try {
    final rows =
        await db.rpc('club_last_meet', params: {'p_club_id': clubId}) as List;
    return rows.isEmpty
        ? null
        : LastMeet.fromRow(Map<String, dynamic>.from(rows.first as Map));
  } catch (_) {
    return null;
  }
}

/// Every swim of the club's last meet. Null when there is none any more
/// (its 7 days are over, or a coach took the upload back).
Future<({LastMeet meet, List<ReportSwim> swims})?> loadLastMeetReport(
  String clubId,
) async {
  final answer = await db.rpc(
    'club_last_meet_report',
    params: {'p_club_id': clubId},
  );
  if (answer == null) return null;
  final data = Map<String, dynamic>.from(answer as Map);
  List<Map<String, dynamic>> rows(String key) => [
    for (final r in data[key] as List? ?? const [])
      Map<String, dynamic>.from(r as Map),
  ];
  return (
    meet: LastMeet.fromRow(data),
    swims: fillSeedsFromBests([
      for (final r in rows('swims')) ReportSwim.fromReportRow(r),
      for (final r in rows('dqs')) ReportSwim.fromReportRow(r, dq: true),
    ], rows('earlier')),
  );
}
