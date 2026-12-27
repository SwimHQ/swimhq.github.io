import '../settings/settings_button.dart';
import 'join_links_screen.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'view_as_screen.dart';

/// Every club in the app, for the app owner (superadmin) only. From here a
/// club can be deleted for good.
class AllClubsScreen extends StatefulWidget {
  const AllClubsScreen({super.key});

  @override
  State<AllClubsScreen> createState() => _AllClubsScreenState();
}

class _AllClubsScreenState extends State<AllClubsScreen> {
  final _db = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _clubs = _load();
  String _filter = '';

  static const _statusNames = {
    'pending': 'Waiting for approval',
    'approved': 'Live',
    'suspended': 'Suspended',
  };

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _db
        .from('clubs')
        .select('id, name, country, status, created_at, schools(name)')
        .order('name');
    final clubs = List<Map<String, dynamic>>.from(rows);
    final extra = <String, List<String>>{};
    try {
      final links = await _db
          .from('club_extra_schools')
          .select('club_id, schools(name)');
      for (final l in links) {
        extra
            .putIfAbsent(l['club_id'] as String, () => [])
            .add('${l['schools']?['name'] ?? ''}');
      }
    } catch (_) {
      // The "several organizations" SQL update hasn't been run yet.
    }
    for (final c in clubs) {
      c['school_names'] = [
        if (c['schools']?['name'] != null) '${c['schools']['name']}',
        ...?extra[c['id']]?..sort(),
      ].join(', ');
    }
    return clubs;
  }

  /// Read-only preview of the club as one of its swimmers or parents.
  void _viewAs(Map<String, dynamic> club) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ViewAsScreen(
          clubId: club['id'] as String,
          clubName: '${club['name'] ?? ''}',
          clubStatus: '${club['status'] ?? 'approved'}',
        ),
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> club) async {
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await showDialog<bool>(
      context: context,
      builder: (_) => DeleteClubDialog(club: club),
    );
    if (deleted != true || !mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text('${club['name']} was deleted.')),
    );
    setState(() => _clubs = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('All clubs'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _clubs,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Could not load the clubs. '
                '${e is PostgrestException ? e.message : e}',
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final query = _filter.toLowerCase();
          final clubs = [
            for (final c in snapshot.data!)
              if (query.isEmpty ||
                  '${c['name']}'.toLowerCase().contains(query) ||
                  '${c['school_names']}'.toLowerCase().contains(query))
                c,
          ];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Only you can see this page. Tap the eye to see a club as '
                'one of its swimmers or parents (read-only). Tap the QR '
                'code to make or share its join links. Deleting a '
                'club removes it and everything in it for good. People\'s '
                'logins are kept.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Find a club',
                ),
                onChanged: (v) => setState(() => _filter = v.trim()),
              ),
              const SizedBox(height: 8),
              if (clubs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No clubs found.'),
                ),
              for (final c in clubs)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.groups),
                    title: Text(c['name'] ?? ''),
                    subtitle: Text(
                      [
                        _statusNames[c['status']] ?? c['status'] ?? '',
                        if ('${c['school_names']}'.isNotEmpty)
                          'School: ${c['school_names']}',
                        if (c['country'] != null) c['country'],
                      ].join('  ·  '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Join links and QR codes',
                          icon: const Icon(Icons.qr_code_2),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => JoinLinksScreen(
                                clubId: c['id'] as String,
                                clubName: c['name'] as String? ?? '',
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'View as a parent or swimmer',
                          icon: const Icon(Icons.visibility_outlined),
                          onPressed: () => _viewAs(c),
                        ),
                        IconButton(
                          tooltip: 'Delete club',
                          icon: Icon(
                            Icons.delete_forever,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          onPressed: () => _delete(c),
                        ),
                      ],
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

/// Shows what will be removed, then asks for the club's name to be typed
/// before deleting. Pops `true` once the club is deleted.
class DeleteClubDialog extends StatefulWidget {
  const DeleteClubDialog({super.key, required this.club});

  final Map<String, dynamic> club;

  @override
  State<DeleteClubDialog> createState() => _DeleteClubDialogState();
}

class _DeleteClubDialogState extends State<DeleteClubDialog> {
  final _db = Supabase.instance.client;
  final _name = TextEditingController();
  late final Future<Map<String, dynamic>> _preview = _loadPreview();
  bool _busy = false;
  String? _error;

  Future<Map<String, dynamic>> _loadPreview() async {
    final data = await _db.rpc(
      'club_delete_preview',
      params: {'p_club_id': widget.club['id']},
    );
    return Map<String, dynamic>.from(data as Map);
  }

  String get _clubName => '${widget.club['name'] ?? ''}';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _db.rpc(
        'delete_club',
        params: {'p_club_id': widget.club['id'], 'p_confirm_name': _name.text},
      );
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: Text('Delete $_clubName?'),
      content: SizedBox(
        width: 420,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _preview,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              final e = snapshot.error;
              return Text(e is PostgrestException ? e.message : '$e');
            }
            if (!snapshot.hasData) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final p = snapshot.data!;
            final matches = clubNameMatches(_name.text, _clubName);
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'This can\'t be undone. Everything in this club is '
                    'removed for good:',
                    style: TextStyle(color: error, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  for (final line in deleteClubSummary(p)) Text('•  $line'),
                  const SizedBox(height: 12),
                  const Text(
                    'Logins are NOT deleted. Coaches, swimmers and parents '
                    'keep their accounts and any other clubs they are in.',
                  ),
                  const SizedBox(height: 8),
                  // The database can't reach the PDFs coaches uploaded to
                  // meets; only the app owner can clear them.
                  SelectableText(
                    'Meet PDFs are NOT deleted either. In Supabase, open '
                    'Storage > meet-files and delete the folder '
                    '${widget.club['id']}, if there is one.',
                  ),
                  if ((p['left_without_club'] ?? 0) > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${p['left_without_club']} of them will be in no club '
                      'afterwards. They can join another club with a code.',
                    ),
                  ],
                  if (p['school'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'This club is part of ${p['school']}. The school and '
                      'its other clubs stay. Swimmers who are also in another '
                      'club of the school keep their record and times there.',
                    ),
                  ],
                  if (p['you_are_member'] == true) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Careful: you are a member of this club yourself.',
                      style: TextStyle(color: error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text('Type the club\'s name to confirm: $_clubName'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _name,
                    autofocus: true,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: 'Club name',
                      errorText: _error,
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (matches && !_busy) _confirm();
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: _busy || !clubNameMatches(_name.text, _clubName)
              ? null
              : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete for good'),
        ),
      ],
    );
  }
}

/// Same rule as the database: capitals and extra spaces don't matter.
bool clubNameMatches(String typed, String name) {
  String norm(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return norm(typed).isNotEmpty && norm(typed) == norm(name);
}

/// The lines listing what will be removed, from club_delete_preview.
List<String> deleteClubSummary(Map<String, dynamic> p) {
  String count(String key, String one, String many) {
    final n = (p[key] as num?)?.toInt() ?? 0;
    return '$n ${n == 1 ? one : many}';
  }

  return [
    count('swimmers', 'swimmer', 'swimmers'),
    count('groups', 'group', 'groups'),
    '${count('coaches', 'coach', 'coaches')} and '
        '${count('parents', 'parent', 'parents')} taken out of the club',
    count('attendance', 'attendance mark', 'attendance marks'),
    '${count('times', 'time', 'times')} and '
        '${count('relays', 'relay', 'relays')}',
    count('events', 'event or meet', 'events and meets'),
    count('invite_codes', 'invite code', 'invite codes'),
    'Training schedules, sessions, news alerts and the club\'s change log',
  ];
}
