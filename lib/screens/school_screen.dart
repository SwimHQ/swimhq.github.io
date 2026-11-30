import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';
import 'club_screen.dart';
import 'club_tab.dart' show TeamNamesField, splitTeamNames;

/// What a person can register: a single club, or a school that runs
/// several clubs. Returns null when they cancel.
Future<String?> askClubOrSchool(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('What are you registering?'),
      children: [
        _choice(
          context,
          value: 'club',
          icon: Icons.groups,
          title: 'A club',
          detail: 'One swim team with its own head coach.',
        ),
        _choice(
          context,
          value: 'school',
          icon: Icons.account_balance,
          title: 'A school',
          detail:
              'An organization that runs several clubs, '
              'e.g. a swim school with branches.',
        ),
      ],
    ),
  );
}

Widget _choice(
  BuildContext context, {
  required String value,
  required IconData icon,
  required String title,
  required String detail,
}) {
  return SimpleDialogOption(
    onPressed: () => Navigator.pop(context, value),
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(detail),
    ),
  );
}

/// Asks for a name (and, for clubs, team abbreviations). Returns null when
/// cancelled.
Future<({String name, List<String> teams})?> askNewClubOrSchool(
  BuildContext context, {
  required bool school,
}) async {
  final name = TextEditingController();
  final teams = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(school ? 'Register a school' : 'Register a club'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: school ? 'School Name' : 'Club Name',
              ),
            ),
            if (school) ...[
              const SizedBox(height: 12),
              Text(
                'After approval you can add the clubs your school runs '
                'and invite a head coach for each.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else ...[
              const SizedBox(height: 12),
              TeamNamesField(controller: teams),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Register'),
        ),
      ],
    ),
  );
  if (ok != true || name.text.trim().isEmpty) return null;
  return (name: name.text.trim(), teams: splitTeamNames(teams.text));
}

/// A school you are an admin of: its clubs, and adding a club.
class SchoolScreen extends StatefulWidget {
  const SchoolScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
    required this.schoolStatus,
  });

  final String schoolId;
  final String schoolName;
  final String schoolStatus;

  @override
  State<SchoolScreen> createState() => _SchoolScreenState();
}

class _SchoolScreenState extends State<SchoolScreen> {
  final _db = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _clubs = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _db
        .from('clubs')
        .select('id, name, status')
        .eq('school_id', widget.schoolId)
        .order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _addClub() async {
    final answer = await askNewClubOrSchool(context, school: false);
    if (answer == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _db.rpc(
        'create_school_club',
        params: {
          'p_school_id': widget.schoolId,
          'p_name': answer.name,
          'p_team_names': answer.teams,
        },
      );
      messenger.showSnackBar(SnackBar(content: Text('${answer.name} added.')));
      setState(() => _clubs = _load());
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _openClub(Map<String, dynamic> club) {
    // School admins have head coach rights in every club of the school.
    final membership = Membership.fromRow({
      'role': 'head_coach',
      'clubs': club,
    });
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ClubScreen(club: membership)));
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.schoolStatus == 'pending';
    return Scaffold(
      appBar: AppBar(title: Text(widget.schoolName)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addClub,
        icon: const Icon(Icons.add),
        label: const Text('Add a club'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _clubs = _load()),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            if (pending)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.pending_actions),
                  title: Text('Waiting for approval'),
                  subtitle: Text(
                    'You can add clubs and set up groups now. Inviting '
                    'swimmers and parents opens once the school is approved.',
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Text('Clubs', style: Theme.of(context).textTheme.titleLarge),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _clubs,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Could not load the clubs. Pull to retry.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final clubs = snapshot.data!;
                if (clubs.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No clubs yet. Tap "Add a club" for each club '
                      'your school runs.',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final c in clubs)
                      Card(
                        child: ListTile(
                          onTap: () => _openClub(c),
                          leading: const Icon(Icons.groups),
                          title: Text(c['name'] ?? ''),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (c['status'] == 'pending')
                                const Chip(label: Text('Waiting for approval')),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
