import 'package:material_ui/material_ui.dart';

import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import 'groups_screen.dart' show ClubData;

/// "Inactive swimmers" in the coach's side menu: who is inactive now, and
/// the rule that does it automatically after so many missed training days.
class InactiveScreen extends StatefulWidget {
  const InactiveScreen({super.key, required this.club});
  final Membership club;

  @override
  State<InactiveScreen> createState() => _InactiveScreenState();
}

typedef _InactiveData = ({
  ClubData club,

  /// Null when the SQL update hasn't been run.
  ClubBreaks? breaks,
  bool canSet,

  /// Missed training days before someone becomes inactive. Null = off.
  int? days,
});

class _InactiveScreenState extends State<InactiveScreen> {
  late Future<_InactiveData> _data = _load();

  static const _defaultDays = 10;
  static const _choices = [5, 7, 10, 14, 20, 30];

  Future<_InactiveData> _load() async {
    final id = widget.club.clubId;
    final (club, breaks, canSet) = await (
      ClubData.load(id),
      loadBreaks(id),
      loadCanSetInactive(id),
    ).wait;
    final rule = breaks == null
        ? const <Map<String, dynamic>>[]
        : await db.from('inactive_rules').select('days').eq('club_id', id);
    return (
      club: club,
      breaks: breaks,
      canSet: canSet,
      days: rule.isEmpty ? null : rule.first['days'] as int,
    );
  }

  void _reload() => setState(() {
    _data = _load();
  });

  /// Turns the rule on, off (null) or to another number of days. Shows who
  /// becomes inactive right away first.
  Future<void> _setRule(_InactiveData data, int? days) async {
    if (days != null) {
      final names = <String>[];
      final ok = await runAction(context, () async {
        final rows = await db.rpc(
          'inactive_rule_preview',
          params: {'p_club_id': widget.club.clubId, 'p_days': days},
        ) as List;
        final ids = {for (final r in rows) r['swimmer_id']};
        names.addAll([
          for (final s in data.club.swimmers)
            if (ids.contains(s.id)) s.listName,
        ]);
      });
      if (!ok || !mounted) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Inactive after $days missed training days?'),
          content: SingleChildScrollView(
            child: Text(
              names.isEmpty
                  ? 'Nobody has missed that many in a row right now. It is '
                        'checked every night.'
                  : '${names.length == 1 ? 'This swimmer becomes' : 'These ${names.length} swimmers become'} '
                        'inactive now, and their dues are paused from next month. After '
                        'that it is checked every night.\n\n'
                        '${names.join('\n')}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn on'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_inactive_rule',
        params: {'p_club_id': widget.club.clubId, 'p_days': days},
      ),
      done: days == null
          ? 'Turned off. Those who are inactive stay so until they come.'
          : 'Swimmers become inactive after $days missed training days.',
    );
    if (ok && mounted) _reload();
  }

  Future<void> _pick(_InactiveData data) async {
    final inactive = data.breaks!.inactiveIds;
    final came = await loadCameThisMonth(widget.club.clubId);
    if (!mounted) return;
    final picked = await Navigator.of(context).push<List<Swimmer>>(
      MaterialPageRoute(
        builder: (_) => _PickSwimmers(
          came: came,
          club: data.club,
          swimmers: [
            for (final s in data.club.swimmers)
              if (!inactive.contains(s.id)) s,
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await setSwimmersActive(context, picked, false);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: const Text('Inactive swimmers'),
      actions: const [TopBarEnd()],
    ),
    body: PageWidth(
      child: FutureBuilder<_InactiveData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          if (data.breaks == null) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'This needs its database update first '
                '(the file ending in inactive_swimmers.sql).',
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _ruleCard(data),
              const SizedBox(height: 12),
              _listCard(data),
            ],
          );
        },
      ),
    ),
  );

