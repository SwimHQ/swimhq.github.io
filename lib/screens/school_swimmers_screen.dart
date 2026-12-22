import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../models.dart';
import '../widgets/common.dart';

/// One active swimmer in one club of the school.
class SchoolSwimmer {
  SchoolSwimmer({
    required this.id,
    required this.clubId,
    required this.firstName,
    required this.lastName,
    this.groupName,
  });
  final String id;
  final String clubId;
  final String firstName;
  final String lastName;
  final String? groupName;

  String get listName => listNameOf(firstName, lastName);
  String get fullName => '$firstName $lastName'.trim();
}

/// Swimmers whose name contains [query] (any case), A to Z by last name.
List<SchoolSwimmer> filterSchoolSwimmers(
  List<SchoolSwimmer> swimmers,
  String query,
) {
  final q = query.trim().toLowerCase();
  final out = [
    for (final s in swimmers)
      if (q.isEmpty || s.fullName.toLowerCase().contains(q)) s,
  ];
  out.sort(
    (a, b) => a.listName.toLowerCase().compareTo(b.listName.toLowerCase()),
  );
  return out;
}

/// School admins move a swimmer from one club of the school to another.
/// The swimmer's best times come along; the old club keeps its history.
class SchoolSwimmersScreen extends StatefulWidget {
  const SchoolSwimmersScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
  });
  final String schoolId;
  final String schoolName;

  @override
  State<SchoolSwimmersScreen> createState() => _SchoolSwimmersScreenState();
}

class _Data {
  _Data(this.clubs, this.groups, this.swimmers);
  final List<Map<String, dynamic>> clubs;
  final List<Map<String, dynamic>> groups;
  final List<SchoolSwimmer> swimmers;
}

class _SchoolSwimmersScreenState extends State<SchoolSwimmersScreen> {
  late Future<_Data> _data = _load();
  String _query = '';

  Future<_Data> _load() async {
    final clubs = List<Map<String, dynamic>>.from(
      await db
          .from('clubs')
          .select('id, name')
          .eq('school_id', widget.schoolId)
          .order('name'),
    );
    final ids = [for (final c in clubs) c['id'] as String];
    if (ids.isEmpty) return _Data(clubs, [], []);
    final results = await Future.wait([
      db
          .from('groups')
          .select('id, club_id, name')
          .inFilter('club_id', ids)
          .isFilter('archived_at', null)
          .order('name'),
      // Page by page: a school can have more than 1000 swimmers.
      selectAllRows(
        () => db
            .from('swimmers')
            .select('id, club_id, first_name, last_name, current_group_id')
            .inFilter('club_id', ids)
            .eq('status', 'active')
            .order('id'),
      ),
    ]);
    final groups = List<Map<String, dynamic>>.from(results[0]);
    final groupName = {for (final g in groups) g['id']: g['name'] as String?};
    return _Data(clubs, groups, [
      for (final s in results[1])
        SchoolSwimmer(
          id: s['id'] as String,
          clubId: s['club_id'] as String,
          firstName: s['first_name'] as String? ?? '',
          lastName: s['last_name'] as String? ?? '',
          groupName: groupName[s['current_group_id']],
        ),
    ]);
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _move(_Data data, SchoolSwimmer s) async {
    final fromName =
        data.clubs.firstWhere((c) => c['id'] == s.clubId)['name'] as String?;
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _MoveDialog(
        swimmer: s,
        clubs: [
          for (final c in data.clubs)
            if (c['id'] != s.clubId) c,
        ],
        groups: data.groups,
      ),
    );
    if (picked == null || !mounted) return;
    final (clubId, groupId) = picked;
    final toName =
        data.clubs.firstWhere((c) => c['id'] == clubId)['name'] as String?;
    final ok = await runAction(
      context,
      () => db.rpc(
        'move_swimmer_to_club',
        params: {
          'p_swimmer_id': s.id,
          'p_to_club_id': clubId,
          'p_to_group_id': groupId,
        },
      ),
      done: '${s.fullName} moved from $fromName to $toName.',
    );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text('${widget.schoolName}: swimmers'),
      ),
      body: FutureBuilder<_Data>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          if (data.clubs.length < 2) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Moving swimmers needs at least two clubs.'),
            );
          }
          final shown = filterSchoolSwimmers(data.swimmers, _query);
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  'Move a swimmer to another club of the school. Their best '
                  'times come with them. The old club keeps its attendance '
                  'and its Hall of Fame times.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Find a swimmer',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              for (final club in data.clubs) ...[
                if (shown.any((s) => s.clubId == club['id']))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      club['name'] as String? ?? '',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                for (final s in shown)
                  if (s.clubId == club['id'])
                    ListTile(
                      title: Text(s.listName),
                      subtitle: s.groupName == null ? null : Text(s.groupName!),
                      trailing: TextButton(
                        onPressed: () => _move(data, s),
                        child: const Text('Move'),
                      ),
                    ),
              ],
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No swimmers found.'),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Pick the club and group to move to. Returns (clubId, groupId).
class _MoveDialog extends StatefulWidget {
  const _MoveDialog({
    required this.swimmer,
    required this.clubs,
    required this.groups,
  });
  final SchoolSwimmer swimmer;
  final List<Map<String, dynamic>> clubs;
  final List<Map<String, dynamic>> groups;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  String? _club;
  String? _group;

  @override
  Widget build(BuildContext context) {
    final groups = [
      for (final g in widget.groups)
        if (g['club_id'] == _club) g,
    ];
    return AlertDialog(
      title: Text('Move ${widget.swimmer.fullName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _club,
            decoration: const InputDecoration(labelText: 'To club'),
            items: [
              for (final c in widget.clubs)
                DropdownMenuItem(
                  value: c['id'] as String,
                  child: Text(c['name'] as String? ?? ''),
                ),
            ],
            onChanged: (v) => setState(() {
              _club = v;
              _group = null;
            }),
          ),
          const SizedBox(height: 12),
          if (_club != null && groups.isEmpty)
            const Text('This club has no groups yet. Add one first.')
          else
            DropdownButtonFormField<String>(
              key: ValueKey(_club),
              initialValue: _group,
              decoration: const InputDecoration(labelText: 'Group'),
              items: [
                for (final g in groups)
                  DropdownMenuItem(
                    value: g['id'] as String,
                    child: Text(g['name'] as String? ?? ''),
                  ),
              ],
              onChanged: (v) => setState(() => _group = v),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _club == null || _group == null
              ? null
              : () => Navigator.pop(context, (_club!, _group!)),
          child: const Text('Move'),
        ),
      ],
    );
  }
}
