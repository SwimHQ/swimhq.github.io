import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../widgets/common.dart';
import 'invite_dialog.dart';

/// One coach in one club of the school.
class SchoolCoach {
  SchoolCoach({
    required this.memberId,
    required this.userId,
    required this.clubId,
    required this.isHead,
    required this.name,
    required this.email,
    this.shownAsSecretary = false,
  });
  final String memberId;
  final String userId;
  final String clubId;
  final bool isHead;
  final String name;
  final String email;

  /// The head coach set their role to Secretary (label only).
  final bool shownAsSecretary;

  /// "Head coach", "Assistant coach" or "Secretary".
  String get roleLabel => isHead
      ? 'Head coach'
      : shownAsSecretary
      ? 'Secretary'
      : 'Assistant coach';
}

/// Head coach first, then A to Z.
List<SchoolCoach> sortCoaches(List<SchoolCoach> coaches) => [...coaches]
  ..sort(
    (a, b) => a.isHead != b.isHead
        ? (a.isHead ? -1 : 1)
        : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );

/// Every coach in every club of the school. School admins can invite
/// coaches, make someone head coach, or remove a coach.
class SchoolCoachesScreen extends StatefulWidget {
  const SchoolCoachesScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
  });
  final String schoolId;
  final String schoolName;

  @override
  State<SchoolCoachesScreen> createState() => _SchoolCoachesScreenState();
}

class _Roster {
  _Roster(this.clubs, this.coaches);
  final List<Map<String, dynamic>> clubs;
  final List<SchoolCoach> coaches;
}

class _SchoolCoachesScreenState extends State<SchoolCoachesScreen> {
  late Future<_Roster> _roster = _load();

  Future<_Roster> _load() async {
    final clubs = List<Map<String, dynamic>>.from(
      await db
          .from('clubs')
          .select('id, name')
          .eq('school_id', widget.schoolId)
          .order('name'),
    );
    final ids = [for (final c in clubs) c['id'] as String];
    if (ids.isEmpty) return _Roster(clubs, []);
    final members = await db
        .from('club_members')
        .select('id, club_id, user_id, role')
        .inFilter('club_id', ids)
        .inFilter('role', ['head_coach', 'assistant_coach']);
    // Who is shown as Secretary. Read on its own, so the list still opens
    // before the staff titles SQL update is run.
    var secretaries = <String>{};
    try {
      final rows = await db
          .from('club_members')
          .select('id')
          .inFilter('club_id', ids)
          .eq('shows_as_coach', false);
      secretaries = {for (final r in rows) r['id'] as String};
    } catch (_) {}
    final userIds = {for (final m in members) m['user_id'] as String}.toList();
    final people = userIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await db
              .from('profiles')
              .select('id, full_name, email')
              .inFilter('id', userIds);
    final byId = {for (final p in people) p['id']: p};
    return _Roster(clubs, [
      for (final m in members)
        SchoolCoach(
          memberId: m['id'] as String,
          userId: m['user_id'] as String,
          clubId: m['club_id'] as String,
          isHead: m['role'] == 'head_coach',
          name:
              (byId[m['user_id']]?['full_name'] as String?)
                      ?.trim()
                      .isNotEmpty ==
                  true
              ? byId[m['user_id']]!['full_name'] as String
              : (byId[m['user_id']]?['email'] as String? ?? 'Coach'),
          email: byId[m['user_id']]?['email'] as String? ?? '',
          shownAsSecretary: secretaries.contains(m['id']),
        ),
    ]);
  }

  void _reload() => setState(() => _roster = _load());

  Future<void> _invite(Map<String, dynamic> club) async {
    if (await createAndShowInvite(
      context,
      clubId: club['id'] as String,
      role: 'assistant_coach',
      forWhom: 'a coach for ${club['name']}',
    )) {
      _reload();
    }
  }

  Future<void> _makeHead(SchoolCoach c, String clubName) async {
    final yes = await confirm(
      context,
      title: 'Make ${c.name} head coach of $clubName?',
      message:
          'The current head coach (if any) becomes an assistant coach. '
          'You can change it again later.',
      yes: 'Make head coach',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'transfer_head_coach',
        params: {'p_club_id': c.clubId, 'p_new_head_user_id': c.userId},
      ),
      done: '${c.name} is now head coach of $clubName.',
    );
    if (ok) _reload();
  }

  Future<void> _remove(SchoolCoach c, String clubName) async {
    final yes = await confirm(
      context,
      title: 'Remove ${c.name} from $clubName?',
      message: 'They stop being a coach in this club.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.from('club_members').delete().eq('id', c.memberId),
      done: '${c.name} removed.',
    );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text('${widget.schoolName}: coaches'),
      ),
      body: FutureBuilder<_Roster>(
        future: _roster,
        builder: (context, snapshot) {
          final roster = snapshot.data;
          if (roster == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          if (roster.clubs.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No clubs in this school yet.'),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'A coach can be in only one club of the school. To give '
                    'a new club its head coach: invite a coach, then tap '
                    '"Make head coach" once they have joined.',
                  ),
                ),
                for (final club in roster.clubs) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            club['name'] as String? ?? '',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => _invite(club),
                          icon: const Icon(Icons.person_add),
                          label: const Text('Invite a coach'),
                        ),
                      ],
                    ),
                  ),
                  ..._clubCoaches(roster, club),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _clubCoaches(_Roster roster, Map<String, dynamic> club) {
    final clubName = club['name'] as String? ?? '';
    final coaches = sortCoaches([
      for (final c in roster.coaches)
        if (c.clubId == club['id']) c,
    ]);
    if (coaches.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('No coaches yet.'),
        ),
      ];
    }
    final hasHead = coaches.any((c) => c.isHead);
    return [
      for (final c in coaches)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ListTile(
            leading: Icon(c.isHead ? Icons.star : Icons.sports),
            title: Text(c.name),
            subtitle: Text(
              [c.roleLabel, c.email].where((t) => t.isNotEmpty).join('\n'),
            ),
            trailing: c.isHead
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'More for this coach',
                    onSelected: (v) => v == 'head'
                        ? _makeHead(c, clubName)
                        : _remove(c, clubName),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'head',
                        child: Text(
                          hasHead
                              ? 'Make head coach instead'
                              : 'Make head coach',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove from this club'),
                      ),
                    ],
                  ),
          ),
        ),
      if (!hasHead)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text('This club has no head coach yet.'),
        ),
    ];
  }
}
