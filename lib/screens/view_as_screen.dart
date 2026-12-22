import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'family_screen.dart';

/// A parent in the "View as" list: their name and their children in the
/// club.
class PreviewParent {
  PreviewParent({required this.name, required this.children});
  final String name;
  final List<Swimmer> children;
}

/// Groups parent links into parents, each with their children sorted A
/// to Z. Links to swimmers that aren't in [swimmers] are left out.
/// Parents are sorted by name.
List<PreviewParent> groupParents({
  required List<Map<String, dynamic>> links,
  required Map<String, String> parentNames,
  required List<Swimmer> swimmers,
}) {
  final byId = {for (final s in swimmers) s.id: s};
  final children = <String, List<Swimmer>>{};
  for (final l in links) {
    final s = byId[l['swimmer_id']];
    final parent = l['parent_user_id'] as String?;
    if (s == null || parent == null) continue;
    final list = children.putIfAbsent(parent, () => []);
    if (!list.any((c) => c.id == s.id)) list.add(s);
  }
  final parents = [
    for (final e in children.entries)
      PreviewParent(
        name: (parentNames[e.key] ?? '').trim().isEmpty
            ? 'Parent of ${e.value.first.fullName}'
            : parentNames[e.key]!.trim(),
        children: e.value..sort(compareSwimmers),
      ),
  ];
  parents.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return parents;
}

/// For the app owner only: pick a swimmer or a parent in [clubId] and see
/// the club exactly as they would, read-only. Nothing is signed in as
/// them: the app owner's own login reads the same data it already can.
class ViewAsScreen extends StatefulWidget {
  const ViewAsScreen({
    super.key,
    required this.clubId,
    required this.clubName,
    required this.clubStatus,
  });
  final String clubId;
  final String clubName;
  final String clubStatus;

  @override
  State<ViewAsScreen> createState() => _ViewAsScreenState();
}

class _ViewAsData {
  _ViewAsData(this.swimmers, this.parents);
  final List<Swimmer> swimmers;
  final List<PreviewParent> parents;
}

class _ViewAsScreenState extends State<ViewAsScreen> {
  late Future<_ViewAsData> _data = _load();
  String _filter = '';

  Future<_ViewAsData> _load() async {
    final swimmerRows = await selectAllRows(
      () => db
          .from('swimmers')
          .select('$swimmerColumns, status')
          .eq('club_id', widget.clubId)
          .order('id'),
    );
    final swimmers = [for (final r in swimmerRows) Swimmer.fromRow(r)]
      ..sort(compareSwimmers);
    final links = await selectAllRows(
      () => db
          .from('parent_links')
          .select('swimmer_id, parent_user_id')
          .eq('club_id', widget.clubId)
          .order('id'),
    );
    final parentIds = {
      for (final l in links)
        if (l['parent_user_id'] != null) l['parent_user_id'] as String,
    }.toList();
    final names = <String, String>{};
    if (parentIds.isNotEmpty) {
      final rows = await db
          .from('profiles')
          .select('id, full_name')
          .inFilter('id', parentIds);
      for (final r in rows) {
        names[r['id'] as String] = (r['full_name'] as String?) ?? '';
      }
    }
    return _ViewAsData(
      swimmers,
      groupParents(links: links, parentNames: names, swimmers: swimmers),
    );
  }

  Membership _as(String role) => Membership(
    clubId: widget.clubId,
    clubName: widget.clubName,
    clubStatus: widget.clubStatus,
    role: role,
    canCreateGroups: false,
    canMoveSwimmers: false,
  );

  void _open(String role, List<Swimmer> swimmers, String name) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FamilyScreen(
          club: _as(role),
          previewSwimmers: swimmers,
          previewName: name,
        ),
      ),
    );
  }

  bool _matches(String text) =>
      _filter.isEmpty || text.toLowerCase().contains(_filter.toLowerCase());

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('View ${widget.clubName} as…'),
          actions: const [TopBarEnd()],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'A swimmer'),
              Tab(text: 'A parent'),
            ],
          ),
        ),
        body: FutureBuilder<_ViewAsData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() => _data = _load()),
              );
            }
            final search = Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Find by name',
                ),
                onChanged: (v) => setState(() => _filter = v.trim()),
              ),
            );
            const note = Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Opens their screens read-only. You stay signed in as '
                'yourself and nothing can be changed.',
              ),
            );
            final swimmers = [
              for (final s in data.swimmers)
                if (_matches(s.fullName)) s,
            ];
            final parents = [
              for (final p in data.parents)
                if (_matches(p.name) ||
                    p.children.any((c) => _matches(c.fullName)))
                  p,
            ];
            return TabBarView(
              children: [
                ListView(
                  children: [
                    note,
                    search,
                    if (swimmers.isEmpty)
                      const ListTile(title: Text('No swimmers found.')),
                    for (final s in swimmers)
                      ListTile(
                        leading: const Icon(Icons.pool),
                        title: Text(s.listName),
                        subtitle: Text(
                          [
                            if (!s.active) 'Left the club',
                            s.hasLogin ? 'Has a login' : 'No login yet',
                          ].join('  ·  '),
                        ),
                        trailing: const Icon(Icons.visibility_outlined),
                        onTap: () => _open('swimmer', [s], s.fullName),
                      ),
                  ],
                ),
                ListView(
                  children: [
                    note,
                    search,
                    if (parents.isEmpty)
                      const ListTile(title: Text('No linked parents found.')),
                    for (final p in parents)
                      ListTile(
                        leading: const Icon(Icons.family_restroom),
                        title: Text(p.name),
                        subtitle: Text(
                          'Parent of '
                          '${p.children.map((c) => c.fullName).join(', ')}',
                        ),
                        trailing: const Icon(Icons.visibility_outlined),
                        onTap: () =>
                            _open('parent', p.children, '${p.name} (parent)'),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
