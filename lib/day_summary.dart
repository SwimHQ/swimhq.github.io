/// Who trained on one day, by training group. Pure logic (no screens), so
/// it can be tested; the screen is lib/screens/day_summary_screen.dart.
library;

import 'logic.dart';
import 'models.dart';

/// One attendance mark of the day.
typedef DayMark = ({
  String sessionId,
  String swimmerId,
  String status,
  String? excuseReason,
});

/// How a swimmer's day counts.
enum DayResult {
  /// Came to at least one session, also when late or not to the end.
  trained,

  /// Away at a meet (Competition) and didn't train.
  atMeet,

  /// Absent or Excused.
  missed,
}

/// The marks of a swimmer, best first: one session trained is enough.
DayResult dayResult(Iterable<String> statuses) {
  if (statuses.any(
    (s) => const {'present', 'late', 'early_up', 'dnf'}.contains(s),
  )) {
    return DayResult.trained;
  }
  return statuses.contains('competition') ? DayResult.atMeet : DayResult.missed;
}

/// One swimmer in a group's list, with a mark for each session of the group
/// they were marked at, earliest first.
class DaySwimmer {
  DaySwimmer(this.swimmer, this.marks);
  final Swimmer swimmer;
  final List<(SessionOverview, DayMark)> marks;

  DayResult get result => dayResult(marks.map((m) => m.$2.status));

  /// "Late", "Excused (Medical)"... With [times], for a group that trained
  /// more than once: "5:00-6:30 AM Present, 4:00-5:30 PM Late".
  String details({required bool times}) => [
    for (final (s, m) in marks)
      [
        if (times) timeRange(s.start, s.end),
        m.status == 'excused' && m.excuseReason != null
            ? 'Excused (${excuseLabel(m.excuseReason!)})'
            : attendanceLabel(m.status),
      ].join(' '),
  ].join(', ');
}

/// One training group on the day.
class DayGroup {
  DayGroup(
    this.sessions,
    this.swimmers, [
    this.elsewhere = const [],
    this.inactive = const [],
  ]);

  /// The group's sessions that day, earliest first. Never empty.
  final List<SessionOverview> sessions;

  /// Everyone with a mark who counts, A to Z by last name.
  final List<DaySwimmer> swimmers;

  /// Those with a mark who train with another club: in none of the totals.
  final List<DaySwimmer> elsewhere;

  /// Those with a mark who were inactive: in none of the totals.
  final List<DaySwimmer> inactive;

  SessionOverview get first => sessions.first;

  List<DaySwimmer> of(DayResult result) => [
    for (final s in swimmers)
      if (s.result == result) s,
  ];
}

/// Everyone who trained on one day.
class DaySummary {
  /// Swimmers in [elsewhere] train with another club, and those in
  /// [inactive] were inactive that day: neither are counted.
  DaySummary(
    List<SessionOverview> sessions,
    List<DayMark> marks,
    Map<String, Swimmer> swimmers, {
    Set<String> elsewhere = const {},
    Set<String> inactive = const {},
  }) {
    final marksOf = <String, List<DayMark>>{};
    for (final m in marks) {
      marksOf.putIfAbsent(m.sessionId, () => []).add(m);
    }
    final byGroup = <String, List<SessionOverview>>{};
    for (final s in sessions) {
      // A group with nobody in it has nothing to show.
      if (s.swimmers == 0 && !marksOf.containsKey(s.sessionId)) continue;
      byGroup.putIfAbsent(s.groupId, () => []).add(s);
    }
    final statuses = <String, List<String>>{};
    for (final list in byGroup.values) {
      list.sort((a, b) => a.start.compareTo(b.start));
      final rows = <String, List<(SessionOverview, DayMark)>>{};
      for (final s in list) {
        for (final m in marksOf[s.sessionId] ?? const <DayMark>[]) {
          if (!swimmers.containsKey(m.swimmerId)) continue;
          rows.putIfAbsent(m.swimmerId, () => []).add((s, m));
          if (elsewhere.contains(m.swimmerId)) continue;
          if (inactive.contains(m.swimmerId)) continue;
          statuses.putIfAbsent(m.swimmerId, () => []).add(m.status);
        }
      }
      final all = [
        for (final e in rows.entries) DaySwimmer(swimmers[e.key]!, e.value),
      ]..sort((a, b) => compareSwimmers(a.swimmer, b.swimmer));
      bool away(DaySwimmer s) => elsewhere.contains(s.swimmer.id);
      bool idle(DaySwimmer s) => !away(s) && inactive.contains(s.swimmer.id);
      groups.add(
        DayGroup(
          list,
          [
            for (final s in all)
              if (!away(s) && !idle(s)) s,
          ],
          [
            for (final s in all)
              if (away(s)) s,
          ],
          [
            for (final s in all)
              if (idle(s)) s,
          ],
        ),
      );
    }
    groups.sort((a, b) {
      final byLevel = b.first.groupLevel.compareTo(a.first.groupLevel);
      return byLevel != 0
          ? byLevel
          : a.first.groupName.compareTo(b.first.groupName);
    });
    for (final s in statuses.values) {
      final result = dayResult(s);
      _counts[result] = (_counts[result] ?? 0) + 1;
    }
  }

  /// Highest level first.
  final List<DayGroup> groups = [];

  final Map<DayResult, int> _counts = {};

  /// How many swimmers. Someone who trained twice, or with two groups,
  /// counts once.
  int count(DayResult result) => _counts[result] ?? 0;

  /// Whether nobody who counts has a mark on this day.
  bool get isEmpty => _counts.isEmpty;
}
