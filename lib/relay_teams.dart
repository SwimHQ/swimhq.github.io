/// Relay squad maker: forms evenly matched relay teams from the swimmers
/// at training. Pure logic (no screens), so it can be tested; the screen
/// is lib/screens/relay_teams_screen.dart.
library;

import 'dart:math' as math;

import 'export/export.dart' show htmlEscape;
import 'logic.dart';
import 'models.dart';

/// What each leg of the relay is, so teams are matched on the right times.
/// Null [stroke] is "all strokes": the average of the four 50s.
class RelayLeg {
  const RelayLeg(this.stroke, this.distance);
  final String? stroke;
  final int distance;

  String get label =>
      stroke == null ? 'All strokes' : SwimEvent(stroke!, distance).label;

  @override
  bool operator ==(Object other) =>
      other is RelayLeg && other.stroke == stroke && other.distance == distance;

  @override
  int get hashCode => Object.hash(stroke, distance);
}

/// The choices in the "Match teams by" dropdown.
const relayLegChoices = [
  RelayLeg('free', 50),
  RelayLeg('free', 100),
  RelayLeg('back', 50),
  RelayLeg('breast', 50),
  RelayLeg('fly', 50),
  RelayLeg(null, 50),
];

/// A training group taking part. A higher [level] is a stronger group.
typedef RelayGroup = ({String name, int level});

/// One swimmer who can be put on a relay team. [legCs] is their time for
/// one leg in hundredths; [estimated] when they have no best time for it,
/// so the app worked it out.
class RelaySwimmer {
  const RelaySwimmer({
    required this.swimmer,
    required this.age,
    required this.legCs,
    required this.estimated,
    this.group,
  });
  final Swimmer swimmer;
  final int age;
  final int legCs;
  final bool estimated;

  /// The training group they are here with.
  final RelayGroup? group;

  String get id => swimmer.id;
  bool get isBoy => swimmer.gender == 'male';
}

// ---------- Leg times ----------

/// How much slower each stroke is than freestyle, roughly.
const _strokeFactor = {'free': 1.0, 'fly': 1.10, 'back': 1.15, 'breast': 1.29};

/// How many times longer each distance takes than a 50.
const _distanceFactor = {50: 1.0, 100: 2.2, 200: 4.8};

/// Short course times are about 2% faster (more turns), so long course
/// times are brought down to compare the two fairly.
const _lcmToScm = 0.98;

double _factor(String stroke, int distance) =>
    _strokeFactor[stroke]! * _distanceFactor[distance]!;

/// A typical 50 Free in hundredths by age and gender. Only the shape
/// matters: it is scaled to how fast this club's swimmers really are.
double _typical50Free(int age, bool boy) {
  const points = [(6, 6200), (8, 4900), (10, 4000), (12, 3450), (14, 3080)];
  var cs = 2850.0;
  if (age <= points.first.$1) {
    cs = points.first.$2.toDouble();
  } else if (age < 17) {
    for (var i = 0; i < points.length; i++) {
      final (a, t) = points[i];
      final (b, u) = i + 1 < points.length ? points[i + 1] : (17, 2850);
      if (age >= a && age < b) cs = t + (u - t) * (age - a) / (b - a);
    }
  }
  return boy ? cs : cs * (age >= 13 ? 1.09 : 1.02);
}

/// The fastest of [swims], each turned into a 50 Free time so different
/// events can be compared. Null when there are none.
double? _best50Free(Iterable<SwimResult> swims) {
  double? best;
  for (final r in swims) {
    final cs =
        r.timeCs *
        (r.course == 'lcm' ? _lcmToScm : 1) /
        _factor(r.stroke, r.distance);
    if (best == null || cs < best) best = cs;
  }
  return best;
}

bool _usable(SwimResult r) =>
    _strokeFactor.containsKey(r.stroke) &&
    _distanceFactor.containsKey(r.distance);

