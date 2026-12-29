import 'logic.dart';

// The Saturday playday game: groups race together from Monday to Friday.
// If their attendance reaches the goal, Saturday is a relay / playday.

/// How the horse feels: the closer to the finish line and the further past
/// it, the stronger it gets.
enum HorseMood { sleepy, trotting, determined, strong, champion }

/// This week's race for the groups that play together.
class Playday {
  Playday({
    required this.teamId,
    required this.groupIds,
    required this.groupNames,
    required this.goal,
    required this.alwaysFun,
    required this.percent,
    required this.isFinal,
    required this.isPlayday,
    required this.saturday,
    this.saturdayGroupIds = const [],
    this.isOwn = false,
  });

  factory Playday.fromRow(Map<String, dynamic> r) => Playday(
    teamId: r['team_id'] as String,
    groupIds: List<String>.from(r['group_ids'] as List),
    groupNames: List<String>.from(r['group_names'] as List),
    goal: (r['goal'] as num).toInt(),
    alwaysFun: r['always_fun'] == true,
    percent: (r['percent'] as num?)?.toInt(),
    isFinal: r['is_final'] == true,
    isPlayday: r['is_playday'] == true,
    saturday: DateTime.parse(r['saturday'] as String),
    saturdayGroupIds: List<String>.from(
      r['saturday_group_ids'] as List? ?? const [],
    ),
    isOwn: r['is_own'] == true,
  );

  final String teamId;
  final List<String> groupIds;
  final List<String> groupNames;
  final int goal;

  /// Every Saturday is a fun one, whatever the attendance.
  final bool alwaysFun;

  /// Everyone's attendance from Monday to Friday, rounded down. Null when
  /// nothing is marked yet.
  final int? percent;

  /// The week's attendance is all in.
  final bool isFinal;

  /// The goal is reached so far (or [alwaysFun]).
  final bool isPlayday;
  final DateTime saturday;

  /// The groups with training that Saturday.
  final List<String> saturdayGroupIds;

  /// The swimmer whose page this is runs in this team.
  final bool isOwn;

  /// "Stallions + Chargers".
  String get names => groupNames.join(' + ');

  /// What the bar says. [groupId] is the swimmer's own group, to know if
  /// they train that Saturday; null leaves that out.
  String message({String? groupId, DateTime? now}) {
    final today = dateOnly(now);
    if (today.isAfter(saturday)) {
      if (alwaysFun) return 'Every Saturday is a fun Saturday!';
      return isPlayday
          ? 'You made it! Saturday was relay / playday. '
                'A new race starts on Monday.'
          : 'Saturday was regular training. A new race starts on Monday.';
    }
    final day = today == saturday ? 'Today' : 'Saturday';
    if ((alwaysFun || isFinal) &&
        groupId != null &&
        !saturdayGroupIds.contains(groupId)) {
      return '${isPlayday && !alwaysFun ? 'You reached the finish line! ' : ''}'
          'No training is on the schedule this Saturday.';
    }
    if (alwaysFun) {
      return today == saturday
          ? 'Today is fun Saturday!'
          : 'Every Saturday is a fun Saturday!';
    }
    if (isFinal) {
      return isPlayday
          ? 'You did it! $day is relay / playday!'
          : '$day is a regular training day. A new race starts on Monday.';
    }
    final p = percent;
    if (p == null) {
      return 'Reach $goal% by Friday and Saturday is relay / playday!';
    }
    return isPlayday
        ? 'Past the finish line! Stay at $goal% or more until Friday '
              'for relay / playday on Saturday.'
        : '${goal - p}% more to make Saturday relay / playday!';
  }

  /// What a training on [day] is called, or null when this race doesn't
  /// decide it (another day, or another group's session).
  String? saturdayLabel(DateTime day, String? groupId) {
    if (!groupIds.contains(groupId)) return null;
    if (alwaysFun) {
      return day.weekday == DateTime.saturday ? 'Fun Saturday!' : null;
    }
    if (dateOnly(day) != saturday) return null;
    if (!isFinal) return 'Relay / playday if your groups reach $goal%';
    return isPlayday ? 'Relay / playday!' : 'Regular training day';
  }
}

/// The races on several children's pages as one: each team once, own teams
/// first.
List<Playday> mergeRaces(Iterable<List<Playday>> races) {
  final byTeam = <String, Playday>{};
  for (final p in races.expand((r) => r)) {
    if (p.isOwn || !byTeam.containsKey(p.teamId)) byTeam[p.teamId] = p;
  }
  return [
    ...byTeam.values.where((p) => p.isOwn),
    ...byTeam.values.where((p) => !p.isOwn),
  ];
}

/// The horse's mood at [percent] when the finish line is at [goal].
HorseMood horseMood(num percent, int goal) {
  if (percent >= goal) {
    // Halfway from the finish line to 100% it is a champion.
    return percent >= goal + (100 - goal) / 2
        ? HorseMood.champion
        : HorseMood.strong;
  }
  if (percent * 3 >= goal * 2) return HorseMood.determined;
  return percent * 3 >= goal ? HorseMood.trotting : HorseMood.sleepy;
}
