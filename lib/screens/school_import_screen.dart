import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../hytek.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'import_results_screen.dart';

/// How much of one club is in a results file.
class SchoolClubInFile {
  SchoolClubInFile(this.club, this.swimmersFound, this.teamListed);
  final Membership club;

  /// How many people in the file are this club's swimmers (by name).
  final int swimmersFound;

  /// True when one of the club's team names is in the file.
  final bool teamListed;

  bool get inFile => swimmersFound > 0 || teamListed;
}

/// Works out, for each club, whether it is in [meet]: its team name
/// (or full name) is listed, or its swimmers are found by name.
SchoolClubInFile clubInFile({
  required Membership club,
  required HytekMeet meet,
  required List<String> teamNames,
  required List<NamedSwimmer> swimmers,
  required Map<String, String> aliases,
}) {
  final names = [
    ...teamNames,
    if (club.clubName.trim().isNotEmpty) club.clubName,
  ];
  final listed = meet.teams.any((t) => isOurTeam(t.key, names));
  final found = <String>{};
  for (final s in meet.swims) {
    if (matchSwimmer(s, swimmers, aliases) != null) found.add(s.nameKey);
  }
  return SchoolClubInFile(club, found.length, listed);
}

/// A school admin uploads one results PDF, then checks and imports it into
/// each of the school's clubs that is in the file. Each club uses the
/// normal check screen (match, add, "same as" or skip names).
Future<void> uploadSchoolResults(
  BuildContext context, {
  required String schoolId,
  required String schoolName,
}) async {
  final file = await pickHytekMeet(context);
  if (file == null || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SchoolImportScreen(
        schoolId: schoolId,
        schoolName: schoolName,
        meet: file.meet,
        fileName: file.fileName,
      ),
    ),
  );
}

class SchoolImportScreen extends StatefulWidget {
  const SchoolImportScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
    required this.meet,
    required this.fileName,
  });
  final String schoolId;
  final String schoolName;
  final HytekMeet meet;
  final String fileName;

  @override
  State<SchoolImportScreen> createState() => _SchoolImportScreenState();
}

class _SchoolImportScreenState extends State<SchoolImportScreen> {
  late final Future<List<SchoolClubInFile>> _clubs = _load();
  final Set<String> _done = {};

  Future<List<SchoolClubInFile>> _load() async {
    final clubs = await db
        .from('clubs')
        .select('id, name, status, team_names')
        .eq('school_id', widget.schoolId)
        .order('name');
    final ids = [for (final c in clubs) c['id'] as String];
    if (ids.isEmpty) return [];
    // Page by page: a school can have more than 1000 swimmers or names.
    final results = await Future.wait([
      selectAllRows(
        () => db
            .from('swimmers')
            .select('id, club_id, first_name, last_name, birth_date')
            .inFilter('club_id', ids)
            .eq('status', 'active')
            .order('id'),
      ),
      selectAllRows(
        () => db
            .from('swimmer_name_aliases')
            .select('club_id, name_key, swimmer_id')
            .inFilter('club_id', ids)
            .order('club_id')
            .order('name_key'),
      ),
    ]);
    final out = <SchoolClubInFile>[];
    for (final c in clubs) {
      final id = c['id'] as String;
      final membership = Membership.fromRow({'role': 'head_coach', 'clubs': c});
      out.add(
        clubInFile(
          club: membership,
          meet: widget.meet,
          teamNames: [
            for (final t in (c['team_names'] as List?) ?? []) t as String,
          ],
          swimmers: [
            for (final s in results[0])
              if (s['club_id'] == id)
                NamedSwimmer(
                  s['id'] as String,
                  s['first_name'] as String? ?? '',
                  s['last_name'] as String? ?? '',
                  DateTime.tryParse(s['birth_date'] as String? ?? ''),
                ),
          ],
          aliases: {
            for (final a in results[1])
              if (a['club_id'] == id)
                a['name_key'] as String: a['swimmer_id'] as String,
          },
        ),
      );
    }
    // Clubs in the file first, most swimmers first.
    out.sort((a, b) {
      if (a.inFile != b.inFile) return a.inFile ? -1 : 1;
      return b.swimmersFound.compareTo(a.swimmersFound);
    });
    return out;
  }

  Future<void> _check(SchoolClubInFile c) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ImportResultsScreen(
          club: c.club,
          meet: widget.meet,
          fileName: widget.fileName,
        ),
      ),
    );
    if (saved == true && mounted) setState(() => _done.add(c.club.clubId));
  }

  @override
  Widget build(BuildContext context) {
    final meetName = widget.meet.meetName ?? widget.fileName;
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Import results for the school'),
      ),
      body: FutureBuilder<List<SchoolClubInFile>>(
        future: _clubs,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Could not load the school\'s clubs. Go back and try again.',
              ),
            );
          }
          final clubs = snapshot.data;
          if (clubs == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(meetName, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Check each club below. Its swimmers\' times go straight '
                'into that club. On each club\'s screen you can add new '
                'swimmers, link a name to a swimmer, or skip it, as usual.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (clubs.isEmpty) const Text('This school has no clubs yet.'),
              for (final c in clubs)
                Card(
                  child: ListTile(
                    leading: Icon(
                      _done.contains(c.club.clubId)
                          ? Icons.check_circle
                          : Icons.groups,
                    ),
                    title: Text(c.club.clubName),
                    subtitle: Text(
                      _done.contains(c.club.clubId)
                          ? 'Times saved.'
                          : c.inFile
                          ? '${c.swimmersFound} of its swimmers found in this file'
                          : 'Not found in this file',
                    ),
                    trailing: c.inFile && !_done.contains(c.club.clubId)
                        ? FilledButton(
                            onPressed: () => _check(c),
                            child: const Text('Check and import'),
                          )
                        : TextButton(
                            onPressed: () => _check(c),
                            child: Text(
                              _done.contains(c.club.clubId)
                                  ? 'Open again'
                                  : 'Open anyway',
                            ),
                          ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