/// One swimmer's time for a leg from their own swims, and whether it had
/// to be estimated: their best in the event; else their best in the same
/// stroke over another distance; else their best in any stroke. Null
/// when they have no useful times.
(double, bool)? _ownTime(List<SwimResult> swims, String stroke, int distance) {
  final factor = _factor(stroke, distance);
  final exact = _best50Free(
    swims.where((r) => r.stroke == stroke && r.distance == distance),
  );
  if (exact != null) return (exact * factor, false);
  final near =
      _best50Free(swims.where((r) => r.stroke == stroke)) ?? _best50Free(swims);
  return near == null ? null : (near * factor, true);
}

/// Each swimmer with their time for one [leg]. Swimmers with no times at
/// all get an estimate from their age and gender, scaled to how fast the
/// others in their training group are (or everyone, when fewer than three
/// in the group have times). [groups] is each swimmer's group by id.
List<RelaySwimmer> relaySwimmers(
  Iterable<Swimmer> swimmers,
  Iterable<SwimResult> results,
  RelayLeg leg, {
  Map<String, RelayGroup> groups = const {},
  DateTime? today,
}) {
  final byId = <String, List<SwimResult>>{};
  for (final r in results.where(_usable)) {
    (byId[r.swimmerId] ??= []).add(r);
  }
  final strokes = leg.stroke == null
      ? _strokeFactor.keys.toList()
      : [leg.stroke!];
  double typical(Swimmer s) =>
      _typical50Free(ageOn(s.birthDate, today), s.gender == 'male') *
      strokes.fold(0.0, (n, k) => n + _factor(k, leg.distance)) /
      strokes.length;

  final list = swimmers.toList();
  final own = <String, (double, bool)>{};
  for (final s in list) {
    final times = [
      for (final k in strokes)
        ?_ownTime(byId[s.id] ?? const [], k, leg.distance),
    ];
    if (times.isEmpty) continue;
    own[s.id] = (
      times.fold(0.0, (n, t) => n + t.$1) / times.length,
      times.any((t) => t.$2),
    );
  }
  // How these swimmers compare with the typical times: the middle ratio.
  double? middle(Iterable<Swimmer> of, {int atLeast = 1}) {
    final ratios = [
      for (final s in of)
        if (own[s.id] != null) own[s.id]!.$1 / typical(s),
    ]..sort();
    return ratios.length < atLeast ? null : ratios[ratios.length ~/ 2];
  }

  final everyone = middle(list) ?? 1.0;
  final scale = {
    for (final g in groups.values.toSet())
      g: middle(list.where((s) => groups[s.id] == g), atLeast: 3) ?? everyone,
  };
  return [
    for (final s in list)
      RelaySwimmer(
        swimmer: s,
        age: ageOn(s.birthDate, today),
        legCs: (own[s.id]?.$1 ?? typical(s) * (scale[groups[s.id]] ?? everyone))
            .round(),
        estimated: own[s.id]?.$2 ?? true,
        group: groups[s.id],
      ),
  ];
}

// ---------- Legs in one team ----------

/// Who swims each leg, in order: second fastest starts, fastest finishes.
/// A team with fewer than [legs] swimmers has someone swim again: whoever
/// brings the team closest to [targetCs] per leg, and never two legs in a
/// row when that can be avoided.
List<RelaySwimmer> relayOrder(
  List<RelaySwimmer> team,
  int legs,
  double targetCs,
) {
  if (team.isEmpty) return const [];
  final sorted = [...team]..sort((a, b) => a.legCs.compareTo(b.legCs));
  final order = [...sorted.skip(1), sorted.first];
  for (final again in _swimAgain(team, legs, targetCs)) {
    // The spot furthest from their other legs, keeping the last leg.
    var bestAt = 0;
    var bestGap = -1;
    for (var i = 0; i < order.length; i++) {
      final gap = [
        for (var j = 0; j < order.length; j++)
          if (order[j].id == again.id) j < i ? i - j : j + 1 - i,
      ].reduce(math.min);
      if (gap > bestGap) (bestAt, bestGap) = (i, gap);
    }
    order.insert(bestAt, again);
  }
  return order;
}

