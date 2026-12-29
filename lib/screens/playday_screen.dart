import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../playday.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/playday_race.dart';
import 'groups_screen.dart' show ClubData;

/// "Saturday playday race" in the coach's side menu: this week's race, which
/// groups run together, and which swimmers don't count because they train
/// with another club.
class PlaydayScreen extends StatefulWidget {
  const PlaydayScreen({super.key, required this.club});
  final Membership club;

  @override
  State<PlaydayScreen> createState() => _PlaydayScreenState();
}

typedef _PlaydayData = ({
  List<Playday> teams,
  ClubData club,
  Set<String> elsewhere,

  /// Whether the game is on. Null when its SQL update hasn't been run.
  bool? on,
});

class _PlaydayScreenState extends State<PlaydayScreen> {
  late Future<_PlaydayData> _data = _load();

  Future<_PlaydayData> _load() async {
    final id = widget.club.clubId;
    final (rows, club, elsewhere, on) = await (
      db.rpc('club_playday', params: {'p_club_id': id}).then((r) => r as List),
      ClubData.load(id),
      loadTrainingElsewhere(id),
      _isOn(id),
    ).wait;
    return (
      teams: [for (final r in rows) Playday.fromRow(r)],
      club: club,
      elsewhere: elsewhere ?? const <String>{},
      on: on,
    );
  }

  static Future<bool?> _isOn(String clubId) async {
    try {
      return await db.rpc('playday_is_on', params: {'p_club_id': clubId})
          as bool?;
    } catch (_) {
      return null;
    }
  }

