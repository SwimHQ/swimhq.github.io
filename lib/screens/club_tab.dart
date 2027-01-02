import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../club_schools.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'dues_screen.dart';
import 'invite_dialog.dart';
import 'join_links_screen.dart';

/// The Club tab: the club's coaches with their permission switches, coach
/// invites, the list of every invite code, the head coach handover, and
/// the team names the club goes by in meet results.
class ClubTab extends StatefulWidget {
  const ClubTab({super.key, required this.club, required this.onRoleChanged});
  final Membership club;

  /// Called when the signed-in person's own role changed (handover).
  final VoidCallback onRoleChanged;

  @override
  State<ClubTab> createState() => _ClubTabState();
}

class _Coach {
  _Coach(
    this.memberId,
    this.userId,
    this.role,
    this.canCreateGroups,
    this.canMoveSwimmers,
    this.name,
    this.email,
    this.groups, {
    this.isSecretary = false,
    this.showsAsCoach = true,
    this.canDeleteSwimmers = false,
    this.nickname,
  });
  final String memberId;
  final String userId;
  final String role;
  final bool canCreateGroups;
  final bool canMoveSwimmers;
  final String name;
  final String email;
  final List<String> groups;

  /// Can see the Dues list and tick who has paid.
  final bool isSecretary;

  /// False = shown as "Secretary" instead of "Assistant coach".
  final bool showsAsCoach;

  /// Can delete swimmers for good and merge two records of one swimmer.
  final bool canDeleteSwimmers;

  /// Set by the coach or the head coach. Shows on their training groups.
  final String? nickname;

  bool get isHead => role == 'head_coach';

  /// 'coach' or 'secretary'.
  String get title => showsAsCoach ? 'coach' : 'secretary';
}

/// What an assistant's card says: "Assistant coach" or "Secretary".
String staffTitleLabel(String title) =>
    title == 'secretary' ? 'Secretary' : 'Assistant coach';

class _ClubInfo {
  _ClubInfo(
    this.coaches,
    this.invites,
    this.teamNames,
    this.schools,
    this.logo, {
    this.canManageDues = false,
  });
  final List<_Coach> coaches;
  final List<Map<String, dynamic>> invites;
  final List<String> teamNames;

  /// The organizations (schools) this club is in, main one first.
  final List<ClubSchool> schools;

  /// The club's logo, or null when it has none.
  final Uint8List? logo;

  /// Head coach or secretary: can open the Dues list.
  final bool canManageDues;
}

/// Turns "XSSJ, XSSC" (commas or new lines) into a list of names.
List<String> splitTeamNames(String text) => [
  for (final t in text.split(RegExp(r'[,\n]')))
    if (t.trim().isNotEmpty) t.trim().replaceAll(RegExp(r'\s+'), ' '),
];

/// The field where a head coach types the club's short name(s) in meet
/// programs and results (the full club name counts by itself).
class TeamNamesField extends StatelessWidget {
  const TeamNamesField({super.key, required this.controller, this.errorText});
  final TextEditingController controller;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        errorText: errorText,
        hintText: 'e.g. XSSC',
        helperText:
            'If your club uses more than one, separate them with commas '
            '(e.g. XSSJ, XSSC).',
        helperMaxLines: 3,
        // The label is long: let it wrap instead of being cut off.
        label: const Text(
          'Team Abbreviation (Short Name in Meet Programs)',
          maxLines: 2,
        ),
      ),
    );
  }
}

class _ClubTabState extends State<ClubTab> {
  late Future<_ClubInfo> _info = _load();

  String get _clubId => widget.club.clubId;

  /// True once the Assistant coach / Secretary SQL update has been run.
  bool _titlesReady = false;

  /// True once the "coaches delete or merge swimmers" SQL update is run.
  bool _deleteSwitchReady = false;
  bool get _isHead => widget.club.isHeadCoach;

  /// The club's own head coach, not a school admin with the same rights:
  /// only they decide which organizations the club is in.
  bool _isOwnHead(_ClubInfo info) =>
      info.coaches.any((c) => c.isHead && c.userId == db.auth.currentUser?.id);

