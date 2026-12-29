import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../settings/settings_button.dart';
import '../legal.dart';
import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/playday_race.dart';
import '../widgets/common.dart';
import '../widgets/fire_plate.dart';
import '../widgets/move_history.dart';
import '../widgets/swim_goals.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_extra_sessions.dart';
import '../widgets/swimmer_schedule.dart';
import 'delete_swimmer_dialog.dart';
import 'merge_swimmer_dialog.dart';
import 'groups_screen.dart';
import 'invite_dialog.dart';
import 'move_sheet.dart';
import 'swimmer_form.dart';

/// A swimmer's profile as coaches see it: details, current group, move
/// buttons, personal bests, attendance and their full group history.
class SwimmerScreen extends StatefulWidget {
  const SwimmerScreen({super.key, required this.club, required this.swimmerId});
  final Membership club;
  final String swimmerId;

  @override
  State<SwimmerScreen> createState() => _SwimmerScreenState();
}

class _SwimmerScreenState extends State<SwimmerScreen> {
  late Future<ClubData> _data = ClubData.load(widget.club.clubId);
  late Future<List<Map<String, dynamic>>> _parents = _loadParents();
  int _version = 0;

  /// Head coach, school admin, or an assistant the head coach allowed.
  late bool _mayDelete = widget.club.isHeadCoach;

  @override
  void initState() {
    super.initState();
    if (!_mayDelete && widget.club.isCoach) _checkMayDelete();
  }

  Future<void> _checkMayDelete() async {
    try {
      final yes = await db.rpc(
        'can_delete_swimmers',
        params: {'p_club_id': widget.club.clubId},
      );
      if (mounted && yes == true) setState(() => _mayDelete = true);
    } catch (_) {
      // The "coaches delete or merge swimmers" SQL update isn't run yet.
    }
  }

  void _refresh() => setState(() {
    _data = ClubData.load(widget.club.clubId);
    _parents = _loadParents();
    _version++;
  });

  /// The parents linked to this swimmer, with their names.
  Future<List<Map<String, dynamic>>> _loadParents() async {
    final links = List<Map<String, dynamic>>.from(
      await db
          .from('parent_links')
          .select('id, parent_user_id')
          .eq('swimmer_id', widget.swimmerId),
    );
    if (links.isEmpty) return links;
    final people = await db
        .from('profiles')
        .select('id, full_name, email, phone')
        .inFilter('id', [for (final l in links) l['parent_user_id']]);
    final byId = {for (final p in people) p['id']: p};
    for (final l in links) {
      l['profile'] = byId[l['parent_user_id']];
    }
    return links;
  }

  Future<void> _invite(Swimmer s, String role) async {
    if (await createAndShowInvite(
      context,
      clubId: widget.club.clubId,
      role: role,
      swimmerId: s.id,
      forWhom: s.fullName,
    )) {
      _refresh();
    }
  }

  Future<void> _unlinkParent(Map<String, dynamic> link, String name) async {
    final yes = await confirm(
      context,
      title: 'Unlink $name?',
      message:
          '$name will no longer see this swimmer. If they have no other '
          'child in the club, they leave the club too. Their login is kept.',
      yes: 'Unlink',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(context, () async {
      try {
        await db.rpc(
          'unlink_parent',
          params: {
            'p_swimmer_id': widget.swimmerId,
            'p_parent_user_id': link['parent_user_id'],
          },
        );
      } on PostgrestException catch (e) {
        // Until the delete-accounts update is run on the database.
        if (e.code != 'PGRST202') rethrow;
        await db.from('parent_links').delete().eq('id', link['id']);
      }
    }, done: '$name unlinked.');
    if (ok) _refresh();
  }

  /// Takes the login off this swimmer's record, for example when the wrong
  /// person used the login link. The record and its history stay.
  Future<void> _unlinkLogin(Swimmer s) async {
    final yes = await confirm(
      context,
      title: 'Unlink ${s.firstName}\'s login?',
      message:
          'The login will no longer be ${s.fullName} and leaves the club. '
          '${s.firstName}\'s times and attendance are kept. You can share a '
          'new login link afterwards.',
      yes: 'Unlink',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc('unlink_swimmer_login', params: {'p_swimmer_id': s.id}),
      done: 'Login unlinked.',
    );
    if (ok) _refresh();
  }

  /// Head coach only: deletes a linked login for good. The database refuses
  /// when the login is also used in another club or belongs to a coach.
  Future<void> _deleteLogin(String userId, String name) async {
    final yes = await confirm(
      context,
      title: 'Delete $name\'s login?',
      message:
          'This deletes the login, name, email and phone for good. It can\'t '
          'be undone. The swimmer\'s times and attendance are kept. If the '
          'login is also used in another club, unlink it instead.',
      yes: 'Delete login',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'delete_linked_login',
        params: {'p_swimmer_id': widget.swimmerId, 'p_user_id': userId},
      ),
      done: '$name\'s login was deleted.',
    );
    if (ok) _refresh();
  }

