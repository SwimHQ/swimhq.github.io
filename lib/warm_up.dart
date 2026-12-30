/// The pre-swim warm-up a head coach writes for their club: reading and
/// saving it. A club has none until then.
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

  /// The safety line under everything. Can be empty.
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

/// The club's warm-up, or null when the coach has not set it up yet.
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
    // The SQL update hasn't been run yet.
    if (e.code == 'PGRST205' || e.code == '42P01') return null;
    rethrow;
  }
}

/// Saves the club's warm-up, or deletes it with null.
Future<void> saveClubWarmUp(String clubId, WarmUp? warmUp) => db.rpc(
  'set_club_warm_up',
  params: {'p_club_id': clubId, 'p_content': warmUp?.toJson()},
);

/// The pop-up's title and words for swimmers when there is no warm-up yet.
const noWarmUpTitle = 'Your coach is still warming up!';
const noWarmUpText = 'No pre-swim warm-up here yet. Check back soon.';
