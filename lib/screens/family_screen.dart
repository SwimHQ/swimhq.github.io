import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/common.dart';
import '../widgets/group_coaches.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_events.dart';
import '../widgets/swimmer_schedule.dart';
import 'team_bests_screen.dart';
import 'team_records_screen.dart';

/// What a swimmer or parent sees when they open their club: their group
/// and its coaches in charge, upcoming events, personal bests, the training schedule and attendance.
/// Swimmers can also open Team bests; parents can't.
/// A parent with several children picks a child at the top.
class FamilyScreen extends StatefulWidget {
  const FamilyScreen({super.key, required this.club});
  final Membership club;

  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  late Future<List<Swimmer>> _swimmers = _load();
  String? _chosenId;
  int _version = 0;

  /// The swimmer's own record, or a parent's linked children.
  Future<List<Swimmer>> _load() async {
    final me = db.auth.currentUser!.id;
    final clubId = widget.club.clubId;
    List<dynamic> rows;
    if (widget.club.role == 'swimmer') {
      rows = await db
          .from('swimmers')
          .select('$swimmerColumns, status')
          .eq('club_id', clubId)
          .eq('user_id', me);
    } else {
      final links = await db
          .from('parent_links')
          .select('swimmer_id')
          .eq('club_id', clubId)
          .eq('parent_user_id', me);
      final ids = [for (final l in links) l['swimmer_id'] as String];
      rows = ids.isEmpty
          ? []
          : await db
                .from('swimmers')
                .select(swimmerColumns)
                .inFilter('id', ids)
                .order('first_name');
    }
    return [for (final r in rows) Swimmer.fromRow(r)];
  }

  void _refresh() => setState(() {
    _swimmers = _load();
    _version++;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.club.clubName),
        actions: const [NotificationBell()],
      ),
      body: FutureBuilder<List<Swimmer>>(
        future: _swimmers,
        builder: (context, snapshot) {
          final swimmers = snapshot.data;
          if (swimmers == null) {
            return LoadState(error: snapshot.error, onRetry: _refresh);
          }
          if (swimmers.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No swimmer is linked to your account yet.'),
            );
          }
          final chosen = swimmers.firstWhere(
            (s) => s.id == _chosenId,
            orElse: () => swimmers.first,
          );
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (swimmers.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final s in swimmers)
                          ChoiceChip(
                            label: Text(s.firstName),
                            selected: s.id == chosen.id,
                            onSelected: (_) => setState(() => _chosenId = s.id),
                          ),
                      ],
                    ),
                  ),
                if (!chosen.active) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Text(
                      'You have left this club. You can still see your own '
                      'times and personal bests here.',
                    ),
                  ),
                  const Divider(height: 32),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    child: Text(
                      'Your personal bests',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SwimmerBests(
                    key: ValueKey('bests-${chosen.id}-$_version'),
                    swimmer: chosen,
                    club: widget.club,
                  ),
                ] else ...[
                  _GroupCard(
                    key: ValueKey('group-${chosen.id}-$_version'),
                    clubId: widget.club.clubId,
                    groupId: chosen.currentGroupId,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      'Upcoming events',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SwimmerEvents(
                    key: ValueKey('events-${chosen.id}-$_version'),
                    swimmerId: chosen.id,
                    limit: 3,
                  ),
                  const Divider(height: 32),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    child: Text(
                      '${chosen.firstName}\'s personal bests',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SwimmerBests(
                    key: ValueKey('bests-${chosen.id}-$_version'),
                    swimmer: chosen,
                    club: widget.club,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // Team bests: swimmers only. Team Records: parents too.
                        if (widget.club.role == 'swimmer')
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    TeamBestsScreen(club: widget.club),
                              ),
                            ),
                            icon: const Icon(Icons.leaderboard_outlined),
                            label: const Text('Team bests'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  TeamRecordsScreen(club: widget.club),
                            ),
                          ),
                          icon: const Icon(Icons.emoji_events_outlined),
                          label: const Text('Team Records'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 32),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      '${chosen.firstName}\'s next training',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SwimmerSchedule(
                    key: ValueKey('${chosen.id}-$_version'),
                    swimmerId: chosen.id,
                    nextOnly: true,
                  ),
                  const Divider(height: 32),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      '${chosen.firstName}\'s attendance',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SwimmerAttendance(
                    key: ValueKey('attendance-${chosen.id}-$_version'),
                    swimmerId: chosen.id,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The swimmer's current group and who is in charge of it, like
/// "Seniors" / "Coaches in charge: Coach Miguel and Coach Jhazee".
class _GroupCard extends StatefulWidget {
  const _GroupCard({super.key, required this.clubId, required this.groupId});
  final String clubId;
  final String? groupId;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  late final Future<String?> _name = _load();

  Future<String?> _load() async {
    final id = widget.groupId;
    if (id == null) return null;
    final row = await db
        .from('groups')
        .select('name')
        .eq('id', id)
        .maybeSingle();
    return row?['name'] as String?;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.groupId;
    if (id == null) {
      return const ListTile(
        leading: Icon(Icons.groups_outlined),
        title: Text('No group yet'),
      );
    }
    return FutureBuilder<String?>(
      future: _name,
      builder: (context, snapshot) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: GroupCoachesTile(
          groupId: id,
          groupName: snapshot.data ?? 'Your group',
        ),
      ),
    );
  }
}
