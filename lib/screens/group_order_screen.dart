import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import 'group_form.dart';
import 'groups_screen.dart' show ClubData;

/// "Group order and colours" (from the coach's side menu): drag the groups
/// from strongest to lowest, and tap one to change its colour. Each change
/// saves by itself. [onChanged] runs after one did.
class GroupOrderScreen extends StatefulWidget {
  const GroupOrderScreen({
    super.key,
    required this.club,
    required this.onChanged,
  });
  final Membership club;
  final VoidCallback onChanged;

  @override
  State<GroupOrderScreen> createState() => _GroupOrderScreenState();
}

class _GroupOrderScreenState extends State<GroupOrderScreen> {
  List<Group>? _groups; // strongest first
  Object? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await ClubData.load(widget.club.clubId);
      if (mounted) setState(() => _groups = data.activeGroups);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _saveLevels(List<Group> groups) async {
    final before = {for (final g in _groups!) g.id: g.level};
    final changed = [
      for (final g in groups)
        if (before[g.id] != g.level) g,
    ];
    if (changed.isEmpty) return;
    setState(() {
      _groups = groups;
      _saving = true;
    });
    await runAction(context, () async {
      for (final g in changed) {
        await db.from('groups').update({'level': g.level}).eq('id', g.id);
      }
    }, done: 'Order saved.');
    await _saved();
  }

  /// Reads the groups again, also after a save that only half worked.
  Future<void> _saved() async {
    widget.onChanged();
    await _load();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _edit(Group g) async {
    final form = await showGroupForm(context, group: g);
    if (form == null || !mounted) return;
    setState(() => _saving = true);
    await runAction(
      context,
      () => db.from('groups').update(form.toRow()).eq('id', g.id),
      done: 'Group saved.',
    );
    await _saved();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Group order and colours'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        maxWidth: 560,
        child: groups == null
            ? LoadState(error: _error, onRetry: _retry)
            : groups.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No groups yet. Make your first one in Training Groups.',
                ),
              )
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.only(bottom: 24),
                header: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Strongest group at the top. Drag the handle on the '
                    'right to change the order, or tap a group to change its '
                    'name or colour. Moving up, the relay squad maker and '
                    'every list of groups follow this order.',
                    style: quietText(context),
                  ),
                ),
                itemCount: groups.length,
                onReorderItem: (from, to) {
                  if (!_saving) _saveLevels(moveGroup(groups, from, to));
                },
                itemBuilder: (context, i) => _row(groups, i),
              ),
      ),
    );
  }

  Widget _row(List<Group> groups, int i) {
    final g = groups[i];
    final sharesAbove = i > 0 && groups[i - 1].level == g.level;
    return ListTile(
      key: ValueKey(g.id),
      leading: LevelBadge(level: g.level, colour: g.colour),
      title: Text(g.name),
      subtitle: sharesAbove
          ? Text('Same level as ${groups[i - 1].name}')
          : null,
      onTap: _saving ? null : () => _edit(g),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (i > 0)
            PopupMenuButton<bool>(
              tooltip: 'Level of ${g.name}',
              enabled: !_saving,
              onSelected: (share) =>
                  _saveLevels(shareLevel(groups, i, share: share)),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: !sharesAbove,
                  child: Text(
                    sharesAbove
                        ? 'Put below ${groups[i - 1].name}'
                        : 'Same level as ${groups[i - 1].name}',
                  ),
                ),
              ],
            ),
          ReorderableDragStartListener(
            index: i,
            enabled: !_saving,
            child: const Tooltip(
              message: 'Drag to change the order',
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.drag_handle),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