/// The swimmers who swim an extra leg so the team has [legs] legs.
/// Nobody swims a third leg before everyone has swum two.
List<RelaySwimmer> _swimAgain(
  List<RelaySwimmer> team,
  int legs,
  double targetCs,
) {
  final extra = <RelaySwimmer>[];
  if (team.isEmpty) return extra;
  var total = team.fold(0, (n, s) => n + s.legCs);
  var left = [...team];
  while (team.length + extra.length < legs) {
    if (left.isEmpty) left = [...team];
    final missing = legs - team.length - extra.length;
    final wanted = (targetCs * legs - total) / missing;
    left.sort(
      (a, b) => (a.legCs - wanted).abs().compareTo((b.legCs - wanted).abs()),
    );
    final pick = left.removeAt(0);
    extra.add(pick);
    total += pick.legCs;
  }
  return extra;
}

/// The average leg time over everyone on the teams.
double averageLegCs(Iterable<RelaySwimmer> swimmers) => swimmers.isEmpty
    ? 0
    : swimmers.fold(0, (n, s) => n + s.legCs) / swimmers.length;

/// How many legs each team swims: the size of the biggest team.
int relayLegCount(List<List<RelaySwimmer>> teams) =>
    teams.fold(0, (n, t) => math.max(n, t.length));

/// The order and expected time of every team.
List<({List<RelaySwimmer> order, int totalCs})> relayLineups(
  List<List<RelaySwimmer>> teams,
) {
  final legs = relayLegCount(teams);
  final target = averageLegCs(teams.expand((t) => t));
  return [
    for (final t in teams)
      () {
        final order = relayOrder(t, legs, target);
        return (order: order, totalCs: order.fold(0, (n, s) => n + s.legCs));
      }(),
  ];
}

// ---------- Forming the teams ----------

/// The age bands spread over the teams.
int relayAgeBand(int age) => switch (age) {
  <= 8 => 0,
  <= 10 => 1,
  <= 12 => 2,
  <= 14 => 3,
  <= 16 => 4,
  _ => 5,
};

/// The most teams [swimmers] can make: at least two on each.
int maxRelayTeams(int swimmers) => math.max(2, swimmers ~/ 2);

/// The number of teams to start with: as close to four each as possible.
int suggestedRelayTeams(int swimmers) =>
    (swimmers / 4).round().clamp(2, maxRelayTeams(swimmers));

/// Splits everyone into [teamCount] teams whose sizes differ by at most
/// one. Boys and girls are spread evenly first, then the training groups,
/// then ages, then the teams are made as equal in speed as possible. Another [seed] gives other
/// teams that are just as fair (Shuffle).
List<List<RelaySwimmer>> makeRelayTeams(
  List<RelaySwimmer> swimmers,
  int teamCount, {
  int seed = 0,
}) {
  if (swimmers.isEmpty || teamCount < 1) return const [];
  final count = math.min(teamCount, swimmers.length);
  final random = math.Random(seed);
  final scorer = _Scorer(swimmers, count);
  // Fastest first, so each round of picks has swimmers of similar speed.
  final bySpeed = [...swimmers]..sort((a, b) => a.legCs.compareTo(b.legCs));

  List<List<RelaySwimmer>>? best;
  var bestCost = double.infinity;
  for (var attempt = 0; attempt < 8; attempt++) {
    final teams = [for (var i = 0; i < count; i++) <RelaySwimmer>[]];
    for (var i = 0; i < bySpeed.length; i += count) {
      final round = bySpeed.skip(i).take(count).toList()..shuffle(random);
      final order = [for (var t = 0; t < count; t++) t];
      if (round.length < count) order.shuffle(random);
      for (final (j, s) in round.indexed) {
        teams[order[j]].add(s);
      }
    }
    final cost = _improve(teams, scorer);
    if (cost < bestCost - 1e-9) (best, bestCost) = (teams, cost);
  }
  return best!;
}

