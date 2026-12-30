/// The pre-swim warm-up: the SwimHQ one, and reading and saving a club's
/// own. A club without its own uses the SwimHQ one.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'widgets/common.dart' show db;

/// One move, like "Squat, stand into streamline" / "8". Its number is its
/// place in the whole warm-up.
class WarmUpMove {
  const WarmUpMove(this.name, this.amount, {this.short = false});

  final String name;
  final String amount;

  /// Also in the short version: its number is in a filled circle.
  final bool short;
}

/// A heading with about how long it takes, and its moves.
typedef WarmUpPart = ({String title, int minutes, List<WarmUpMove> moves});

/// Everything on the "Pre-swim warm-up" page.
class WarmUp {
  const WarmUp({
    required this.title,
    required this.shortMinutes,
    required this.parts,
    required this.notes,
    required this.safety,
  });

  /// Reads a warm-up saved by [toJson].
  factory WarmUp.fromJson(Map<String, dynamic> json) => WarmUp(
    title: json['title'] as String,
    shortMinutes: (json['short_minutes'] as num).toInt(),
    parts: [
      for (final p in json['parts'] as List)
        (
          title: p['title'] as String,
          minutes: (p['minutes'] as num).toInt(),
          moves: [
            for (final m in p['moves'] as List)
              WarmUpMove(
                m['name'] as String,
                m['amount'] as String,
                short: m['short'] == true,
              ),
          ],
        ),
    ],
    notes: [
      for (final n in json['notes'] as List)
        (n['when'] as String, n['do'] as String),
    ],
    safety: json['safety'] as String,
  );

  final String title;

  /// How long the short version takes.
  final int shortMinutes;
  final List<WarmUpPart> parts;

  /// The lines at the bottom: when, and what to do.
  final List<(String, String)> notes;

  /// The safety line under everything.
  final String safety;

  /// How long the full version takes: all parts together.
  int get fullMinutes => parts.fold(0, (sum, p) => sum + p.minutes);

  /// All moves of all parts, in order.
  List<WarmUpMove> get moves => [for (final p in parts) ...p.moves];

  /// Whether there are two versions: some moves are in the short one, but
  /// not all.
  bool get hasShort => moves.any((m) => m.short) && moves.any((m) => !m.short);

  Map<String, dynamic> toJson() => {
    'title': title,
    'short_minutes': shortMinutes,
    'parts': [
      for (final p in parts)
        {
          'title': p.title,
          'minutes': p.minutes,
          'moves': [
            for (final m in p.moves)
              {'name': m.name, 'amount': m.amount, 'short': m.short},
          ],
        },
    ],
    'notes': [
      for (final (time, plan) in notes) {'when': time, 'do': plan},
    ],
    'safety': safety,
  };
}

/// The club's own warm-up, or null when it uses [swimHQWarmUp].
Future<WarmUp?> loadClubWarmUp(String clubId) async {
  try {
    final rows = await db
        .from('club_warm_ups')
        .select('content')
        .eq('club_id', clubId);
    return rows.isEmpty
        ? null
        : WarmUp.fromJson(rows.first['content'] as Map<String, dynamic>);
  } on PostgrestException catch (e) {
    // The SQL update hasn't been run yet: every club has the SwimHQ one.
    if (e.code == 'PGRST205' || e.code == '42P01') return null;
    rethrow;
  }
}

/// Saves the club's own warm-up, or goes back to [swimHQWarmUp] with null.
Future<void> saveClubWarmUp(String clubId, WarmUp? warmUp) => db.rpc(
  'set_club_warm_up',
  params: {'p_club_id': clubId, 'p_content': warmUp?.toJson()},
);

/// The warm-up every club starts with (Miguel's own).
const swimHQWarmUp = WarmUp(
  title: 'Dynamic warm-up',
  shortMinutes: 8,
  parts: _parts,
  notes: _notes,
  safety:
      'Check bands for tears before you start. Stop if anything hurts. Under '
      '18: do this with a coach or adult nearby.',
);

const List<WarmUpPart> _parts = [
  (
    title: 'Warm up',
    minutes: 1,
    moves: [
      WarmUpMove('Skips on the spot, arms swinging', '40 s', short: true),
      WarmUpMove('High knees, then heel kicks', '20 s each'),
    ],
  ),
  (
    title: 'Open up',
    minutes: 7,
    moves: [
      WarmUpMove(
        'Arm circles: forward, back, opposite',
        '10 each way',
        short: true,
      ),
      WarmUpMove(
        'Leg swings: front-back, side-side',
        '10 each way, each leg',
        short: true,
      ),
      WarmUpMove(
        'Walking lunge, turn and reach overhead',
        '5 each side',
        short: true,
      ),
      WarmUpMove('Squat, stand into streamline', '8', short: true),
      WarmUpMove('Thread the needle, then open up', '6 each side'),
      WarmUpMove('Ankle rocks, knee over toes', '10 each side'),
      WarmUpMove('Standing body wave', '8'),
    ],
  ),
  (
    title: 'Switch on with bands',
    minutes: 4,
    moves: [
      WarmUpMove('Band pull-apart', '12', short: true),
      WarmUpMove('Band turn-out, elbows at the sides', '12', short: true),
      WarmUpMove(
        'Streamline dead bug, pull the band apart',
        '6 each side',
        short: true,
      ),
      WarmUpMove('High-elbow pull, partner holds the band', '10 each arm'),
      WarmUpMove('Band rotation, partner holds, hips lead', '8 each side'),
    ],
  ),
  (
    title: 'Fire up, dry floor only',
    minutes: 3,
    moves: [
      WarmUpMove('Quick ankle hops', '20'),
      WarmUpMove('Jump to streamline, soft landing', '4', short: true),
      WarmUpMove('Fast arms in your own stroke', '2 x 10 s', short: true),
      WarmUpMove('Partner claps, you jump', '3'),
    ],
  ),
];

const List<(String, String)> _notes = [
  ('Moves 7 and 12', 'On a towel or mat'),
  ('Before pool warm-up', 'Full version'),
  ('20 min before a race', 'Short version'),
  ('Behind the blocks', 'Fast arms 10 s, 2 streamline jumps'),
  ('Under 30 min between', 'Swim down, then 10, 4 and 17'),
];