  Widget _ruleCard(_InactiveData data) {
    final days = data.days;
    return TitledCard(
      title: 'Automatic',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Inactive after ${days ?? _defaultDays} missed training days '
              'in a row',
            ),
            subtitle: const Text(
              'Days with no training, or when attendance wasn\'t taken, '
              'don\'t count. Excused days are skipped.',
            ),
            value: days != null,
            onChanged: data.canSet
                ? (on) => _setRule(data, on ? _defaultDays : null)
                : null,
          ),
          if (days != null && data.canSet)
            Row(
              children: [
                const Expanded(child: Text('Number of days')),
                DropdownButton<int>(
                  value: days,
                  items: [
                    for (final n in {..._choices, days}.toList()..sort())
                      DropdownMenuItem(value: n, child: Text('$n')),
                  ],
                  onChanged: (n) {
                    if (n != null && n != days) _setRule(data, n);
                  },
                ),
              ],
            ),
          const SizedBox(height: 8),
          const Text(
            'Inactive swimmers stay in their group, but are not in the '
            'attendance totals and their monthly dues are paused from the '
            'next month. As soon as they are marked '
            'at a training or a meet, they are active again and that month '
            'is charged. A swimmer who came at least once in a month can\'t '
            'be inactive until the next month.',
          ),
          if (!data.canSet) ...[
            const SizedBox(height: 8),
            const Text('Only the head coach or a secretary can change this.'),
          ],
        ],
      ),
    );
  }

  Widget _listCard(_InactiveData data) {
    final inactive = [
      for (final s in data.club.swimmers)
        if (data.breaks!.now(s.id) case final b?) (s, b),
    ];
    return TitledCard(
      title: 'Inactive now (${inactive.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inactive.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Everyone is active.'),
            ),
          for (final (s, b) in inactive)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.listName),
              subtitle: Text(
                [
                  data.club.groupById(s.currentGroupId)?.name ?? 'No group yet',
                  'since ${formatDate(b.inactiveOn)}',
                  b.automatic ? 'automatic' : 'marked by hand',
                ].join(', '),
              ),
              trailing: data.canSet
                  ? TextButton(
                      onPressed: () async {
                        if (await setSwimmersActive(context, [s], true) &&
                            mounted) {
                          _reload();
                        }
                      },
                      child: const Text('Make active'),
                    )
                  : null,
            ),
          if (data.canSet) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(tapHeight, tapHeight),
              ),
              onPressed: () => _pick(data),
              icon: const Icon(Icons.person_off_outlined),
              label: const Text('Mark swimmers inactive'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tick the active swimmers to mark inactive.
class _PickSwimmers extends StatefulWidget {
  const _PickSwimmers({
    required this.club,
    required this.swimmers,
    required this.came,
  });
  final ClubData club;
  final List<Swimmer> swimmers;

  /// Those who came this month, who can't be ticked.
  final Set<String> came;

  @override
  State<_PickSwimmers> createState() => _PickSwimmersState();
}

class _PickSwimmersState extends State<_PickSwimmers> {
  String _search = '';
  final Set<String> _picked = {};

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final s in widget.swimmers)
        if (nameMatchesSearch(_search, s.firstName, s.lastName, s.nickname)) s,
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text('Mark swimmers inactive'),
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
                itemBuilder: (context, i) => CheckboxListTile(
                  title: Text(shown[i].listName),
                  subtitle: Text(
                    [
                      widget.club.groupById(shown[i].currentGroupId)?.name ??
                          'No group yet',
                      if (widget.came.contains(shown[i].id)) 'came this month',
                    ].join(', '),
                  ),
                  enabled: !widget.came.contains(shown[i].id),
                  value: _picked.contains(shown[i].id),
                  onChanged: (on) => setState(
                    () => on == true
                        ? _picked.add(shown[i].id)
                        : _picked.remove(shown[i].id),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(tapHeight),
                  ),
                  onPressed: _picked.isEmpty
                      ? null
                      : () => Navigator.pop(context, [
                          for (final s in widget.swimmers)
                            if (_picked.contains(s.id)) s,
                        ]),
                  child: Text(
                    _picked.isEmpty
                        ? 'Mark inactive'
                        : 'Mark ${_picked.length} inactive',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