/// Swaps swimmers between teams for as long as that makes them fairer.
/// Returns the final cost.
double _improve(List<List<RelaySwimmer>> teams, _Scorer scorer) {
  final costs = [for (final t in teams) scorer.cost(t)];
  var improved = true;
  for (var pass = 0; improved && pass < 40; pass++) {
    improved = false;
    for (var a = 0; a < teams.length; a++) {
      for (var b = a + 1; b < teams.length; b++) {
        for (var i = 0; i < teams[a].length; i++) {
          for (var j = 0; j < teams[b].length; j++) {
            final x = teams[a][i];
            final y = teams[b][j];
            teams[a][i] = y;
            teams[b][j] = x;
            final ca = scorer.cost(teams[a]);
            final cb = scorer.cost(teams[b]);
            if (ca + cb < costs[a] + costs[b] - 1e-9) {
              costs[a] = ca;
              costs[b] = cb;
              improved = true;
            } else {
              teams[a][i] = x;
              teams[b][j] = y;
            }
          }
        }
      }
    }
  }
  return costs.fold<double>(0, (n, c) => n + c);
}

/// Scores how far one team is from its fair share. Lower is fairer.
class _Scorer {
  _Scorer(List<RelaySwimmer> all, int teams)
    : target = averageLegCs(all),
      legs = (all.length / teams).ceil(),
      boyShare = all.where((s) => s.isBoy).length / all.length,
      averageAge = all.fold(0, (n, s) => n + s.age) / all.length {
    final levels = {for (final s in all) s.group?.level ?? 0}.toList()..sort();
    final groups = {for (final s in all) s.group}.toList();
    groupShare = List.filled(groups.length, 0);
    _groups = List.filled(groups.length, 0);
    for (final s in all) {
      bandShare[relayAgeBand(s.age)] += 1 / all.length;
      _groupOf[s.id] = groups.indexOf(s.group);
      groupShare[_groupOf[s.id]!] += 1 / all.length;
      _rankOf[s.id] = levels.indexOf(s.group?.level ?? 0);
      averageRank += _rankOf[s.id]! / all.length;
    }
  }

  // Boys and girls matter most, then groups, then ages, then speed. The
  // group rank means a team without a swimmer from the strongest group
  // gets one from the next group down, not from the weakest.
  static const _genderWeight = 60.0;
  static const _groupWeight = 30.0;
  static const _rankWeight = 25.0;
  static const _bandWeight = 20.0;
  static const _ageWeight = 2.0;

  final double target;
  final int legs;
  final double boyShare;
  final double averageAge;
  final bandShare = List<double>.filled(6, 0);
  final _bands = List<int>.filled(6, 0);

  /// Each swimmer's group (as a number) and how strong it is among the
  /// groups taking part: 0 is the weakest.
  final _groupOf = <String, int>{};
  final _rankOf = <String, int>{};
  late final List<double> groupShare;
  late final List<int> _groups;
  double averageRank = 0;

  double cost(List<RelaySwimmer> team) {
    var boys = 0;
    var ages = 0;
    var total = 0;
    var ranks = 0;
    _groups.fillRange(0, _groups.length, 0);
    _bands.fillRange(0, 6, 0);
    for (final s in team) {
      if (s.isBoy) boys++;
      ages += s.age;
      total += s.legCs;
      _bands[relayAgeBand(s.age)]++;
      _groups[_groupOf[s.id]!]++;
      ranks += _rankOf[s.id]!;
    }
    if (team.length < legs) {
      for (final s in _swimAgain(team, legs, target)) {
        total += s.legCs;
      }
    }
    double sq(double v) => v * v;
    // Percent faster or slower than the average team.
    var cost = sq((total / legs - target) / target * 100);
    cost += _genderWeight * sq(boys - boyShare * team.length);
    cost += _ageWeight * sq(ages / team.length - averageAge);
    cost += _rankWeight * sq(ranks / team.length - averageRank);
    for (var g = 0; g < _groups.length; g++) {
      cost += _groupWeight * sq(_groups[g] - groupShare[g] * team.length);
    }
    for (var b = 0; b < 6; b++) {
      cost += _bandWeight * sq(_bands[b] - bandShare[b] * team.length);
    }
    return cost;
  }
}