  Future<_ClubInfo> _load() async {
    final results = await Future.wait([
      db
          .from('club_members')
          .select('id, user_id, role, can_create_groups, can_move_swimmers')
          .eq('club_id', _clubId)
          .inFilter('role', ['head_coach', 'assistant_coach']),
      db
          .from('group_coaches')
          .select('user_id, groups(name, archived_at)')
          .eq('club_id', _clubId),
      db
          .from('invite_codes')
          .select(
            'id, role, code, expires_at, used_at, created_at, '
            'swimmers(first_name, last_name)',
          )
          .eq('club_id', _clubId)
          .order('created_at', ascending: false)
          .limit(100),
      db.from('clubs').select('team_names').eq('id', _clubId),
    ]);
    final logo = await ClubLogos.load(_clubId, fresh: true);
    final schools = await loadClubSchools(_clubId);
    final members = results[0];
    // Secretary switches and the Dues button. Read on their own, so the
    // tab still opens before the monthly dues SQL update is run.
    var secretaries = <String>{};
    var shownAsSecretary = <String>{};
    var canDues = false;
    try {
      List rows;
      try {
        rows = await db
            .from('club_members')
            .select('id, is_secretary, shows_as_coach')
            .eq('club_id', _clubId)
            .inFilter('role', ['head_coach', 'assistant_coach']);
        _titlesReady = true;
      } catch (_) {
        // Assistant coach / Secretary SQL update not run yet.
        rows = await db
            .from('club_members')
            .select('id, is_secretary')
            .eq('club_id', _clubId)
            .eq('is_secretary', true);
        _titlesReady = false;
      }
      secretaries = {
        for (final r in rows)
          if (r['is_secretary'] == true) r['id'] as String,
      };
      shownAsSecretary = {
        for (final r in rows)
          if (r['shows_as_coach'] == false) r['id'] as String,
      };
      canDues =
          await db.rpc('can_manage_dues', params: {'p_club_id': _clubId}) ==
          true;
    } catch (_) {
      // Monthly dues not set up in the database yet.
    }
    // "Can delete and merge swimmers" switches. Read on their own, so the
    // tab still opens before that SQL update is run.
    var canDelete = <String>{};
    try {
      final rows = await db
          .from('club_members')
          .select('id, can_delete_swimmers')
          .eq('club_id', _clubId)
          .eq('can_delete_swimmers', true);
      canDelete = {for (final r in rows) r['id'] as String};
      _deleteSwitchReady = true;
    } catch (_) {
      _deleteSwitchReady = false;
    }
    final ids = [for (final m in members) m['user_id'] as String];
    final people = ids.isEmpty
        ? const <Map<String, dynamic>>[]
        : await db
              .from('profiles')
              .select('id, full_name, email, nickname')
              .inFilter('id', ids);
    final byId = {for (final p in people) p['id']: p};
    final groupsOf = <String, List<String>>{};
    for (final gc in results[1]) {
      final g = gc['groups'] as Map?;
      if (g == null || g['archived_at'] != null) continue;
      groupsOf.putIfAbsent(gc['user_id'] as String, () => []).add(g['name']);
    }
    final coaches =
        [
          for (final m in members)
            _Coach(
              m['id'] as String,
              m['user_id'] as String,
              m['role'] as String,
              m['can_create_groups'] == true,
              m['can_move_swimmers'] == true,
              (byId[m['user_id']]?['full_name'] as String?)
                          ?.trim()
                          .isNotEmpty ==
                      true
                  ? byId[m['user_id']]!['full_name'] as String
                  : 'Coach',
              byId[m['user_id']]?['email'] as String? ?? '',
              groupsOf[m['user_id']] ?? const [],
              isSecretary: secretaries.contains(m['id']),
              showsAsCoach: !shownAsSecretary.contains(m['id']),
              canDeleteSwimmers: canDelete.contains(m['id']),
              nickname: tidyCoachNickname(
                byId[m['user_id']]?['nickname'] as String?,
              ),
            ),
        ]..sort(
          (a, b) => a.isHead != b.isHead
              ? (a.isHead ? -1 : 1)
              : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
    final club = results[3];
    return _ClubInfo(
      coaches,
      List<Map<String, dynamic>>.from(results[2]),
      club.isEmpty
          ? const []
          : [
              for (final t in (club.first['team_names'] as List?) ?? [])
                t as String,
            ],
      schools,
      logo,
      canManageDues: canDues,
    );
  }

  /// The head coach types the code an organization gave them. The first
  /// one becomes the club's main organization and can manage the club;
  /// any later one can only view it.
  Future<void> _joinSchool({required bool viewOnly}) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join an organization'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Type the code the organization gave you. Your club keeps its '
              'swimmers, groups, attendance and times. '
              '${viewOnly ? 'Its admins will be able to see your '
                        'swimmers, times and attendance, but not change '
                        'anything. They can also send news to your club.' : 'Its admins will be able to see and manage your club.'}',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Code, e.g. KX7P-29QD',
              ),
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
            child: const Text('Join'),
          ),
        ],
      ),
    );
    if (code == null || code.isEmpty || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'join_school_with_club',
        params: {'p_club_id': _clubId, 'p_code': code},
      ),
      done: 'Your club joined the organization.',
    );
    if (ok) _refresh();
  }

  Future<void> _makeMainSchool(ClubSchool s, String? oldMain) async {
    final yes = await confirm(
      context,
      title: 'Make ${s.name} the main organization?',
      message:
          'Its admins will be able to manage your club like a head coach.'
          '${oldMain == null ? '' : ' $oldMain will only be able to view it.'}',
      yes: 'Make main',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_main_school',
        params: {'p_club_id': _clubId, 'p_school_id': s.id},
      ),
      done: '${s.name} is now the main organization.',
    );
    if (ok) _refresh();
  }

  Future<void> _leaveSchool(ClubSchool s) async {
    final yes = await confirm(
      context,
      title: 'Leave ${s.name}?',
      message:
          'Its admins will no longer see your club. Your swimmers, groups '
          'and times stay. To come back you need a new code.',
      yes: 'Leave',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => s.isMain
          ? db.rpc('leave_school', params: {'p_club_id': _clubId})
          : db.rpc(
              'leave_extra_school',
              params: {'p_club_id': _clubId, 'p_school_id': s.id},
            ),
      done: 'Your club left ${s.name}.',
    );
    if (ok) _refresh();
  }

  Future<void> _editTeamNames(List<String> current) async {
    final controller = TextEditingController(text: current.join(', '));
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Team Abbreviation'),
        content: TeamNamesField(controller: controller),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_club_team_names',
        params: {'p_club_id': _clubId, 'p_names': splitTeamNames(text)},
      ),
      done: 'Team abbreviation saved.',
    );
    if (ok) _refresh();
  }

  void _refresh() => setState(() {
    _info = _load();
  });

  /// The head coach picks a JPG or PNG; the app shrinks it and saves it.
  Future<void> _uploadLogo() async {
    final Uint8List? png;
    try {
      png = await ClubLogos.pickAndShrink();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return;
    }
    if (png == null || !mounted) return;
    final ok = await runAction(
      context,
      () => ClubLogos.save(_clubId, png),
      done: 'Logo saved. Everyone in the club sees it in the top right.',
    );
    if (ok) _refresh();
  }

  Future<void> _removeLogo() async {
    final yes = await confirm(
      context,
      title: 'Remove the club logo?',
      message: 'The top right corner goes back to empty for everyone.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => ClubLogos.save(_clubId, null),
      done: 'Logo removed.',
    );
    if (ok) _refresh();
  }

  Widget _logoSection(_ClubInfo info) {
    return ValueListenableBuilder<bool>(
      valueListenable: ClubLogos.setupMissing,
      builder: (context, missing, _) {
        final logo = info.logo;
        final String note;
        if (missing) {
          note = ClubLogos.setupMessage;
        } else if (logo != null) {
          note = 'Shown in the top right for everyone in the club.';
        } else if (_isHead) {
          note =
              'Add your club\'s logo (JPG or PNG). Coaches, swimmers and '
              'parents see it in the top right of the app.';
        } else {
          note = 'No logo yet (the head coach adds it).';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(
              context,
              'Club logo',
              action: _isHead && !missing && ClubLogos.canPick
                  ? OutlinedButton.icon(
                      onPressed: _uploadLogo,
                      icon: const Icon(Icons.upload),
                      label: Text(logo == null ? 'Upload logo' : 'Change'),
                    )
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  if (logo != null) ...[
                    ClubLogoImage(logo, size: 72),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Text(
                      note,
                      style: missing
                          ? TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            )
                          : null,
                    ),
                  ),
                  if (logo != null && _isHead && !missing)
                    IconButton(
                      tooltip: 'Remove logo',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _removeLogo,
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _setPermissions(
    _Coach c, {
    bool? createGroups,
    bool? moveSwimmers,
  }) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_coach_permissions',
        params: {
          'p_member_id': c.memberId,
          'p_can_create_groups': createGroups ?? c.canCreateGroups,
          'p_can_move_swimmers': moveSwimmers ?? c.canMoveSwimmers,
        },
      ),
      done: 'Saved. ${c.name} sees the change next time they open the club.',
    );
    if (ok) _refresh();
  }

  Future<void> _setTitle(_Coach c, String title) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_staff_title',
        params: {'p_member_id': c.memberId, 'p_title': title},
      ),
      done: switch (title) {
        'secretary' => '${c.name} is now a Secretary and can do monthly dues.',
        _ => '${c.name} is now shown as Assistant coach.',
      },
    );
    if (ok) _refresh();
  }

  Future<void> _editNickname(_Coach c) async {
    final typed = await showDialog<String>(
      context: context,
      builder: (_) =>
          CoachNicknameDialog(coachName: c.name, nickname: c.nickname),
    );
    if (typed == null || !mounted) return;
    final nickname = tidyCoachNickname(typed);
    if (nickname == c.nickname) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_coach_nickname',
        params: {'p_member_id': c.memberId, 'p_nickname': nickname ?? ''},
      ),
      done: nickname == null
          ? '${c.name} no longer has a nickname.'
          : 'Groups now show ${c.name} as Coach $nickname.',
    );
    if (ok && mounted) _refresh();
  }

  Future<void> _setSecretary(_Coach c, bool on) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_coach_secretary',
        params: {'p_member_id': c.memberId, 'p_is_secretary': on},
      ),
      done: on
          ? '${c.name} can now see monthly dues and tick who paid.'
          : '${c.name} can no longer see monthly dues.',
    );
    if (ok) _refresh();
  }

  Future<void> _setCanDelete(_Coach c, bool on) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_coach_can_delete_swimmers',
        params: {'p_member_id': c.memberId, 'p_on': on},
      ),
      done: on
          ? '${c.name} can now delete and merge swimmers.'
          : '${c.name} can no longer delete or merge swimmers.',
    );
    if (ok) _refresh();
  }

  Future<void> _remove(_Coach c) async {
    final yes = await confirm(
      context,
      title: 'Remove ${c.name}?',
      message:
          '${c.name} loses access to the club straight away. Moves '
          'they made keep their name in the history.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.from('club_members').delete().eq('id', c.memberId),
      done: '${c.name} removed.',
    );
    if (ok) _refresh();
  }

  Future<void> _handOver(List<_Coach> coaches) async {
    final assistants = coaches.where((c) => !c.isHead).toList();
    if (assistants.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Invite another coach first. The head coach role '
            'can only go to a coach already in the club.',
          ),
        ),
      );
      return;
    }
    final picked = await showDialog<_Coach>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Hand over head coach to...'),
        children: [
          for (final c in assistants)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, c),
              child: Text(c.name),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final yes = await confirm(
      context,
      title: 'Make ${picked.name} head coach?',
      message:
          'You become an assistant coach. Only ${picked.name} (or the '
          'app owner) can give the role back.',
      yes: 'Hand over',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'transfer_head_coach',
        params: {'p_club_id': _clubId, 'p_new_head_user_id': picked.userId},
      ),
      done: '${picked.name} is now head coach.',
    );
    if (ok) widget.onRoleChanged();
  }

  Future<void> _cancelInvite(Map<String, dynamic> invite) async {
    final ok = await runAction(
      context,
      () => db.from('invite_codes').delete().eq('id', invite['id']),
      done: 'Code ${invite['code']} cancelled.',
    );
    if (ok) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ClubInfo>(
      future: _info,
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (info == null) {
          return ListView(
            children: [LoadState(error: snapshot.error, onRetry: _refresh)],
          );
        }
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _logoSection(info),
              const SizedBox(height: 16),
              if (info.canManageDues) ...[
                _header(context, 'Monthly dues'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DuesScreen(club: widget.club),
                      ),
                    ),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Open dues list'),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (info.canManageDues) ...[
                _header(context, 'Join link and QR code'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'One link or QR code for many parents, swimmers or '
                        'coaches. A coach approves each person.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => JoinLinksScreen(
                              clubId: _clubId,
                              clubName: widget.club.clubName,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_2),
                        label: const Text('Open join links'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              _header(
                context,
                'Coaches',
                action: _isHead
                    ? FilledButton.tonalIcon(
                        onPressed: () async {
                          if (await createAndShowInvite(
                            context,
                            clubId: _clubId,
                            role: 'assistant_coach',
                            forWhom: 'a coach',
                          )) {
                            _refresh();
                          }
                        },
                        icon: const Icon(Icons.person_add),
                        label: const Text('Invite a coach'),
                      )
                    : null,
              ),
              for (final c in info.coaches) _coachCard(c),
              if (_isHead)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: OutlinedButton.icon(
                    onPressed: () => _handOver(info.coaches),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Hand over head coach role'),
                  ),
                ),
              const SizedBox(height: 16),
              _header(context, 'Invite codes'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Make swimmer and parent codes from a swimmer\'s profile '
                  '(Training Groups tab, then tap a swimmer).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (info.invites.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No invite codes yet.'),
                ),
              for (final inv in info.invites) _inviteTile(inv),
              const SizedBox(height: 16),
              _header(
                context,
                'Team Abbreviation (Short Name in Meet Programs)',
                action: _isHead
                    ? OutlinedButton.icon(
                        onPressed: () => _editTeamNames(info.teamNames),
                        icon: const Icon(Icons.edit),
                        label: const Text('Edit'),
                      )
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  info.teamNames.isEmpty
                      ? 'None yet. It helps find your swimmers when a '
                            'coach uploads Hy-Tek results'
                            '${_isHead ? '' : ' (the head coach sets them)'}.'
                      : info.teamNames.join(', '),
                ),
              ),
              const SizedBox(height: 16),
              _header(
                context,
                'Organizations',
                action: _isOwnHead(info)
                    ? OutlinedButton.icon(
                        onPressed: () => _joinSchool(
                          viewOnly: info.schools.any((s) => s.isMain),
                        ),
                        icon: const Icon(Icons.account_balance),
                        label: const Text('Join'),
                      )
                    : null,
              ),
              ClubSchoolsList(
                schools: info.schools,
                canEdit: _isOwnHead(info),
                onMakeMain: (s) => _makeMainSchool(
                  s,
                  info.schools.where((o) => o.isMain).firstOrNull?.name,
                ),
                onLeave: _leaveSchool,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, String title, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          ?action,
        ],
      ),
    );
  }

  Widget _coachCard(_Coach c) {
    final canEdit = _isHead && !c.isHead;
    final role = c.isHead ? 'Head coach' : staffTitleLabel(c.title);
    final primary = Theme.of(context).colorScheme.primary;
    final details = [
      if (c.email.isNotEmpty) c.email,
      if (c.groups.isNotEmpty) 'Groups: ${c.groups.join(', ')}',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(c.isHead ? Icons.star : Icons.sports),
            title: Text(withNickname(c.name, c.nickname)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The head coach picks the role right under the name;
                // everyone else just sees it.
                if (canEdit && _titlesReady)
                  PopupMenuButton<String>(
                    tooltip: 'Change role',
                    initialValue: c.title,
                    onSelected: (v) {
                      if (v != c.title) _setTitle(c, v);
                    },
                    itemBuilder: (_) => [
                      for (final t in const ['coach', 'secretary'])
                        PopupMenuItem(
                          value: t,
                          child: Text(staffTitleLabel(t)),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(role, style: TextStyle(color: primary)),
                          Icon(Icons.arrow_drop_down, color: primary, size: 20),
                        ],
                      ),
                    ),
                  )
                else
                  Text(role),
                if (details.isNotEmpty) Text(details.join('\n')),
                // The head coach names every coach, themselves included.
                if (_isHead)
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => _editNickname(c),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(
                      c.nickname == null ? 'Add nickname' : 'Change nickname',
                    ),
                  ),
              ],
            ),
            trailing: canEdit
                ? IconButton(
                    tooltip: 'Remove coach',
                    icon: const Icon(Icons.person_remove_outlined),
                    onPressed: () => _remove(c),
                  )
                : null,
          ),
          // Only the head coach sees the switches.
          if (canEdit) ...[
            SwitchListTile(
              dense: true,
              title: const Text('Can move swimmers'),
              value: c.canMoveSwimmers,
              onChanged: (v) => _setPermissions(c, moveSwimmers: v),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Can create and edit groups'),
              value: c.canCreateGroups,
              onChanged: (v) => _setPermissions(c, createGroups: v),
            ),
            if (_deleteSwitchReady)
              SwitchListTile(
                dense: true,
                title: const Text('Can delete and merge swimmers'),
                subtitle: const Text(
                  'Remove a swimmer for good, or join two records of the '
                  'same swimmer',
                ),
                value: c.canDeleteSwimmers,
                onChanged: (v) => _setCanDelete(c, v),
              ),
            SwitchListTile(
              dense: true,
              title: const Text('Can see monthly dues'),
              subtitle: const Text('See the dues list and tick who paid'),
              value: c.isSecretary,
              onChanged: (v) => _setSecretary(c, v),
            ),
          ],
        ],
      ),
    );
  }

  Widget _inviteTile(Map<String, dynamic> inv) {
    final used = inv['used_at'] != null;
    final expired =
        !used &&
        DateTime.parse(inv['expires_at'] as String).isBefore(DateTime.now());
    final swimmer = inv['swimmers'] as Map?;
    final name = swimmer == null
        ? null
        : '${swimmer['first_name']} ${swimmer['last_name']}';
    final what = switch (inv['role']) {
      'assistant_coach' => 'Coach',
      'swimmer' => 'Swimmer login for $name',
      _ => 'Parent of $name',
    };
    final status = used
        ? 'Joined'
        : expired
        ? 'Expired'
        : 'Pending, expires '
              '${formatDate(DateTime.parse(inv['expires_at'] as String).toLocal())}';
    return ListTile(
      leading: Icon(
        used
            ? Icons.check_circle_outline
            : expired
            ? Icons.timer_off_outlined
            : Icons.hourglass_empty,
      ),
      title: Text('${inv['code']}  ·  $what'),
      subtitle: Text(status),
      onTap: used || expired
          ? null
          : () => showInviteCode(
              context,
              code: inv['code'] as String,
              role: inv['role'] as String,
              forWhom: name ?? 'a coach',
            ),
      trailing: used
          ? null
          : IconButton(
              tooltip: 'Cancel code',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _cancelInvite(inv),
            ),
    );
  }
}

