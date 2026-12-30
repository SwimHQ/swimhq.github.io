/// The fun extras a club can turn off. All are on to start.
library;

import 'package:material_ui/material_ui.dart';

import 'open_club.dart';
import 'widgets/common.dart' show db;

class ClubExtras {
  const ClubExtras({
    this.streaks = true,
    this.highFives = true,
    this.leaderboards = true,
  });

  factory ClubExtras.fromRow(Map<String, dynamic> row) => ClubExtras(
    streaks: row['streaks'] as bool,
    highFives: row['high_fives'] as bool,
    leaderboards: row['leaderboards'] as bool,
  );

  /// The fire for coming to training on time, day after day.
  final bool streaks;

  /// Swimmers give a teammate's new best time a clap or a fire.
  final bool highFives;

  /// Swimmers and parents see the leaderboards. Coaches always do.
  final bool leaderboards;

  static final setting = ClubSetting(
    'club_extras',
    standard: const ClubExtras(),
    fromRow: ClubExtras.fromRow,
  );

  /// The extras of the club on screen.
  static ClubExtras get shown => setting.shown;

  /// Saves a club's choice (head coach only).
  static Future<void> save(String clubId, ClubExtras extras) async {
    await db.rpc(
      'set_club_extras',
      params: {
        'p_club_id': clubId,
        'p_streaks': extras.streaks,
        'p_high_fives': extras.highFives,
        'p_leaderboards': extras.leaderboards,
      },
    );
    setting.saved(clubId, extras);
  }
}

/// Shows [child], a leaderboard on a family's page, unless the club keeps
/// the leaderboards to its coaches.
class FamilyLeaderboards extends StatefulWidget {
  const FamilyLeaderboards({super.key, required this.child});
  final Widget child;

  @override
  State<FamilyLeaderboards> createState() => _FamilyLeaderboardsState();
}

class _FamilyLeaderboardsState extends State<FamilyLeaderboards> {
  late final Future<void> _ready = OpenClub.ready();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _ready,
    builder: (context, snapshot) =>
        snapshot.connectionState == ConnectionState.done &&
            ClubExtras.shown.leaderboards
        ? widget.child
        : const SizedBox.shrink(),
  );
}
