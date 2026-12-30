import 'package:material_ui/material_ui.dart';

import '../attendance_rules.dart';
import '../club_logo/club_logo.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/attendance_dashboard.dart';
import '../widgets/common.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import 'team_records_screen.dart';

/// A club as an admin of one of its extra organizations sees it: the
/// attendance summary, the swimmers with their times, and the Hall of
/// Fame. There is nothing to change here, and the database refuses
/// changes from these admins too.
class ClubViewScreen extends StatefulWidget {
  const ClubViewScreen({
    super.key,
    required this.clubId,
    required this.clubName,
    required this.clubStatus,
  });
  final String clubId;
  final String clubName;
  final String clubStatus;

  @override
  State<ClubViewScreen> createState() => _ClubViewScreenState();
}

class _ClubViewScreenState extends State<ClubViewScreen> {
  late Future<(List<Swimmer>, Map<String, String>)> _data = _load();
  String _filter = '';

  Membership get _club => Membership(
    clubId: widget.clubId,
    clubName: widget.clubName,
    clubStatus: widget.clubStatus,
    role: Membership.viewerRole,
    canCreateGroups: false,
    canMoveSwimmers: false,
  );

  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.clubId);
    AttendanceRules.enter(widget.clubId);
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.clubId);
    AttendanceRules.leave(widget.clubId);
    super.dispose();
  }

  /// The active swimmers A to Z, and the name of each group by its id.
  Future<(List<Swimmer>, Map<String, String>)> _load() async {
    final rows = await selectAllRows(
      () => db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.clubId)
          .eq('status', 'active')
          .order('id'),
    );
    final groups = await db
        .from('groups')
        .select('id, name')
        .eq('club_id', widget.clubId);
    return (
      [for (final r in rows) Swimmer.fromRow(r)]..sort(compareSwimmers),
      {for (final g in groups) g['id'] as String: g['name'] as String? ?? ''},
    );
  }

  void _push(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.clubName),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const ListTile(
              leading: Icon(Icons.visibility_outlined),
              title: Text('View only'),
              subtitle: Text(
                'This club\'s main organization manages it. You can see its '
                'swimmers, times and attendance.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: AttendanceDashboard(club: _club),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: () => _push(TeamRecordsScreen(club: _club)),
                  icon: const Icon(Icons.emoji_events),
                  label: const Text('Hall of Fame'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(
                'Swimmers',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Find by name',
                ),
                onChanged: (v) => setState(() => _filter = v.trim()),
              ),
            ),
            FutureBuilder<(List<Swimmer>, Map<String, String>)>(
              future: _data,
              builder: (context, snapshot) {
                final data = snapshot.data;
                if (data == null) {
                  return LoadState(
                    error: snapshot.error,
                    onRetry: () => setState(() {
                      _data = _load();
                    }),
                  );
                }
                final (swimmers, groups) = data;
                final shown = [
                  for (final s in swimmers)
                    if (s.searchName.toLowerCase().contains(
                      _filter.toLowerCase(),
                    ))
                      s,
                ];
                if (shown.isEmpty) {
                  return const ListTile(title: Text('No swimmers found.'));
                }
                return Column(
                  children: [
                    for (final s in shown)
                      ListTile(
                        leading: const Icon(Icons.pool),
                        title: Text(s.listName),
                        subtitle: Text(groups[s.currentGroupId] ?? 'No group'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _push(SwimmerViewScreen(club: _club, swimmer: s)),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// One swimmer's best times and attendance, view only.
class SwimmerViewScreen extends StatelessWidget {
  const SwimmerViewScreen({
    super.key,
    required this.club,
    required this.swimmer,
  });
  final Membership club;
  final Swimmer swimmer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(swimmer.displayName),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          children: [
            SwimmerBests(swimmer: swimmer, club: club, title: 'Personal bests'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              child: Text(
                'Attendance',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            SwimmerAttendance(swimmerId: swimmer.id),
          ],
        ),
      ),
    );
  }
}