/// Where the head coach types a coach's nickname. Pops with what was typed
/// (empty to take the nickname away), or null when cancelled.
class CoachNicknameDialog extends StatefulWidget {
  const CoachNicknameDialog({
    super.key,
    required this.coachName,
    this.nickname,
  });
  final String coachName;
  final String? nickname;

  @override
  State<CoachNicknameDialog> createState() => _CoachNicknameDialogState();
}

class _CoachNicknameDialogState extends State<CoachNicknameDialog> {
  late final _nickname = TextEditingController(text: widget.nickname ?? '');

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _nickname.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Nickname for ${widget.coachName}'),
      content: TextField(
        controller: _nickname,
        autofocus: true,
        maxLength: 30,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _save(),
        decoration: const InputDecoration(
          labelText: 'Nickname',
          prefixText: 'Coach ',
          helperText:
              'Shows under Coaches in charge. Leave it empty to use their '
              'first name.',
          helperMaxLines: 3,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// The organizations a club is in, main one first. With [canEdit] (the
/// club's own head coach) each has a menu to make it the main one or
/// leave it.
class ClubSchoolsList extends StatelessWidget {
  const ClubSchoolsList({
    super.key,
    required this.schools,
    required this.canEdit,
    required this.onMakeMain,
    required this.onLeave,
  });
  final List<ClubSchool> schools;
  final bool canEdit;
  final ValueChanged<ClubSchool> onMakeMain;
  final ValueChanged<ClubSchool> onLeave;

  @override
  Widget build(BuildContext context) {
    if (schools.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'This club is not part of a school or organization.'
          '${canEdit ? ' To join one, ask it for a code.' : ''}',
        ),
      );
    }
    return Column(
      children: [
        for (final s in schools)
          ListTile(
            leading: LogoOrIcon(
              id: s.id,
              school: true,
              fallback: Icons.account_balance,
            ),
            title: Text(s.name),
            subtitle: Text(
              s.isMain
                  ? 'Main organization: can manage this club'
                  : 'View only: can\'t change anything',
            ),
            trailing: canEdit
                ? PopupMenuButton<String>(
                    tooltip: 'Options for ${s.name}',
                    onSelected: (v) => v == 'main' ? onMakeMain(s) : onLeave(s),
                    itemBuilder: (_) => [
                      if (!s.isMain)
                        const PopupMenuItem(
                          value: 'main',
                          child: Text('Make main organization'),
                        ),
                      const PopupMenuItem(value: 'leave', child: Text('Leave')),
                    ],
                  )
                : null,
          ),
      ],
    );
  }
}
