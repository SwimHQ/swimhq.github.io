/// How a club counts improvement points: the head coach's own rule, or the
/// SwimHQ formula until they choose one. The database does the same sum for
/// the Most improved leaderboard (work_out_season_improvement).
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'logic.dart' show formatPoints, formatSwimTime;
import 'widgets/common.dart' show db;

/// The distances a coach can set a number for.
const improvementDistances = [50, 100, 200, 400, 800, 1500];

class ImprovementRule {
  /// 1 point for every so many seconds dropped, by distance.
  const ImprovementRule.seconds([this.hundredths = const {}]) : percent = false;

  /// 1 point for every 1% faster.
  const ImprovementRule.percent() : percent = true, hundredths = const {};

  /// Reads a row of club_improvement_rules.
  factory ImprovementRule.fromRow(Map<String, dynamic> row) =>
      row['method'] == 'percent'
      ? const ImprovementRule.percent()
      : ImprovementRule.seconds({
          for (final e in (row['seconds'] as Map).entries)
            int.parse(e.key as String): ((e.value as num) * 100).round(),
        });

  /// The SwimHQ formula: 1 second for every 100 m.
  static const standard = ImprovementRule.seconds();

  final bool percent;

  /// Hundredths of a second to drop for 1 point. A distance that isn't here
  /// uses the SwimHQ formula.
  final Map<int, int> hundredths;

  /// 0.5 s in a 50 is 50 hundredths, 1 s in a 100 is 100, and so on.
  int hundredthsFor(int distance) => hundredths[distance] ?? distance;

  bool get isStandard =>
      !percent && improvementDistances.every((d) => hundredthsFor(d) == d);

  /// Points for one swim, in hundredths of a point, rounded half up. No
  /// seed, or not faster than the seed, earns 0.
  int pointsX100(int? seedCs, int timeCs, int distance) {
    if (seedCs == null || distance <= 0 || seedCs <= timeCs) return 0;
    final drop = seedCs - timeCs;
    if (percent) return (drop * 20000 + seedCs) ~/ (2 * seedCs);
    final needed = hundredthsFor(distance);
    return (drop * 200 + needed) ~/ (2 * needed);
  }

  /// "1 point for every 1% faster than the seed time."
  String get inWords => percent
      ? '1 point for every 1% faster than the seed time.'
      : '1 point for every '
            '${[for (final d in improvementDistances) '${secondsText(hundredthsFor(d))} s in ${d == 800 ? 'an' : 'a'} $d'].join(', ')}.';

  /// "E.g. 32.00 to 31.00 in a 50 = 2 pts."
  String get example => 'E.g. ${exampleFor(50, 3200, 3100)}.';

  /// "32.00 to 31.00 in a 50 = 2 pts"
  String exampleFor(int distance, int seedCs, int timeCs) =>
      '${formatSwimTime(seedCs)} to ${formatSwimTime(timeCs)} in a $distance '
      '= ${formatPoints(pointsX100(seedCs, timeCs, distance) / 100)}';
}

/// 50 -> "0.5", 100 -> "1", 125 -> "1.25".
String secondsText(int hundredths) =>
    (hundredths / 100).toString().replaceFirst(RegExp(r'\.0$'), '');

/// "0.5" (or "0,5") -> 50. Null unless it is from 0.01 to 100 seconds.
int? parseSeconds(String text) {
  final clean = text.trim().replaceFirst(',', '.');
  if (!RegExp(r'^(\d{1,3}(\.\d{0,2})?|\.\d{1,2})$').hasMatch(clean)) {
    return null;
  }
  final hundredths = (double.parse(clean) * 100).round();
  return hundredths >= 1 && hundredths <= 10000 ? hundredths : null;
}

/// The club's rule, or the SwimHQ formula when it hasn't chosen one.
Future<ImprovementRule> loadImprovementRule(String clubId) async {
  try {
    final rows = await db
        .from('club_improvement_rules')
        .select('method, seconds')
        .eq('club_id', clubId);
    return rows.isEmpty
        ? ImprovementRule.standard
        : ImprovementRule.fromRow(rows.first);
  } on PostgrestException catch (e) {
    // The SQL update hasn't been run yet.
    if (e.code == 'PGRST205' || e.code == '42P01') {
      return ImprovementRule.standard;
    }
    rethrow;
  }
}

/// Saves the club's rule. The SwimHQ formula is saved as "no own rule".
Future<void> saveImprovementRule(String clubId, ImprovementRule rule) => db.rpc(
  'set_improvement_rule',
  params: {
    'p_club_id': clubId,
    'p_method': rule.isStandard
        ? null
        : rule.percent
        ? 'percent'
        : 'seconds',
    'p_seconds': rule.isStandard || rule.percent
        ? null
        : {
            for (final d in improvementDistances)
              '$d': rule.hundredthsFor(d) / 100,
          },
  },
);
