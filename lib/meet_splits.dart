/// Splits for meet swims: reading typed times, lap times and the
/// landscape splits report (Save as PDF). Pure Dart so it can be tested.
library;

import 'logic.dart' show formatSwimTime, parseSwimTime;
import 'meet_program.dart' show parseSeconds;

/// One swim of a meet, read from event_program_swims, with its splits.
class SplitSwim {
  SplitSwim({
    required this.id,
    this.swimmerId = '',
    this.lastName = '',
    required this.swimmerName,
    required this.eventNumber,
    required this.ageGroup,
    required this.race,
    required this.heat,
    required this.lane,
    required this.seed,
    required this.session,
    required this.relayTeam,
    required this.splitLength,
    required this.splits,
  });

  factory SplitSwim.fromRow(Map<String, dynamic> r) {
    final s = (r['swimmers'] as Map?) ?? const {};
    return SplitSwim(
      id: (r['id'] as num).toInt(),
      swimmerId: r['swimmer_id'] as String? ?? '',
      lastName: s['last_name'] as String? ?? '',
      swimmerName: '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim(),
      eventNumber: r['event_number'] as String? ?? '',
      ageGroup: r['age_group'] as String? ?? '',
      race: r['race'] as String? ?? '',
      heat: (r['heat'] as num?)?.toInt(),
      lane: (r['lane'] as num?)?.toInt(),
      seed: r['seed'] as String? ?? '',
      session: r['session'] as String? ?? '',
      relayTeam: r['relay_team'] as String?,
      splitLength: (r['split_length'] as num?)?.toInt(),
      splits: [
        for (final t in (r['splits'] as List?) ?? const [])
          t == null ? null : (t as num).toDouble(),
      ],
    );
  }

  final int id;
  final String swimmerId;
  final String lastName;
  final String swimmerName;
  final String eventNumber;
  final String ageGroup;
  final String race;
  final int? heat;
  final int? lane;
  final String seed;
  final String session;
  final String? relayTeam;
  int? splitLength;

  /// Times from the start at each split, in seconds; the last is the
  /// final time. Null where not typed.
  List<double?> splits;

  bool get isRelay => race.toLowerCase().contains('relay');

  /// The distance this swimmer swims: a relay leg is a quarter.
  int get distance {
    final m = RegExp(r'^(\d+)').firstMatch(race.trim());
    final d = m == null ? 0 : int.parse(m[1]!);
    return isRelay ? d ~/ 4 : d;
  }

  /// 25 for 50s, else 50 (100 for 800s and longer).
  int get defaultSplitLength => distance <= 50
      ? 25
      : distance >= 800
      ? 100
      : 50;

  double? get finalTime => splits.isEmpty ? null : splits.last;
  bool get hasSplits => splits.any((t) => t != null);
}

/// The split lengths a coach can pick: 25 m for 50s, 25 or 50 m for
/// 100s, 50 or 100 m for 200s and longer.
List<int> splitChoices(int distance) => distance <= 50
    ? const [25]
    : distance <= 100
    ? const [25, 50]
    : const [50, 100];

/// Reads the splits box: times from the start separated by spaces,
/// commas or new lines; "-" or "x" for a split that was missed. Returns
/// the times and a problem (null when they are fine) for a race of
/// [distance] split every [length] m. Typing only one time saves just
/// the final time.
({List<double?> times, String? problem}) readSplitBox(
  String text,
  int distance,
  int length,
) {
  final tokens = [
    for (final t in text.trim().split(RegExp(r'[\s,;]+')))
      if (t.isNotEmpty) t,
  ];
  if (tokens.isEmpty) return (times: const <double?>[], problem: null);
  final times = <double?>[];
  for (final t in tokens) {
    if (t == '-' || t.toLowerCase() == 'x') {
      times.add(null);
      continue;
    }
    final v = parseTypedTime(t);
    if (v == null) {
      return (
        times: const <double?>[],
        problem: '"$t" is not a time. Type times like 32.15 or 1:05.32.',
      );
    }
    times.add(v);
  }
  final n = splitCount(distance, length);
  if (times.length == 1 && n > 1) {
    return (
      times: [for (var i = 1; i < n; i++) null, times.first],
      problem: null,
    );
  }
  if (times.length != n) {
    return (
      times: const <double?>[],
      problem:
          'Type $n times, one every $length m (the last is the final), '
          'or just the final time. You typed ${times.length}.',
    );
  }
  if (times.last == null) {
    return (
      times: const <double?>[],
      problem: 'The last time is the final time: type it.',
    );
  }
  return (times: times, problem: checkSplits(times));
}

/// Saved splits back as box text: "15.20 32.10", or just the final.
String splitBoxText(List<double?> splits) {
  if (splits.isEmpty) return '';
  if (splits.length > 1 &&
      splits.take(splits.length - 1).every((t) => t == null)) {
    return splits.last == null ? '' : secondsText(splits.last!);
  }
  return [for (final t in splits) t == null ? '-' : secondsText(t)].join(' ');
}

/// How many splits a [distance] has every [length] m (at least 1).
int splitCount(int distance, int length) =>
    distance <= 0 || length <= 0 ? 1 : (distance / length).ceil().clamp(1, 60);

