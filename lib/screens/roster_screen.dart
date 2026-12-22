import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../export/export.dart';
import '../logic.dart';
import '../models.dart';
import '../roster.dart';
import '../widgets/common.dart';
import 'swimmer_screen.dart';

/// "View current roster" (from the coach's side menu): every swimmer in
/// the club right now, by training group, with a search box. Tap a
/// swimmer to open their page. Save as PDF prints the whole roster.
/// Swimmers who left are in a "Left the club" section at the bottom, each
/// with a Return button that puts them back in a group.
class RosterScreen extends StatefulWidget {
  const RosterScreen({super.key, required this.club});
  final Membership club;

  @override
  State<RosterScreen> createState() => _RosterScreenState();
}

typedef _RosterData = ({
  List<RosterGroup> roster,
  List<Swimmer> left,
  List<Group> groups,
});

class _RosterScreenState extends State<RosterScreen> {
  late Future<_RosterData> _data = _load();
  String _search = '';

  Future<_RosterData> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      db.from('groups').select().eq('club_id', clubId),
      selectAllRows(
        () => db
            .from('swimmers')
            .select('$swimmerColumns, status, left_on')
            .eq('club_id', clubId)
            .order('id'),
      ),
    ]);
    final groups = [for (final r in results[0]) Group.fromRow(r)];
    final swimmers = [for (final r in results[1]) Swimmer.fromRow(r)];
    return (
      roster: buildRoster(groups, swimmers),
      left: leftSwimmers(swimmers),
      groups: groups,
    );
  }

  /// Puts a swimmer who left back in the club, in the group picked.
  Future<void> _return(Swimmer s, List<Group> groups) async {
    final choices = sortGroups(groups);
    String? groupId = choices.isEmpty ? null : choices.first.id;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text('${s.firstName} is back?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${s.fullName} will be back on the roster with all their '
                'old attendance and times. If they have their own login, '
                'they can see the club again. Parents need to link again '
                '(QR code or invite link).',
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: groupId,
                decoration: const InputDecoration(labelText: 'Group'),
                items: [
                  for (final g in choices)
                    DropdownMenuItem<String?>(value: g.id, child: Text(g.name)),
                  const DropdownMenuItem<String?>(child: Text('No group')),
                ],
                onChanged: (v) => setDialog(() => groupId = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Return to club'),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'return_swimmer',
        params: {'p_swimmer_id': s.id, 'p_group_id': groupId},
      ),
      done: '${s.fullName} is back in the club.',
    );
    if (ok && mounted) setState(() => _data = _load());
  }

  Future<void> _save(List<RosterGroup> roster) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await printHtml(rosterHtml(widget.club.clubName, roster));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save the roster. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Current roster'),
        actions: const [TopBarEnd()],
      ),
      body: FutureBuilder<_RosterData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _data = _load()),
            );
          }
          final roster = data.roster;
          final text = Theme.of(context).textTheme;
          final total = roster.fold(0, (n, g) => n + g.$2.length);
          final q = _search.trim().toLowerCase();
          bool matches(Swimmer s) =>
              q.isEmpty ||
              s.fullName.toLowerCase().contains(q) ||
              s.listName.toLowerCase().contains(q);
          final shown = [
            for (final (g, list) in roster)
              if (list.where(matches).isNotEmpty)
                (g, list.where(matches).toList()),
          ];
          final left = data.left.where(matches).toList();
          return PageWidth(
            child: RefreshIndicator(
              onRefresh: () async => setState(() => _data = _load()),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '$total ${total == 1 ? 'swimmer' : 'swimmers'}  ·  '
                          '${roster.where((g) => g.$1 != null).length} groups',
                          style: text.titleMedium,
                        ),
                        OutlinedButton.icon(
                          onPressed: total == 0 ? null : () => _save(roster),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('Save as PDF'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by name',
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  if (total == 0)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No swimmers in the club yet.'),
                    )
                  else if (shown.isEmpty && left.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No swimmer with that name.'),
                    ),
                  for (final (g, list) in shown) ...[
                    ListTile(
                      leading: g == null
                          ? const Icon(Icons.person_outline)
                          : LevelBadge(level: g.level, colour: g.colour),
                      title: Text(
                        '${rosterGroupName(g)} (${list.length})',
                        style: text.titleMedium,
                      ),
                    ),
                    for (final s in list)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.only(
                          left: 72,
                          right: 16,
                        ),
                        title: Text(s.listName),
                        subtitle: Text(rosterDetails(s)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SwimmerScreen(
                              club: widget.club,
                              swimmerId: s.id,
                            ),
                          ),
                        ),
                      ),
                    const Divider(),
                  ],
                  if (left.isNotEmpty)
                    ExpansionTile(
                      leading: const Icon(Icons.logout),
                      title: Text(
                        'Left the club (${left.length})',
                        style: text.titleMedium,
                      ),
                      // Open while searching, so a match is easy to see.
                      key: ValueKey(q.isNotEmpty),
                      initiallyExpanded: q.isNotEmpty,
                      children: [
                        for (final s in left)
                          ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(
                              left: 72,
                              right: 16,
                            ),
                            title: Text(s.listName),
                            subtitle: Text(leftDetails(s)),
                            trailing: OutlinedButton.icon(
                              onPressed: () => _return(s, data.groups),
                              icon: const Icon(Icons.undo),
                              label: const Text('Return'),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
