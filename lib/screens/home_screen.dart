import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/settings_button.dart';
import '../settings/sign_out.dart';
import '../account_type.dart';
import '../brand/swimhq_logo.dart';
import '../club_logo/club_logo.dart';
import '../config.dart';
import '../email_check.dart';
import '../invite/invite_link.dart';
import '../logic.dart' show onlyFamily, opensStraightToClub;
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../notifications/push_prompt.dart';
import '../widgets/child_summary_card.dart';
import '../widgets/common.dart' show LoadState, PageWidth, confirm, runAction;
import '../widgets/my_profile_card.dart';
import 'admin_screen.dart';
import 'all_clubs_screen.dart';
import 'club_screen.dart';
import 'family_screen.dart';
import 'join_club_screen.dart';
import 'link_requests.dart';
import 'parent_consent_screen.dart';
import 'school_screen.dart';

/// A simple first home screen: shows your clubs and lets you register a
/// club or enter an invite code. The real dashboards come in later phases.
/// The line under a club's name on the home list: "Juan Cruz  ·  Parent",
/// or just the role when there is no name (coaches).
String clubRowSubtitle(String role, String? name) =>
    name == null || name.trim().isEmpty ? role : '${name.trim()}  ·  $role';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _db = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _clubs = _loadClubs();

  /// Bumped on refresh so the link request cards load again.
  int _linkVersion = 0;

  /// Whether this person has confirmed their email (email_check.dart).
  late Future<bool> _verified = EmailCheck.isVerified();

  /// True once the after-login steps (invites, notifications question,
  /// opening the only club) have run.
  bool _started = false;

  String? get _accountType =>
      _db.auth.currentUser?.userMetadata?['account_type'] as String?;

  @override
  void initState() {
    super.initState();
    EmailCheck.changed.addListener(_recheckEmail);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startUp());
  }

  @override
  void dispose() {
    EmailCheck.changed.removeListener(_recheckEmail);
    // Signed out: the next sign-in opens their club straight away again.
    _openedDashboardFor = null;
    super.dispose();
  }

  /// The after-login steps. Coaches and swimmers who haven't confirmed
  /// their email wait until they do; parents who haven't can still use
  /// an invite or join link (that is how they claim their child).
  Future<void> _startUp() async {
    if (_started) return;
    final gate = emailGate(
      verified: await _verified,
      accountType: _accountType,
    );
    if (_started || !mounted) return;
    if (gate == EmailGate.blocked) {
      // A swimmer who just signed up from their login link is linked now,
      // not only once they confirm their email.
      await (_linking ??= _linkNewSwimmer());
      return;
    }
    _started = true;
    // Don't use the same invite twice at once.
    await _linking;
    if (!mounted) return;
    final meta = _db.auth.currentUser?.userMetadata;
    final hadInvite =
        PendingInvite.current != null ||
        PendingInvite.fromMetadata(meta) != null ||
        PendingJoin.current != null ||
        PendingJoin.fromMetadata(meta) != null;
    await _acceptInvite();
    if (mounted) await _openJoinLink();
    _claimsDone = true;
    await _askParentConsent();
    // Signed out instead of agreeing.
    if (_db.auth.currentUser == null) return;
    if (mounted) await askForPushIfNeeded(context);
    if (!hadInvite && gate == EmailGate.open) await _openOnlyClub();
  }

  /// Linking a swimmer who hasn't confirmed their email yet, while it runs.
  Future<void>? _linking;

  Future<void> _linkNewSwimmer() async {
    final meta = _db.auth.currentUser?.userMetadata;
    final invite = PendingInvite.current ?? PendingInvite.fromMetadata(meta);
    if (invite != null && linksStraightAway(invite, meta)) {
      await _acceptInvite();
    }
    _linking = null;
  }

  /// True once an invite or join link this person opened has been used, so
  /// parents are asked to agree after claiming their child, not during it.
  bool _claimsDone = false;
  Future<void>? _asking;

  /// Asks a parent to agree for each child they haven't agreed for yet,
  /// however they were linked. Only one question at a time.
  Future<void> _askParentConsent() async {
    if (!_claimsDone || !mounted) return;
    final asking = _asking ??= askParentConsentIfNeeded(context);
    await asking;
    _asking = null;
  }

  /// Checks again whether the email is confirmed. With [tell], says so
  /// when it still isn't.
  Future<void> _recheckEmail({bool tell = false}) async {
    if (!mounted) return;
    final check = EmailCheck.isVerified();
    setState(() {
      _verified = check;
    });
    final ok = await check;
    if (!mounted) return;
    if (ok) {
      _refresh();
      await _startUp();
    } else if (tell) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Not confirmed yet. Tap the link in the email first, then '
            'try again.',
          ),
        ),
      );
    }
  }

  /// Who the home screen already jumped to their dashboard for, so going
  /// back to the home screen does not jump again.
  static String? _openedDashboardFor;

  /// A swimmer or parent in just one club (and nothing else: no coach or
  /// school admin role) goes straight to their club after login: a swimmer
  /// to their own dashboard, a parent to their children's Summary (or
  /// their one child's page). The back arrow brings them to this screen.
  Future<void> _openOnlyClub() async {
    final me = _db.auth.currentUser?.id;
    if (me == null || _openedDashboardFor == me) return;
    _openedDashboardFor = me;
    try {
      final clubs = await _clubs;
      // In the demo the coach goes straight to the club too.
      if (!AppConfig.isDemo &&
          !opensStraightToClub([for (final c in clubs) c['role'] as String?])) {
        return;
      }
      if ((await _schools).isNotEmpty) return;
      if (await _isSuperadmin) return;
      if (!mounted) return;
      _openClub(Membership.fromRow(clubs.first));
    } catch (_) {
      // Stay on the home screen.
    }
  }

  /// Offers the invite link this person opened (now, or before they
  /// confirmed their email), then uses it. A swimmer who signed up from
  /// their own login link is linked without being asked.
  Future<void> _acceptInvite() async {
    final meta = _db.auth.currentUser?.userMetadata;
    final saved = PendingInvite.fromMetadata(meta);
    final invite = PendingInvite.current ?? saved;
    if (invite == null) return;
    PendingInvite.current = null;

    Future<void> forget() async {
      if (saved == null) return;
      try {
        await _db.auth.updateUser(
          UserAttributes(data: {'invite_code': null, 'invite_role': null}),
        );
      } catch (_) {
        // Tried again next time; a used code is simply ignored then.
      }
    }

    List<dynamic> rows;
    try {
      rows = await _db.rpc(
        'invite_details',
        params: {'p_code': invite.code},
      ) as List<dynamic>;
    } catch (_) {
      // For example no connection. The saved invite is tried next time.
      return;
    }
    if (!mounted) return;
    if (rows.isEmpty) {
      await forget();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That invite link has expired or was already used. '
            'Ask your coach or parent for a new one.',
          ),
        ),
      );
      return;
    }
    final d = Map<String, dynamic>.from(rows.first as Map);
    final what = inviteDescription(
      clubName: d['club_name'] as String? ?? 'the club',
      role: d['role'] as String? ?? 'parent',
      swimmerName: d['swimmer_name'] as String?,
    );
    final forSwimmer = d['role'] == 'swimmer';
    if (!forSwimmer || !linksStraightAway(invite, meta)) {
      final yes = await confirm(
        context,
        title: 'Accept your invite?',
        message: forSwimmer
            ? 'This account will become the login of $what. Only accept if '
                  'you are the swimmer. Parents: tap Cancel and send the '
                  'link to your child.'
            : 'You will join as $what.',
        yes: 'Accept',
      );
      if (!mounted) return;
      if (!yes) {
        await forget();
        return;
      }
    }
    var refused = false;
    final ok = await runAction(context, () async {
      try {
        await _db.rpc('redeem_invite_code', params: {'p_code': invite.code});
      } on PostgrestException {
        refused = true;
        rethrow;
      }
    }, done: 'Welcome! You joined as $what.');
    // With no connection, the saved invite is tried again next time.
    if (ok || refused) await forget();
    if (ok && mounted) _refresh();
  }

  /// Opens the club join link this person opened (now, or before they
  /// confirmed their email).
  Future<void> _openJoinLink() async {
    final saved = PendingJoin.fromMetadata(_db.auth.currentUser?.userMetadata);
    final join = PendingJoin.current ?? saved;
    if (join == null) return;
    PendingJoin.current = null;
    if (saved != null) {
      try {
        await _db.auth.updateUser(UserAttributes(data: {'join_token': null}));
      } catch (_) {
        // Offered again next time; harmless.
      }
    }
    if (!mounted) return;
    final type = _db.auth.currentUser?.userMetadata?['account_type'];
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            JoinClubScreen(token: join.token, asSwimmer: type == 'swimmer'),
      ),
    );
    if (sent == true && mounted) _refresh();
  }

  /// Opens "Find my child's club".
  Future<void> _findMyChild() async {
    final type = _db.auth.currentUser?.userMetadata?['account_type'];
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FindMyChildScreen(asSwimmer: type == 'swimmer'),
      ),
    );
    if (sent == true && mounted) _refresh();
  }

  static const _roleNames = {
    'head_coach': 'Head coach',
    'assistant_coach': 'Assistant coach',
    'swimmer': 'Swimmer',
    'parent': 'Parent',
  };

  Future<List<Map<String, dynamic>>> _loadClubs() async {
    final rows = await _db
        .from('club_members')
        .select(
          'role, can_create_groups, can_move_swimmers, '
          'clubs(id, name, status, created_at)',
        )
        .eq('user_id', _db.auth.currentUser!.id);
    // In just one club: show its logo on the home screen too.
    final clubIds = {
      for (final r in rows)
        if (r['clubs']?['id'] != null) r['clubs']['id'] as String,
    };
    ClubLogos.setHomeClub(clubIds.length == 1 ? clubIds.first : null);
    final clubs = List<Map<String, dynamic>>.from(rows);
    await _addNames(clubs);
    return clubs;
  }

  /// Puts a name on the parent and swimmer rows: the parent's own name,
  /// or the swimmer's name in that club. Coach rows keep just the role.
  Future<void> _addNames(List<Map<String, dynamic>> rows) async {
    final me = _db.auth.currentUser!.id;
    final hasParent = rows.any((r) => r['role'] == 'parent');
    final hasSwimmer = rows.any((r) => r['role'] == 'swimmer');
    if (!hasParent && !hasSwimmer) return;
    try {
      String? myName;
      if (hasParent) {
        final p = await _db
            .from('profiles')
            .select('full_name')
            .eq('id', me)
            .maybeSingle();
        myName = (p?['full_name'] as String?)?.trim();
      }
      final swimmerNames = <String, String>{};
      if (hasSwimmer) {
        final swimmers = await _db
            .from('swimmers')
            .select('club_id, first_name, last_name')
            .eq('user_id', me);
        for (final s in swimmers) {
          swimmerNames[s['club_id'] as String] =
              '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
        }
      }
      for (final r in rows) {
        final clubId = r['clubs']?['id'] as String?;
        final name = r['role'] == 'parent'
            ? myName
            : r['role'] == 'swimmer'
            ? swimmerNames[clubId]
            : null;
        if (name != null && name.isNotEmpty) r['person_name'] = name;
      }
    } catch (_) {
      // Names are a nice extra: the list still works without them.
    }
  }

  late Future<List<Map<String, dynamic>>> _schools = _loadSchools();

  /// Schools you are an admin of.
  Future<List<Map<String, dynamic>>> _loadSchools() async {
    final rows = await _db
        .from('school_admins')
        .select('schools(id, name, status)')
        .eq('user_id', _db.auth.currentUser!.id);
    return [
      for (final r in rows)
        if (r['schools'] != null) Map<String, dynamic>.from(r['schools']),
    ];
  }

  late Future<List<Map<String, dynamic>>> _pendingSchools =
      _loadPendingSchools();

  /// Schools waiting for approval (superadmin only).
  Future<List<Map<String, dynamic>>> _loadPendingSchools() async {
    final isAdmin = await _db.rpc('is_superadmin') == true;
    if (!isAdmin) return [];
    final rows = await _db
        .from('schools')
        .select('id, name, country, created_at, created_by')
        .eq('status', 'pending')
        .order('created_at');
    final schools = List<Map<String, dynamic>>.from(rows);
    await _addRegisteredBy(schools);
    return schools;
  }

  /// Adds who registered each row (the superadmin can see every profile).
  Future<void> _addRegisteredBy(List<Map<String, dynamic>> rows) async {
    final ids = [
      for (final c in rows)
        if (c['created_by'] != null) c['created_by'] as String,
    ];
    if (ids.isEmpty) return;
    final people = await _db
        .from('profiles')
        .select('id, full_name, email')
        .inFilter('id', ids);
    final byId = {for (final p in people) p['id']: p};
    for (final c in rows) {
      c['registered_by'] = byId[c['created_by']];
    }
  }

  late Future<List<Map<String, dynamic>>> _pending = _loadPending();

  /// Only the app owner sees "All clubs" (where clubs can be deleted).
  late final Future<bool> _isSuperadmin = _db
      .rpc('is_superadmin')
      .then((v) => v == true, onError: (_) => false);

  /// Clubs waiting for approval. Only filled for the superadmin; everyone
  /// else gets an empty list.
  Future<List<Map<String, dynamic>>> _loadPending() async {
    final isAdmin = await _db.rpc('is_superadmin') == true;
    if (!isAdmin) return [];
    final rows = await _db
        .from('clubs')
        .select('id, name, country, created_at, created_by')
        .eq('status', 'pending')
        .order('created_at');
    final clubs = List<Map<String, dynamic>>.from(rows);
    await _addRegisteredBy(clubs);
    return clubs;
  }

  void _refresh() {
    setState(() {
      _linkVersion++;
      _clubs = _loadClubs();
      _pending = _loadPending();
      _schools = _loadSchools();
      _pendingSchools = _loadPendingSchools();
    });
    // A child may have just been linked.
    unawaited(_askParentConsent());
  }

  Future<void> _approve(Map<String, dynamic> club) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Approve ${club['name']}?'),
        content: const Text(
          'The club goes live and its coaches can invite '
          'swimmers and parents.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _run(
      () => _db.rpc('approve_club', params: {'p_club_id': club['id']}),
      '${club['name']} approved.',
    );
  }

  Future<void> _approveSchool(Map<String, dynamic> school) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Approve ${school['name']}?'),
        content: const Text(
          'The school goes live. Its admins can add clubs, and those '
          'clubs go live straight away.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _run(
      () => _db.rpc('approve_school', params: {'p_school_id': school['id']}),
      '${school['name']} approved.',
    );
  }

  Future<void> _openAllClubs() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AllClubsScreen()));
    if (mounted) _refresh();
  }

  void _openSchool(Map<String, dynamic> school) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SchoolScreen(
          schoolId: school['id'] as String,
          schoolName: school['name'] as String? ?? '',
          schoolStatus: school['status'] as String? ?? 'pending',
        ),
      ),
    );
  }

  Future<void> _openClub(Membership club) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            club.isCoach ? ClubScreen(club: club) : FamilyScreen(club: club),
      ),
    );
    // A new club's name can still change while it is being set up.
    if (mounted && club.isHeadCoach && club.isPending) _refresh();
  }

  Future<String?> _ask(String title, String label) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
      _refresh();
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on AuthException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Asks "club or school?" first, then the name.
  Future<void> _register() async {
    final kind = await askClubOrSchool(context);
    if (kind == null || !mounted) return;
    final school = kind == 'school';
    final answer = await askNewClubOrSchool(context, school: school);
    if (answer == null) return;
    if (school) {
      await _run(
        () => _db.rpc('register_school', params: {'p_name': answer.name}),
        'School registered. It will go live once it is approved.',
      );
    } else {
      String? id;
      await _run(
        () async => id = await _db.rpc(
          'register_club',
          params: {'p_name': answer.name, 'p_team_names': answer.teams},
        ) as String?,
        'Club registered. It will go live once it is approved.',
      );
      if (id != null) await _openNewClub(id!);
    }
  }

  /// Straight on to setting up the club they just registered.
  Future<void> _openNewClub(String id) async {
    try {
      final row = (await _clubs)
          .where((r) => r['clubs']?['id'] == id)
          .firstOrNull;
      if (row != null && mounted) _openClub(Membership.fromRow(row));
    } catch (_) {
      // It is in the list to open.
    }
  }

  /// For someone who picked parent or swimmer at sign-up by mistake.
  Future<void> _switchToCoach() async {
    await _run(
      () =>
          _db.auth.updateUser(UserAttributes(data: {'account_type': 'coach'})),
      'Your account is now a coach account.',
    );
  }

  Future<void> _enterCode() async {
    final code = await _ask('Enter an invite code', 'Code, e.g. KX7P-29QD');
    if (code == null || code.isEmpty) return;
    await _run(
      () => _db.rpc('redeem_invite_code', params: {'p_code': code}),
      'Code accepted.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _verified,
      builder: (context, snapshot) {
        final verified = snapshot.data;
        if (verified == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return switch (emailGate(
          verified: verified,
          accountType: _accountType,
        )) {
          EmailGate.blocked => _confirmFirst(context),
          EmailGate.limitedParent => _home(context, limited: true),
          EmailGate.open => _home(context, limited: false),
        };
      },
    );
  }

  /// A coach or swimmer who hasn't confirmed their email yet.
  Widget _confirmFirst(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const SwimHQLogo.horizontal(height: 30),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: signOutHere,
          ),
          const TopBarEnd(),
        ],
      ),
      body: PageWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ConfirmEmailCard(
              parent: false,
              onCheck: () => _recheckEmail(tell: true),
            ),
          ],
        ),
      ),
    );
  }

  /// The home screen. [limited] is for a parent who hasn't confirmed their
  /// email yet: they can link their child and see each child's summary
  /// card (not tappable), and nothing else.
  Widget _home(BuildContext context, {required bool limited}) {
    return Scaffold(
      appBar: AppBar(
        title: const SwimHQLogo.horizontal(height: 30),
        actions: [
          const NotificationBell(),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: signOutHere,
          ),
          const TopBarEnd(),
        ],
      ),
      body: PageWidth(
        child: RefreshIndicator(
          onRefresh: () async {
            _refresh();
            if (limited) await _recheckEmail();
          },
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (limited)
                ConfirmEmailCard(
                  parent: true,
                  onCheck: () => _recheckEmail(tell: true),
                ),
              // Parents and swimmers find their details in Settings.
              FutureBuilder<List<Map<String, dynamic>>>(
                future: _clubs,
                builder: (context, snapshot) {
                  final rows = snapshot.data;
                  if (rows == null && !snapshot.hasError) {
                    return const SizedBox.shrink();
                  }
                  final family = onlyFamily([
                    for (final r in rows ?? const []) r['role'] as String?,
                  ]);
                  return family
                      ? const SizedBox.shrink()
                      : const MyProfileCard();
                },
              ),
              if (limited) ...[
                const SizedBox(height: 16),
                Text(
                  'Your children',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _clubs,
                  builder: (context, snapshot) {
                    final rows = snapshot.data;
                    if (rows == null) {
                      return LoadState(
                        error: snapshot.error,
                        onRetry: _refresh,
                      );
                    }
                    return LockedChildren(
                      key: ValueKey('locked-$_linkVersion'),
                      clubs: [
                        for (final r in rows)
                          if (r['role'] == 'parent') Membership.fromRow(r),
                      ],
                    );
                  },
                ),
              ],
              if (!limited) ...[
                CoachLinkRequestsCard(
                  key: ValueKey('coach-links-$_linkVersion'),
                  onChanged: _refresh,
                ),
                FutureBuilder<bool>(
                  future: _isSuperadmin,
                  builder: (context, snapshot) {
                    if (snapshot.data != true) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const AdminScreen(),
                              ),
                            ),
                            icon: const Icon(Icons.admin_panel_settings),
                            label: const Text('Admin page (app owner)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openAllClubs,
                            icon: const Icon(Icons.groups),
                            label: const Text('All clubs (app owner)'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _pending,
                  builder: (context, snapshot) {
                    final pending = snapshot.data ?? const [];
                    if (pending.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        Text(
                          'Clubs waiting for your approval',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        for (final c in pending)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.pending_actions),
                              title: Text(c['name'] ?? ''),
                              subtitle: Text(
                                [
                                  c['country'] ?? '',
                                  if (c['registered_by'] != null)
                                    'by ${c['registered_by']['full_name'] ?? ''} '
                                        '(${c['registered_by']['email'] ?? ''})',
                                ].join('  ·  '),
                              ),
                              trailing: FilledButton(
                                onPressed: () => _approve(c),
                                child: const Text('Approve'),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _pendingSchools,
                  builder: (context, snapshot) {
                    final pending = snapshot.data ?? const [];
                    if (pending.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        Text(
                          'Schools waiting for your approval',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        for (final s in pending)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.account_balance),
                              title: Text(s['name'] ?? ''),
                              subtitle: Text(
                                [
                                  s['country'] ?? '',
                                  if (s['registered_by'] != null)
                                    'by ${s['registered_by']['full_name'] ?? ''} '
                                        '(${s['registered_by']['email'] ?? ''})',
                                ].join('  ·  '),
                              ),
                              trailing: FilledButton(
                                onPressed: () => _approveSchool(s),
                                child: const Text('Approve'),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _schools,
                  builder: (context, snapshot) {
                    final schools = snapshot.data ?? const [];
                    if (schools.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        Text(
                          'Your schools',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        for (final s in schools)
                          Card(
                            child: ListTile(
                              onTap: () => _openSchool(s),
                              leading: LogoOrIcon(
                                id: s['id'] as String? ?? '',
                                school: true,
                                fallback: Icons.account_balance,
                              ),
                              title: Text(s['name'] ?? ''),
                              subtitle: const Text('School admin'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (s['status'] == 'pending')
                                    const Chip(
                                      label: Text('Waiting for approval'),
                                    ),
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
                Text(
                  'Your clubs',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _clubs,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      final error = snapshot.error;
                      final detail = error is PostgrestException
                          ? error.message
                          : '$error';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Could not load your clubs. Pull to retry.\n'
                          'Details: $detail',
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final rows = snapshot.data!;
                    if (rows.isEmpty) {
                      final type =
                          _db.auth.currentUser?.userMetadata?['account_type'];
                      final family = type == 'parent' || type == 'swimmer';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          family
                              ? 'You are not in a club yet. Open the invite '
                                    'link your coach sent, or find your club '
                                    'below.'
                              : 'You are not in a club yet. Open the invite '
                                    'link your coach sent, enter their code, or '
                                    'register your club or school.',
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (final row in rows)
                          Card(
                            child: ListTile(
                              onTap: () => _openClub(Membership.fromRow(row)),
                              leading: LogoOrIcon(
                                id: row['clubs']?['id'] as String? ?? '',
                                fallback: Icons.groups,
                              ),
                              title: Text(row['clubs']?['name'] ?? ''),
                              subtitle: Text(
                                clubRowSubtitle(
                                  _roleNames[row['role']] ?? row['role'] ?? '',
                                  row['person_name'] as String?,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (row['clubs']?['status'] == 'pending')
                                    const Chip(
                                      label: Text('Waiting for approval'),
                                    ),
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
              MyLinkRequestsCard(key: ValueKey('my-links-$_linkVersion')),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _enterCode,
                icon: const Icon(Icons.vpn_key),
                label: const Text('Enter an invite code'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _findMyChild,
                icon: const Icon(Icons.person_search),
                label: Text(
                  _db.auth.currentUser?.userMetadata?['account_type'] ==
                          'swimmer'
                      ? 'Find my club'
                      : "Find my child's club",
                ),
              ),
              if (!limited)
                // "Register a club or school" is for coaches and school
                // admins. People who signed up as a parent or swimmer never
                // see it (they can switch to a coach account if that was a
                // mistake).
                FutureBuilder<List<List<Map<String, dynamic>>>>(
                  future: Future.wait([_clubs, _schools]),
                  builder: (context, snapshot) {
                    final data = snapshot.data;
                    if (data == null) return const SizedBox.shrink();
                    final rows = data[0];
                    final type =
                        _db.auth.currentUser?.userMetadata?['account_type']
                            as String?;
                    final show = showRegisterClub(
                      accountType: type,
                      isCoachSomewhere: rows.any(
                        (r) =>
                            r['role'] == 'head_coach' ||
                            r['role'] == 'assistant_coach',
                      ),
                      isSchoolAdmin: data[1].isNotEmpty,
                      inAnyClub: rows.isNotEmpty,
                    );
                    if (show) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          onPressed: _register,
                          icon: const Icon(Icons.add_business),
                          label: const Text('Register a club or school'),
                        ),
                      );
                    }
                    if (rows.isEmpty && type != null) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton(
                          onPressed: _switchToCoach,
                          child: const Text(
                            'Are you a coach? Switch to a coach account',
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// For a parent who hasn't confirmed their email: each club's linked
/// children as summary cards that can't be opened.
class LockedChildren extends StatelessWidget {
  const LockedChildren({super.key, required this.clubs});
  final List<Membership> clubs;

  @override
  Widget build(BuildContext context) {
    if (clubs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'No swimmer is linked to your account yet. Open the invite link '
          "your coach sent, enter their code, or find your child's club "
          'below.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final c in clubs) _LockedClub(club: c)],
    );
  }
}

class _LockedClub extends StatefulWidget {
  const _LockedClub({required this.club});
  final Membership club;

  @override
  State<_LockedClub> createState() => _LockedClubState();
}

class _LockedClubState extends State<_LockedClub> {
  late Future<List<Swimmer>> _children = loadMyChildren(widget.club.clubId);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              LogoOrIcon(id: widget.club.clubId, fallback: Icons.groups),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.club.clubName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
        FutureBuilder<List<Swimmer>>(
          future: _children,
          builder: (context, snapshot) {
            final children = snapshot.data;
            if (children == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(
                  () => _children = loadMyChildren(widget.club.clubId),
                ),
              );
            }
            if (children.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No swimmer is linked to your account yet.'),
              );
            }
            return Column(
              children: [
                for (final s in children)
                  ChildSummaryCard(
                    swimmer: s,
                    clubId: widget.club.clubId,
                    margin: const EdgeInsets.only(top: 8),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