/// "1:05.3", "65.32", "29.9", "1.05.32" -> seconds; null when not a time.
double? parseTypedTime(String s) {
  final cs = parseSwimTime(s);
  return cs == null ? null : cs / 100;
}

/// 65.3 -> "1:05.30", 29.9 -> "29.90".
String secondsText(double seconds) => formatSwimTime((seconds * 100).round());

/// Lap times from times at each split (null where a time is missing).
List<double?> lapTimes(List<double?> cumulative) {
  final laps = <double?>[];
  double? prev = 0;
  for (final t in cumulative) {
    laps.add(t == null || prev == null ? null : t - prev);
    prev = t;
  }
  return laps;
}

/// Problem with the typed times, or null when they are fine: each time
/// must be later than the one before.
String? checkSplits(List<double?> cumulative) {
  double prev = 0;
  for (final t in cumulative) {
    if (t == null) continue;
    if (t <= prev) return 'Each split must be later than the one before.';
    prev = t;
  }
  return null;
}

/// "-1.23" when faster than the seed, "+0.40" when slower, '' without both.
/// Relays have the team's seed, so no difference is shown for a leg.
String dropText(SplitSwim s) {
  if (s.isRelay) return '';
  final seed = parseSeconds(s.seed);
  final fin = s.finalTime;
  if (seed == null || fin == null) return '';
  final d = fin - seed;
  return '${d <= 0 ? '−' : '+'}${d.abs().toStringAsFixed(2)}';
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// The splits report: landscape, one table per race length and split
/// length (so the split columns line up), swims with splits only.
String splitsReportHtml({
  required String title,
  required String subtitle,
  required List<SplitSwim> swims,
}) {
  final withSplits = swims.where((s) => s.hasSplits).toList();
  final groups = <(int, int), List<SplitSwim>>{};
  for (final s in withSplits) {
    final len = s.splitLength ?? s.defaultSplitLength;
    groups.putIfAbsent((s.distance, len), () => []).add(s);
  }
  final keys = groups.keys.toList()
    ..sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );

  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${_esc(title)}</title><style>')
    ..write('@page{size:landscape;margin:10mm}')
    ..write(
      'body{font-family:Arial,sans-serif;margin:16px;color:#0B1220;text-align:center}',
    )
    ..write(
      'h1{font-size:20px;margin:0 0 4px}p.sub{margin:0 0 14px;color:#555}',
    )
    ..write('h2{font-size:14px;margin:18px 0 6px}')
    ..write('table{border-collapse:collapse;width:100%;font-size:11px}')
    ..write('tr{page-break-inside:avoid}')
    ..write(
      'th,td{border-bottom:1px solid #ddd;padding:4px 5px;text-align:center;vertical-align:top}',
    )
    ..write('th{background:#eef4ff;font-size:10px;text-transform:uppercase}')
    ..write('td small{display:block;color:#777;font-size:9px}')
    ..write('td.f{font-weight:bold}.fast{color:#0a7d32}.slow{color:#b42318}')
    ..write('</style></head><body>')
    ..write('<h1>${_esc(title)}</h1><p class="sub">${_esc(subtitle)}</p>');
  if (withSplits.isEmpty) {
    b.write('<p>No splits entered yet.</p>');
  }
  for (final k in keys) {
    final list = groups[k]!;
    final n = splitCount(k.$1, k.$2);
    b
      ..write('<h2>${k.$1} m · splits every ${k.$2} m</h2>')
      ..write('<table><tr><th>Event</th><th>Race</th><th>Heat / Lane</th>')
      ..write('<th>Swimmer</th><th>Seed</th>');
    for (var i = 1; i < n; i++) {
      b.write('<th>${(i * k.$2).clamp(0, k.$1)} m</th>');
    }
    b.write('<th>Final</th><th>+/− seed</th></tr>');
    for (final s in list) {
      final laps = lapTimes(s.splits);
      final who = s.relayTeam == null
          ? s.swimmerName
          : '${s.swimmerName}<small>${_esc(s.relayTeam!)}</small>';
      b
        ..write('<tr><td>${_esc(s.eventNumber)}</td>')
        ..write('<td>${_esc('${s.ageGroup} ${s.race}'.trim())}</td>')
        ..write('<td>${s.heat ?? ''} / ${s.lane ?? ''}</td>')
        ..write('<td><b>${s.relayTeam == null ? _esc(who) : who}</b></td>')
        ..write('<td>${_esc(s.seed)}</td>');
      for (var i = 0; i < n; i++) {
        final t = i < s.splits.length ? s.splits[i] : null;
        final lap = i < laps.length ? laps[i] : null;
        final cls = i == n - 1 ? ' class="f"' : '';
        b.write(
          '<td$cls>${t == null ? '' : secondsText(t)}'
          '${i > 0 && lap != null ? '<small>${secondsText(lap)}</small>' : ''}</td>',
        );
      }
      final drop = dropText(s);
      final dropCls = drop.startsWith('−') ? 'fast' : 'slow';
      b.write('<td class="$dropCls">${_esc(drop)}</td></tr>');
    }
    b.write('</table>');
  }
  b.write('</body></html>');
  return b.toString();
}
