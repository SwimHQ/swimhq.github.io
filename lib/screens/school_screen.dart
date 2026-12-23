import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/settings_button.dart';
import '../club_logo/club_logo.dart';
import '../club_schools.dart';
import '../legal.dart';
import '../models.dart';
import '../widgets/common.dart' show confirm, runAction;
import 'club_screen.dart';
import 'club_view_screen.dart';
import 'club_tab.dart' show TeamNamesField, splitTeamNames;
import 'school_coaches_screen.dart';
import 'school_dashboard_screen.dart';
import 'team_records_screen.dart';
import 'time_standards_screen.dart';
import 'school_import_screen.dart';
import 'school_news_screen.dart';
import 'school_swimmers_screen.dart';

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
  var agreed = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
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
              const SizedBox(height: 12),
              CheckboxListTile(
                value: agreed,
                onChanged: (v) => setState(() => agreed = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'I can act for this ${school ? 'school' : 'club'} and '
                  'accept the club data terms. We will get a parent\'s or '
                  'guardian\'s consent before adding a swimmer under 18.',
                ),
                subtitle: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                    ),
                    onPressed: () => openLegalPage(clubDataTermsUrl),
                    child: const Text('Read the club data terms'),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: agreed ? () => Navigator.pop(context, true) : null,
            child: const Text('Register'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || name.text.trim().isEmpty) return null;
  await recordClubTermsAccepted();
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
  String? _shortName;

  @override
  void initState() {
    super.initState();
    _loadShortName();
    // The school's logo shows in the top right while the school is open.
    ClubLogos.enterSchool(widget.schoolId);
  }

  @override
  void dispose() {
    ClubLogos.leaveSchool(widget.schoolId);
    super.dispose();
  }

  /// Upload, change or remove the school's logo.
  Future<void> _editLogo() async {
    final messenger = ScaffoldMessenger.of(context);
    if (ClubLogos.setupMissing.value) {
      messenger.showSnackBar(
        const SnackBar(content: Text(ClubLogos.setupMessage)),
      );
      return;
    }
    final current = await ClubLogos.loadSchool(widget.schoolId, fresh: true);
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('School logo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (current != null) ...[
              ClubLogoImage(current, size: 96),
              const SizedBox(height: 12),
            ],
            Text(
              current == null
                  ? 'Upload your school\'s logo (JPG or PNG). It shows in '
                        'the top right of the school\'s pages and next to '
                        'the school on the home screen.'
                  : 'Shown in the top right of the school\'s pages and on '
                        'the home screen.',
            ),
          ],
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'remove'),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (ClubLogos.canPick)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'upload'),
              child: Text(current == null ? 'Upload logo' : 'Change'),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    Uint8List? png;
    if (choice == 'upload') {
      try {
        png = await ClubLogos.pickAndShrink();
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.toString())));
        return;
      }
      if (png == null || !mounted) return;
    }
    final ok = await runAction(
      context,
      () => ClubLogos.saveSchool(widget.schoolId, png),
      done: png == null ? 'Logo removed.' : 'Logo saved.',
    );
    if (ok && mounted) setState(() {});
  }

  Future<void> _loadShortName() async {
    try {
      final row = await _db
          .from('schools')
          .select('short_name')
          .eq('id', widget.schoolId)
          .maybeSingle();
      if (mounted) setState(() => _shortName = row?['short_name'] as String?);
    } catch (_) {
      // The short name update hasn't been run yet.
    }
  }

  Future<void> _editShortName() async {
    final controller = TextEditingController(text: _shortName ?? '');
    final answer = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Short name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Up to 4 letters or numbers, for example BLSS. It shows on '
              'the Hall of Fame switch.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 4,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                TextInputFormatter.withFunction(
                  (_, v) => v.copyWith(text: v.text.toUpperCase()),
                ),
              ],
              decoration: const InputDecoration(labelText: 'Short name'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (answer == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _db
          .from('schools')
          .update({'short_name': answer.isEmpty ? null : answer})
          .eq('id', widget.schoolId);
      setState(() => _shortName = answer.isEmpty ? null : answer);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            answer.isEmpty
                ? 'Short name removed.'
                : 'Short name set to $answer.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save the short name: $e')),
      );
    }
  }

  Future<List<Map<String, dynamic>>> _load() =>
      loadSchoolClubs(widget.schoolId);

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

  /// Clubs where you are the head coach that are not in this school yet.
  Future<List<Map<String, dynamic>>> _myFreeClubs() async {
    final here = {for (final c in await _clubs) c['id']};
    final rows = await _db
        .from('club_members')
        .select('clubs(id, name, school_id)')
        .eq('user_id', _db.auth.currentUser!.id)
        .eq('role', 'head_coach');
    return [
      for (final r in rows)
        if (r['clubs'] != null && !here.contains(r['clubs']['id']))
          Map<String, dynamic>.from(r['clubs']),
    ];
  }

  /// Moves an existing club (with its swimmers, groups and times) into
  /// this school. Your own clubs move straight away; for anyone else's
  /// club you get a code to give its head coach.
  Future<void> _bringIn() async {
    final messenger = ScaffoldMessenger.of(context);
    List<Map<String, dynamic>> mine;
    try {
      mine = await _myFreeClubs();
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Bring in an existing club'),
        children: [
          for (final c in mine)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, c),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.groups),
                title: Text(
                  c['school_id'] == null
                      ? 'Move ${c['name']} in'
                      : 'Add ${c['name']} (view only)',
                ),
                subtitle: Text(
                  c['school_id'] == null
                      ? 'You are its head coach.'
                      : 'You are its head coach. Its main organization '
                            'stays the same.',
                ),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, const {'code': true}),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.vpn_key),
              title: Text('Get a code for another club'),
              subtitle: Text('Give it to that club\'s head coach.'),
            ),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    try {
      final code = await _db.rpc(
        'create_school_code',
        params: {'p_school_id': widget.schoolId, 'p_kind': 'club_join'},
      ) as String;
      if (picked['code'] == true) {
        if (mounted) await _showCode(code);
        return;
      }
      await _db.rpc(
        'join_school_with_club',
        params: {'p_club_id': picked['id'], 'p_code': code},
      );
      messenger.showSnackBar(
        SnackBar(content: Text('${picked['name']} is now part of the school.')),
      );
      setState(() => _clubs = _load());
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showCode(String code) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Code for the club\'s head coach'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              code,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 12),
            const Text(
              'The head coach opens their club, goes to the Club tab, '
              'taps "Join" under Organizations and types this code. It '
              'works once and expires in 7 days. The club keeps all its '
              'swimmers, groups and times. If the club already has a main '
              'organization, you will be able to view it but not change it.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(() => _clubs = _load());
  }

  /// Takes a view-only club off this school's list.
  Future<void> _removeViewOnly(Map<String, dynamic> club) async {
    final yes = await confirm(
      context,
      title: 'Remove ${club['name']}?',
      message:
          'It leaves ${widget.schoolName}. The club itself, its swimmers '
          'and its times are not changed.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => _db.rpc(
        'leave_extra_school',
        params: {'p_club_id': club['id'], 'p_school_id': widget.schoolId},
      ),
      done: '${club['name']} was removed from ${widget.schoolName}.',
    );
    if (ok && mounted) setState(() => _clubs = _load());
  }

  void _openClub(Map<String, dynamic> club) {
    if (club['view_only'] == true) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ClubViewScreen(
            clubId: club['id'] as String,
            clubName: club['name'] as String? ?? '',
            clubStatus: club['status'] as String? ?? 'approved',
          ),
        ),
      );
      return;
    }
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
      appBar: AppBar(
        title: Text(widget.schoolName),
        actions: [
          IconButton(
            tooltip: _shortName == null
                ? 'Short name'
                : 'Short name: $_shortName',
            icon: const Icon(Icons.badge_outlined),
            onPressed: _editShortName,
          ),
          IconButton(
            tooltip: 'School logo',
            icon: const Icon(Icons.image_outlined),
            onPressed: _editLogo,
          ),
          const TopBarEnd(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _clubs = _load()),
        child: ListView(
          padding: const EdgeInsets.all(16),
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
            // School-wide tools.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _push(
                    SchoolDashboardScreen(
                      schoolId: widget.schoolId,
                      schoolName: widget.schoolName,
                    ),
                  ),
                  icon: const Icon(Icons.insights),
                  label: const Text('Dashboard'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _push(
                    TeamRecordsScreen(
                      club: Membership.fromRow({
                        'role': 'school_admin',
                        'clubs': {'id': '', 'name': widget.schoolName},
                      }),
                      schoolId: widget.schoolId,
                    ),
                  ),
                  icon: const Icon(Icons.emoji_events),
                  label: const Text('Hall of Fame'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _push(
                    SchoolCoachesScreen(
                      schoolId: widget.schoolId,
                      schoolName: widget.schoolName,
                    ),
                  ),
                  icon: const Icon(Icons.sports),
                  label: const Text('Coaches'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _push(
                    SchoolNewsScreen(
                      schoolId: widget.schoolId,
                      schoolName: widget.schoolName,
                    ),
                  ),
                  icon: const Icon(Icons.campaign),
                  label: const Text('News and events'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _push(
                    SchoolSwimmersScreen(
                      schoolId: widget.schoolId,
                      schoolName: widget.schoolName,
                    ),
                  ),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Move swimmers'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () =>
                      _push(TimeStandardsScreen(schoolId: widget.schoolId)),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Time standards'),
                ),
              ],
            ),
            const SizedBox(height: 16),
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
                      'No clubs yet. Add a new club, or bring in a club '
                      'that is already on SwimHQ.',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final c in clubs)
                      Card(
                        child: ListTile(
                          onTap: () => _openClub(c),
                          leading: LogoOrIcon(
                            id: c['id'] as String? ?? '',
                            fallback: Icons.groups,
                          ),
                          title: Text(c['name'] ?? ''),
                          subtitle: c['view_only'] == true
                              ? const Text(
                                  'View only: another organization manages it',
                                )
                              : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (c['view_only'] == true)
                                IconButton(
                                  tooltip: 'Remove from this school',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => _removeViewOnly(c),
                                ),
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
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _addClub,
                  icon: const Icon(Icons.add),
                  label: const Text('Add a new club'),
                ),
                OutlinedButton.icon(
                  onPressed: () => uploadSchoolResults(
                    context,
                    schoolId: widget.schoolId,
                    schoolName: widget.schoolName,
                  ),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Upload meet results'),
                ),
                OutlinedButton.icon(
                  onPressed: _bringIn,
                  icon: const Icon(Icons.move_down),
                  label: const Text('Bring in an existing club'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