  /// The ⋮ menu next to a linked login: Unlink, and for the head coach
  /// Delete login.
  Widget _loginMenu({
    required String tooltip,
    required VoidCallback onUnlink,
    VoidCallback? onDelete,
  }) {
    return PopupMenuButton<String>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_vert),
      onSelected: (v) => v == 'delete' ? onDelete?.call() : onUnlink(),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'unlink',
          child: ListTile(
            leading: Icon(Icons.link_off),
            title: Text('Unlink'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (onDelete != null)
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              leading: Icon(Icons.person_remove_outlined),
              title: Text('Delete login'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }

  List<Widget> _family(Swimmer swimmer) {
    final club = widget.club;
    final canInvite = club.isCoach && !club.isPending;
    return [
      ListTile(
        leading: Icon(
          swimmer.hasLogin
              ? Icons.verified_user_outlined
              : Icons.no_accounts_outlined,
        ),
        title: Text(swimmer.hasLogin ? 'Has their own login' : 'No login yet'),
        subtitle:
            club.isCoach &&
                !club.isPending &&
                !swimmer.hasLogin &&
                ageOn(swimmer.birthDate) < ownLoginAge
            ? Text(
                'Under $ownLoginAge, so a parent makes this login from their '
                'account. Share a parent link below.',
              )
            : club.isCoach && club.isPending
            ? const Text(
                'Invite links for swimmers and parents open once your '
                'club is approved.',
              )
            : null,
        trailing:
            canInvite &&
                !swimmer.hasLogin &&
                ageOn(swimmer.birthDate) < ownLoginAge
            ? Tooltip(
                message:
                    'Under $ownLoginAge: share a parent link. The parent '
                    'makes ${swimmer.firstName}\'s login from their account.',
                child: const Icon(Icons.family_restroom),
              )
            : canInvite && !swimmer.hasLogin
            ? FilledButton.tonalIcon(
                onPressed: () => _invite(swimmer, 'swimmer'),
                icon: const Icon(Icons.share),
                label: const Text('Share login link'),
              )
            : club.isCoach && swimmer.hasLogin
            ? _loginMenu(
                tooltip: 'Unlink or delete this login',
                onUnlink: () => _unlinkLogin(swimmer),
                onDelete: club.isHeadCoach && swimmer.userId != null
                    ? () => _deleteLogin(swimmer.userId!, swimmer.fullName)
                    : null,
              )
            : null,
      ),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _parents,
        builder: (context, snapshot) {
          final links = snapshot.data ?? const [];
          return Column(
            children: [
              for (final l in links)
                ListTile(
                  leading: const Icon(Icons.family_restroom),
                  title: Text(
                    (l['profile']?['full_name'] as String?)?.isNotEmpty == true
                        ? l['profile']['full_name'] as String
                        : 'Parent',
                  ),
                  subtitle: Text(
                    [
                      'Parent',
                      if ((l['profile']?['email'] as String?)?.isNotEmpty ==
                          true)
                        l['profile']['email'] as String,
                      if ((l['profile']?['phone'] as String?)?.isNotEmpty ==
                          true)
                        l['profile']['phone'] as String,
                    ].join('  ·  '),
                  ),
                  trailing: club.isCoach
                      ? _loginMenu(
                          tooltip: 'Unlink or delete this parent',
                          onUnlink: () => _unlinkParent(
                            l,
                            l['profile']?['full_name'] as String? ?? 'Parent',
                          ),
                          onDelete: club.isHeadCoach
                              ? () => _deleteLogin(
                                  l['parent_user_id'] as String,
                                  l['profile']?['full_name'] as String? ??
                                      'Parent',
                                )
                              : null,
                        )
                      : null,
                ),
              if (canInvite)
                ListTile(
                  leading: const Icon(Icons.add_link),
                  title: const Text('Share parent link'),
                  subtitle: const Text(
                    'A one-time link for one parent. Make one for each parent.',
                  ),
                  onTap: () => _invite(swimmer, 'parent'),
                ),
            ],
          );
        },
      ),
    ];
  }

  Future<void> _edit(Swimmer s) async {
    final form = await showSwimmerForm(context, swimmer: s);
    if (form == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db
          .from('swimmers')
          .update({
            'first_name': form.firstName,
            'last_name': form.lastName,
            'birth_date': dbDate(form.birthDate),
            'gender': form.gender,
            if (form.nickname != s.nickname) 'nickname': form.nickname,
          })
          .eq('id', s.id),
      done: 'Details saved.',
    );
    if (ok) _refresh();
  }

  Future<void> _markLeft(Swimmer s) async {
    final yes = await confirm(
      context,
      title: '${s.firstName} has left the club?',
      message:
          '${s.fullName} will drop out of the group lists and their '
          'parents\' links will end. Their history and times are kept. '
          'They won\'t see the club any more, but can still see their own '
          'times and personal bests. If they come back, use Return under '
          '"Left the club" on the roster.',
      yes: 'Mark as left',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc('mark_swimmer_left', params: {'p_swimmer_id': s.id}),
      done: '${s.fullName} marked as left.',
    );
    if (ok) navigator.pop();
  }

  Future<void> _delete(Swimmer s) async {
    final yes = await confirmDeleteSwimmer(
      context,
      firstName: s.firstName,
      fullName: s.fullName,
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc('delete_swimmer', params: {'p_swimmer_id': s.id}),
      done: '${s.fullName} deleted.',
    );
    if (ok) navigator.pop();
  }

  Future<void> _merge(Swimmer keep) async {
    final List<Swimmer> others;
    try {
      final rows = await selectAllRows(
        () => db
            .from('swimmers')
            .select(swimmerColumns)
            .eq('club_id', widget.club.clubId)
            .neq('id', keep.id)
            .order('id'),
      );
      others = [for (final r in rows) Swimmer.fromRow(r)];
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not load swimmers: $e')));
      }
      return;
    }
    if (!mounted) return;
    final copy = await pickSwimmerToMerge(context, keep: keep, others: others);
    if (copy == null || !mounted) return;
    if (keep.hasLogin && copy.hasLogin) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Both have a login'),
          content: Text(
            '${keep.fullName} and ${copy.fullName} each have their own '
            'swimmer login, so they can\'t be merged. Unlink one of the '
            'logins first (on that swimmer\'s page), then merge.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final yes = await confirmMerge(context, keep: keep, copy: copy);
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'merge_swimmers',
        params: {'p_keep': keep.id, 'p_copy': copy.id},
      ),
      done: '${copy.fullName} merged into ${keep.fullName}.',
    );
    if (ok) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ClubData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return Scaffold(
            appBar: AppBar(actions: const [TopBarEnd()]),
            body: LoadState(error: snapshot.error, onRetry: _refresh),
          );
        }
        Swimmer? s;
        for (final x in data.swimmers) {
          if (x.id == widget.swimmerId) s = x;
        }
        if (s == null) {
          return Scaffold(
            appBar: AppBar(actions: const [TopBarEnd()]),
            body: const Center(child: Text('This swimmer has left the club.')),
          );
        }
        final swimmer = s;
        final group = data.groupById(swimmer.currentGroupId);
        final club = widget.club;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Text(swimmer.displayName),
            actions: [
              if (club.isCoach)
                PopupMenuButton<String>(
                  tooltip: 'More for this swimmer',
                  onSelected: (v) => switch (v) {
                    'edit' => _edit(swimmer),
                    'left' => _markLeft(swimmer),
                    'merge' => _merge(swimmer),
                    _ => _delete(swimmer),
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit details'),
                    ),
                    const PopupMenuItem(
                      value: 'left',
                      child: Text('Mark as left the club'),
                    ),
                    if (_mayDelete)
                      const PopupMenuItem(
                        value: 'merge',
                        child: Text('Merge with another swimmer'),
                      ),
                    if (_mayDelete)
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete swimmer',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              const TopBarEnd(),
            ],
          ),
          body: PageWidth(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                ListTile(
                  leading: LevelBadge(
                    level: group?.level,
                    colour: group?.colour,
                  ),
                  title: Text(group?.name ?? 'No group yet'),
                  subtitle: const Text('Current group'),
                ),
                ListTile(
                  leading: const Icon(Icons.cake_outlined),
                  title: Text('Age ${ageOn(swimmer.birthDate)}'),
                  subtitle: Text(
                    'Born ${formatDate(swimmer.birthDate)}  ·  '
                    '${swimmer.gender == 'male' ? 'Male' : 'Female'}',
                  ),
                  trailing: club.isCoach
                      ? OutlinedButton.icon(
                          onPressed: () => _edit(swimmer),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                        )
                      : null,
                ),
                if (club.isCoach)
                  SwimmerStreak(
                    key: ValueKey('streak-$_version'),
                    swimmerId: swimmer.id,
                  ),
                ..._family(swimmer),
                if (club.canMove)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      onPressed: () async {
                        final moved = await showMoveSheet(
                          context,
                          swimmers: [swimmer],
                          from: group,
                          groups: data.activeGroups,
                          onUndone: () {
                            if (mounted) _refresh();
                          },
                        );
                        if (moved) _refresh();
                      },
                      icon: const Icon(Icons.swap_vert),
                      label: Text(group == null ? 'Put in a group' : 'Move'),
                    ),
                  ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Next training',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                SwimmerSchedule(
                  key: ValueKey('schedule-$_version'),
                  swimmerId: swimmer.id,
                  nextOnly: true,
                ),
                if (club.isCoach)
                  SwimmerExtraSessions(
                    key: ValueKey('extra-$_version'),
                    swimmerId: swimmer.id,
                    onChanged: () => setState(() => _version++),
                  ),
                const Divider(),
                if (club.isCoach)
                  SwimGoalsCard(
                    key: ValueKey('goals-$_version'),
                    swimmerId: swimmer.id,
                    title: 'Goals',
                    canEdit: false,
                  ),
                SwimmerBests(
                  key: ValueKey('bests-$_version'),
                  swimmer: swimmer,
                  club: club,
                  title: 'Personal bests',
                ),
                const Divider(height: 32),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Attendance',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                SwimmerAttendance(
                  key: ValueKey('attendance-$_version'),
                  swimmerId: swimmer.id,
                  showGroup: true,
                ),
                if (club.isCoach)
                  ActiveSwitch(
                    key: ValueKey('active-$_version'),
                    clubId: club.clubId,
                    swimmer: swimmer,
                  ),
                if (club.isCoach)
                  TrainsElsewhereSwitch(clubId: club.clubId, swimmer: swimmer),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Group history',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                MoveHistory(
                  key: ValueKey(_version),
                  groups: data.groups,
                  swimmerId: swimmer.id,
                  canCancel: club.canMove,
                  onChanged: _refresh,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
