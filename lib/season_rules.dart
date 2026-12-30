/// When a club's season starts, and the age groups of its Team Rankings.
/// The leaderboards in the database use the same start (club_season_rules).
library;

import 'logic.dart';
import 'open_club.dart';
import 'widgets/common.dart' show db;

/// An age group: its name and ages (the last is null for "and over").
typedef AgeGroup = (String, int, int?);

class SeasonRules {
  const SeasonRules({
    this.startMonth = 1,
    this.ageTops = const [10, 12, 14, 17],
  });

  factory SeasonRules.fromRow(Map<String, dynamic> row) => SeasonRules(
    startMonth: (row['start_month'] as num).toInt(),
    ageTops: [for (final a in row['age_tops'] as List) (a as num).toInt()],
  );

  /// A season starts on the 1st of this month (1 to 12).
  final int startMonth;

  /// The oldest age in each age group, youngest first. Everyone older is
  /// in one more group.
  final List<int> ageTops;

  static final setting = ClubSetting(
    'club_season_rules',
    standard: const SeasonRules(),
    fromRow: SeasonRules.fromRow,
  );

  /// The rules of the club on screen.
  static SeasonRules get shown => setting.shown;

  /// Saves a club's rules (head coach only).
  static Future<void> save(String clubId, SeasonRules rules) async {
    await db.rpc(
      'set_season_rules',
      params: {
        'p_club_id': clubId,
        'p_start_month': rules.startMonth,
        'p_age_tops': rules.ageTops,
      },
    );
    setting.saved(clubId, rules);
  }

  /// The season [day] is in, by the year it started.
  int seasonOf([DateTime? day]) {
    final d = dateOnly(day);
    return d.month < startMonth ? d.year - 1 : d.year;
  }

  DateTime firstDay(int season) => DateTime(season, startMonth, 1);
  DateTime lastDay(int season) => DateTime(season + 1, startMonth, 0);

  /// The first day of the season [day] is in.
  DateTime start([DateTime? day]) => firstDay(seasonOf(day));

  /// "2026", or "2026-27" for a season over two years.
  String name(int season) => startMonth == 1
      ? '$season'
      : '$season-${((season + 1) % 100).toString().padLeft(2, '0')}';

  /// "since 1 Jan".
  String get since => 'since 1 ${shortMonthName(startMonth)}';

  /// "1 Jan to 31 Dec".
  String get days {
    final last = lastDay(seasonOf());
    // February has 28 or 29 days, so no number for it.
    final end = last.month == 2
        ? 'the end of Feb'
        : '${last.day} ${shortMonthName(last.month)}';
    return '1 ${shortMonthName(startMonth)} to $end';
  }

  /// "10 & under", "11-12", "13" ... "18 & over".
  List<AgeGroup> get ageGroups => [
    for (final (i, top) in ageTops.indexed)
      if (i == 0)
        ('$top & under', 0, top)
      else if (ageTops[i - 1] + 1 == top)
        ('$top', top, top)
      else
        ('${ageTops[i - 1] + 1}-$top', ageTops[i - 1] + 1, top),
    ('${ageTops.last + 1} & over', ageTops.last + 1, null),
  ];
}