  Future<void> _turn(bool on) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_playday_on',
        params: {'p_club_id': widget.club.clubId, 'p_on': on},
      ),
      done: on
          ? 'The game is on. Swimmers see the race.'
          : 'The game is off. Swimmers don\'t see the race.',
    );
    if (ok) _reload();
  }

  void _reload() => setState(() {
    _data = _load();
  });

  Future<void> _edit(_PlaydayData data, [Playday? team]) async {
    final taken = {
      for (final t in data.teams)
        if (t.teamId != team?.teamId) ...t.groupIds,
    };
    final form = await showDialog<_TeamForm>(
      context: context,
      builder: (_) => _TeamDialog(
        team: team,
        groups: [
          for (final g in data.club.activeGroups)
            if (!taken.contains(g.id)) g,
        ],
      ),
    );
    if (form == null || !mounted) return;
    final ok = await runAction(
      context,
      () => form.remove
          ? db.rpc('delete_playday_team', params: {'p_team_id': team!.teamId})
          : db.rpc(
              'save_playday_team',
              params: {
                'p_club_id': widget.club.clubId,
                'p_team_id': team?.teamId,
                'p_group_ids': form.groupIds,
                'p_goal': form.goal,
                'p_always_fun': form.alwaysFun,
              },
            ),
      done: form.remove ? 'Team removed.' : 'Team saved.',
    );
    if (ok) _reload();
  }

  Future<void> _pickSwimmers(_PlaydayData data) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            TrainingElsewhereScreen(data: data.club, marked: data.elsewhere),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.club.canManageGroups;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text('Saturday playday race'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: FutureBuilder<_PlaydayData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return LoadState(error: snapshot.error, onRetry: _reload);
            }
            final marked = [
              for (final s in data.club.swimmers)
                if (data.elsewhere.contains(s.id)) s,
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                if (data.on case final on?) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      title: Text(on ? 'The game is on' : 'The game is off'),
                      subtitle: Text(
                        [
                          on
                              ? 'Swimmers see the race on Home, and what '
                                    'Saturday will be on Schedule.'
                              : 'Swimmers see nothing about it. The teams '
                                    'and swimmers below are kept.',
                          if (!canEdit)
                            'The head coach, or coaches who can create '
                                'groups, can change this.',
                        ].join(' '),
                      ),
                      value: on,
                      onChanged: canEdit ? _turn : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (data.on != false &&
                    data.teams.any((t) => !t.alwaysFun)) ...[
                  PlaydayRaceCard(
                    race: [
                      for (final t in data.teams)
                        if (!t.alwaysFun) t,
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                TitledCard(
                  title: 'Teams',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 4),
                      const Text(
                        'Groups in one team add up their attendance from '
                        'Monday to Friday. At the goal or higher, their '
                        'Saturday is relay / playday. Swimmers see '
                        'the race at the top of Home. Parents don\'t.',
                      ),
                      for (final t in data.teams)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(t.names),
                          subtitle: Text(
                            t.alwaysFun
                                ? 'Always fun Saturday'
                                : data.on == false
                                ? 'Goal ${t.goal}%'
                                : 'Goal ${t.goal}%. ${t.message()}',
                          ),
                          trailing: canEdit
                              ? const Icon(Icons.edit_outlined)
                              : null,
                          onTap: canEdit ? () => _edit(data, t) : null,
                        ),
                      const SizedBox(height: 8),
                      if (canEdit)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(tapHeight, tapHeight),
                          ),
                          onPressed: () => _edit(data),
                          icon: const Icon(Icons.add),
                          label: const Text('Add a team'),
                        )
                      else
                        const Text(
                          'The head coach, or coaches who can create groups, '
                          'can change the teams.',
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TitledCard(
                  title: 'Trains with another club',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 4),
                      const Text(
                        'These swimmers stay in their group and keep their '
                        'own attendance, but aren\'t in the race, the '
                        'Attendance summary, the attendance report or the '
                        '"Who trained" totals. Only coaches see this.',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        marked.isEmpty
                            ? 'Nobody is marked.'
                            : [for (final s in marked) s.listName].join('\n'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(tapHeight, tapHeight),
                        ),
                        onPressed: () => _pickSwimmers(data),
                        icon: const Icon(Icons.checklist),
                        label: const Text('Choose swimmers'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

typedef _TeamForm = ({
  List<String> groupIds,
  int goal,
  bool alwaysFun,
  bool remove,
});

class _TeamDialog extends StatefulWidget {
  const _TeamDialog({this.team, required this.groups});
  final Playday? team;

  /// The groups that aren't in another team.
  final List<Group> groups;

  @override
  State<_TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<_TeamDialog> {
  late final Set<String> _groups = {...?widget.team?.groupIds};
  late bool _fun = widget.team?.alwaysFun ?? false;
  late final _goal = TextEditingController(text: '${widget.team?.goal ?? 60}');
  String? _error;

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  void _save() {
    final goal = int.tryParse(_goal.text.trim());
    if (_groups.isEmpty) {
      setState(() => _error = 'Tick at least one group.');
      return;
    }
    if (goal == null || goal < 1 || goal > 100) {
      setState(() => _error = 'The goal must be from 1 to 100.');
      return;
    }
    Navigator.pop(context, (
      groupIds: _groups.toList(),
      goal: goal,
      alwaysFun: _fun,
      remove: false,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.team == null ? 'Add a team' : 'Change team'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.groups.isEmpty
                ? 'Every group is already in a team.'
                : 'Tick the groups that run together.',
          ),
          for (final g in widget.groups)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(g.name),
              value: _groups.contains(g.id),
              onChanged: (v) => setState(
                () => v == true ? _groups.add(g.id) : _groups.remove(g.id),
              ),
            ),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Always fun Saturday'),
            subtitle: const Text('No goal to reach'),
            value: _fun,
            onChanged: (v) => setState(() => _fun = v),
          ),
          if (!_fun)
            TextField(
              controller: _goal,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Goal (finish line)',
                suffixText: '%',
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      if (widget.team != null)
        TextButton(
          onPressed: () => Navigator.pop(context, (
            groupIds: const <String>[],
            goal: 60,
            alwaysFun: false,
            remove: true,
          )),
          child: const Text('Remove team'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

/// Every swimmer with a tick for "trains with another club". A tick is saved
/// right away.
class TrainingElsewhereScreen extends StatefulWidget {
  const TrainingElsewhereScreen({
    super.key,
    required this.data,
    required this.marked,
  });
  final ClubData data;
  final Set<String> marked;

  @override
  State<TrainingElsewhereScreen> createState() =>
      _TrainingElsewhereScreenState();
}

class _TrainingElsewhereScreenState extends State<TrainingElsewhereScreen> {
  late final Set<String> _marked = {...widget.marked};
  String _search = '';

  Future<void> _set(Swimmer s, bool on) async {
    if (await setTrainsElsewhere(context, s, on) && mounted) {
      setState(() => on ? _marked.add(s.id) : _marked.remove(s.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final s in widget.data.swimmers)
        if (nameMatchesSearch(_search, s.firstName, s.lastName, s.nickname)) s,
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text('Trains with another club'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search swimmers',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final s = shown[i];
                  return CheckboxListTile(
                    title: Text(s.listName),
                    subtitle: Text(
                      widget.data.groupById(s.currentGroupId)?.name ??
                          'No group yet',
                    ),
                    value: _marked.contains(s.id),
                    onChanged: (v) => _set(s, v == true),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
