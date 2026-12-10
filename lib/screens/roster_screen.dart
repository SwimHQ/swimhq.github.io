import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../export/export.dart';
import '../models.dart';
import '../roster.dart';
import '../widgets/common.dart';
import 'swimmer_screen.dart';

/// "View current roster" (from the coach's side menu): every swimmer in
/// the club right now, by training group, with a search box. Tap a
/// swimmer to open their page. Save as PDF prints the whole roster.
class RosterScreen extends StatefulWidget {
  const RosterScreen({super.key, required this.club});
  final Membership club;

  @override
  State<RosterScreen> createState() => _RosterScreenState();
}

class _RosterScreenState extends State<RosterScreen> {
  late Future<List<RosterGroup>> _data = _load();
  String _search = '';

  Future<List<RosterGroup>> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      db.from('groups').select().eq('club_id', clubId),
      selectAllRows(
        () => db
            .from('swimmers')
            .select(swimmerColumns)
            .eq('club_id', clubId)
            .eq('status', 'active')
            .order('id'),
      ),
    ]);
    return buildRoster(
      [for (final r in results[0]) Group.fromRow(r)],
      [for (final r in results[1]) Swimmer.fromRow(r)],
    );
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
        actions: const [ClubLogoBadge()],
      ),
      body: FutureBuilder<List<RosterGroup>>(
        future: _data,
        builder: (context, snapshot) {
          final roster = snapshot.data;
          if (roster == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _data = _load()),
            );
          }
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
                  else if (shown.isEmpty)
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
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