// ---------- Words and printing ----------

/// "2 boys, 2 girls  ·  ages 9-15 (average 12)".
String relayTeamLine(List<RelaySwimmer> team) {
  if (team.isEmpty) return 'No swimmers';
  String n(int count, String one) => '$count ${count == 1 ? one : '${one}s'}';
  final boys = team.where((s) => s.isBoy).length;
  final ages = [for (final s in team) s.age]..sort();
  final average = (ages.fold(0, (a, b) => a + b) / ages.length).round();
  final range = ages.first == ages.last
      ? 'age ${ages.first}'
      : 'ages ${ages.first}-${ages.last} (average $average)';
  return '${n(boys, 'boy')}, ${n(team.length - boys, 'girl')}  ·  $range';
}

/// "1 Seniors, 2 Juniors 1, 1 Devs 2": how many from each training group,
/// strongest group first. Empty when the groups aren't known.
String relayGroupLine(List<RelaySwimmer> team) {
  final counts = <RelayGroup, int>{};
  for (final s in team) {
    if (s.group case final g?) counts[g] = (counts[g] ?? 0) + 1;
  }
  final groups = counts.keys.toList()
    ..sort((a, b) {
      final byLevel = b.level.compareTo(a.level);
      return byLevel != 0 ? byLevel : a.name.compareTo(b.name);
    });
  return [for (final g in groups) '${counts[g]} ${g.name}'].join(', ');
}

/// "33.10" for one swimmer's leg, or "~33.10" when it is estimated.
String relayLegTime(RelaySwimmer s) =>
    '${s.estimated ? '~' : ''}${formatSwimTime(s.legCs)}';

/// The teams as a printable page (Save as PDF): two teams side by side.
String relayTeamsHtml({
  required String clubName,
  required DateTime day,
  required RelayLeg leg,
  required List<List<RelaySwimmer>> teams,
}) {
  final b = StringBuffer()
    ..write('<!DOCTYPE html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('$clubName - Relay teams')}</title>')
    ..write('<style>body{font-family:Arial,sans-serif;font-size:13px}')
    ..write('h1{font-size:18px;margin:0}h2{font-size:15px;margin:0 0 2px}')
    ..write('.t{display:inline-block;vertical-align:top;width:47%;')
    ..write('margin:14px 2% 0 0;break-inside:avoid}')
    ..write('table{border-collapse:collapse;width:100%;margin-top:4px}')
    ..write('td{border:1px solid #bbb;padding:4px 6px}')
    ..write('.n{width:20px;text-align:right}.c{text-align:right}')
    ..write('</style></head><body>')
    ..write('<h1>${htmlEscape(clubName)} - Relay teams</h1>')
    ..write('<div>${formatDate(day)}  ·  matched by ${leg.label}</div>');
  for (final (i, line) in relayLineups(teams).indexed) {
    b
      ..write('<div class="t"><h2>Team ${i + 1}</h2>')
      ..write('<div>${htmlEscape(relayTeamLine(teams[i]))}</div>')
      ..write('<div>${htmlEscape(relayGroupLine(teams[i]))}</div>')
      ..write('<table>');
    final seen = <String>{};
    for (final (n, s) in line.order.indexed) {
      final again = !seen.add(s.id);
      b
        ..write('<tr><td class="n">${n + 1}</td>')
        ..write('<td>${htmlEscape(s.swimmer.fullName)}')
        ..write('${again ? ' (again)' : ''}</td>')
        ..write('<td class="c">${relayLegTime(s)}</td></tr>');
    }
    b.write(
      '<tr><td></td><td><b>Expected total</b></td>'
      '<td class="c"><b>${formatSwimTime(line.totalCs)}</b></td></tr>'
      '</table></div>',
    );
  }
  b.write(
    '<p>~ means estimated, because there is no best time for it yet.</p>',
  );
  return (b..write('</body></html>')).toString();
}
