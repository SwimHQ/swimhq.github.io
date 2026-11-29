import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../screens/team_bests_screen.dart';
import '../screens/team_records_screen.dart';
import 'common.dart';

/// The Team bests and Team Records section of the coaches' Team
/// Dashboard: the club records set in the last 30 days, and buttons to
/// open the full Team bests and Team Records screens.
class TeamRecordsSummary extends StatefulWidget {
  const TeamRecordsSummary({
    super.key,
    required this.club,
    this.refreshCount = 0,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<TeamRecordsSummary> createState() => _TeamRecordsSummaryState();
}

class _TeamRecordsSummaryState extends State<TeamRecordsSummary> {
  late Future<List<TeamRecord>> _records = _load();

  /// At most this many new records are listed; the rest are in Team
  /// Records.
  static const _shown = 5;

  Future<List<TeamRecord>> _load() async {
    final rows = await db.rpc(
      'team_records',
      params: {'p_club_id': widget.club.clubId},
    );
    return newTeamRecords([
      for (final r in rows as List) TeamRecord.fromRow(r),
    ]);
  }

  @override
  void didUpdateWidget(TeamRecordsSummary old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount ||
        old.club.clubId != widget.club.clubId) {
      _records = _load();
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text('Team bests & records', style: text.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _open(TeamBestsScreen(club: widget.club)),
                icon: const Icon(Icons.leaderboard_outlined),
                label: const Text('Team bests'),
              ),
              OutlinedButton.icon(
                onPressed: () => _open(TeamRecordsScreen(club: widget.club)),
                icon: const Icon(Icons.emoji_events_outlined),
                label: const Text('Team Records'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            'New club records (last 30 days)',
            style: text.titleSmall,
          ),
        ),
        FutureBuilder<List<TeamRecord>>(
          future: _records,
          builder: (context, snapshot) {
            final records = snapshot.data;
            if (records == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() => _records = _load()),
              );
            }
            if (records.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('No new club records in the last 30 days.'),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in records.take(_shown))
                  ListTile(
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -3),
                    leading: const Icon(Icons.emoji_events_outlined),
                    minLeadingWidth: 24,
                    title: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${r.event.label} ${r.course.toUpperCase()} '
                                '${r.gender == 'male' ? 'Male' : 'Female'} - ',
                          ),
                          TextSpan(
                            text: formatSwimTime(r.timeCs),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          TextSpan(text: ' - ${r.swimmerName}'),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '(${r.meetName} - ${formatDateRange(r.date, r.endDate)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _open(TeamRecordsScreen(club: widget.club)),
                  ),
                if (records.length > _shown)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'and ${records.length - _shown} more in Team Records.',
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
