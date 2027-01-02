import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';
import 'family_screen.dart';
import 'password_screens.dart';

// The admin page, for the app owner (superadmin) only: everyone with a
// login, the log of changes, and (once plans are switched on in the
// database) plans and refunds. The database refuses everyone else.

/// Someone with a SwimHQ login.
class AdminPerson {
  AdminPerson({
    required this.id,
    required this.name,
    required this.email,
    required this.signedUp,
    this.lastSignIn,
    this.isOwner = false,
    this.clubs = const [],
    this.schools = const [],
  });

  factory AdminPerson.fromRow(Map<String, dynamic> row) => AdminPerson(
    id: row['user_id'] as String,
    name: (row['full_name'] as String? ?? '').trim(),
    email: row['email'] as String? ?? '',
    signedUp: DateTime.parse(row['signed_up_at'] as String).toLocal(),
    lastSignIn: row['last_sign_in_at'] == null
        ? null
        : DateTime.parse(row['last_sign_in_at'] as String).toLocal(),
    isOwner: row['is_owner'] == true,
    clubs: [
      for (final c in row['clubs'] as List? ?? const [])
        Membership(
          clubId: c['id'] as String,
          clubName: c['name'] as String? ?? '',
          clubStatus: c['status'] as String? ?? 'approved',
          role: c['role'] as String? ?? '',
          canCreateGroups: false,
          canMoveSwimmers: false,
        ),
    ],
    schools: [for (final s in row['schools'] as List? ?? const []) '$s'],
  );

  final String id;
  final String name;
  final String email;
  final DateTime signedUp;

  /// When they last typed their password (the app keeps people signed in,
  /// so this isn't the last time they opened it). Null = never.
  final DateTime? lastSignIn;
  final bool isOwner;
  final List<Membership> clubs;
  final List<String> schools;

  String get title => name.isEmpty ? email : name;

  static const _roles = {
    'head_coach': 'Head coach',
    'assistant_coach': 'Coach',
    'swimmer': 'Swimmer',
    'parent': 'Parent',
  };

  /// "Head coach, Manila Marlins", one line for each club or school.
  List<String> get places => [
    if (isOwner) 'App owner',
    for (final s in schools) 'School admin, $s',
    for (final c in clubs) '${_roles[c.role] ?? c.role}, ${c.clubName}',
    if (!isOwner && schools.isEmpty && clubs.isEmpty) 'Not in a club',
  ];

  bool matches(String query) =>
      matchesSearch([name, email, ...places].join(' '), query);
}

enum PeopleOrder {
  name('A to Z'),
  newest('Newest'),
  lastSignIn('Last sign-in');

  const PeopleOrder(this.label);
  final String label;
}

/// [people] come A to Z from the database. People who never signed in go
/// last in [PeopleOrder.lastSignIn].
List<AdminPerson> sortPeople(List<AdminPerson> people, PeopleOrder order) {
  final never = DateTime(1970);
  return switch (order) {
    PeopleOrder.name => people,
    PeopleOrder.newest => [
      ...people,
    ]..sort((a, b) => b.signedUp.compareTo(a.signedUp)),
    PeopleOrder.lastSignIn => [
      ...people,
    ]..sort((a, b) => (b.lastSignIn ?? never).compareTo(a.lastSignIn ?? never)),
  };
}

const _changeWords = {
  'account_deleted': 'Account deleted',
  'admin_joined': 'School admin added',
  'admin_removed': 'School admin removed',
  'announcement_sent': 'School announcement sent',
  'club_added': 'Club added to a school',
  'club_approved': 'Club approved',
  'club_deleted': 'Club deleted',
  'club_joined': 'Club joined a school',
  'club_joined_school': 'Club joined a school',
  'club_left': 'Club left a school',
  'club_left_school': 'Club left a school',
  'club_plan_changed': 'Plan changed',
  'club_registered': 'Club registered',
  'club_status_changed': 'Club status changed',
  'coach_nickname_changed': 'Coach nickname changed',
  'coach_permissions_changed': 'Coach permissions changed',
  'coach_secretary_changed': 'Secretary role changed',
  'dues_fee_type_deleted': 'Fee deleted',
  'dues_fee_type_months': 'Fee months changed',
  'dues_fee_type_saved': 'Fee saved',
  'dues_hold_changed': 'Dues hold changed',
  'dues_inactive_changed': 'Inactive dates for dues changed',
  'swimmer_active_changed': 'Swimmer marked active or inactive',
  'inactive_rule_changed': 'Automatic inactive rule changed',
  'dues_marked_paid': 'Dues marked paid',
  'dues_marked_unpaid': 'Dues marked not paid',
  'dues_settings_changed': 'Dues settings changed',
  'dues_swimmer_fee_changed': "Swimmer's fee changed",
  'head_coach_transferred': 'Head coach changed',
  'join_link_made': 'Join link made',
  'join_link_turned_off': 'Join link turned off',
  'joined_with_link': 'Joined with a link',
  'link_request_approved': 'Family request approved',
  'link_request_declined': 'Family request declined',
  'main_school_changed': 'Main school changed',
  'parent_agreed': 'Parent agreed to records being kept',
  'parent_edited_swimmer': "Parent changed a child's details",
  'parent_unlinked': 'Parent unlinked',
  'password_reset_sent': 'Password reset sent',
  'record_swim_deleted': 'Hall of Fame time deleted',
  'refund_requested': 'Refund requested',
  'relay_changed': 'Relay changed',
  'relay_deleted': 'Relay deleted',
  'school_approved': 'School approved',
  'school_registered': 'School registered',
  'staff_title_changed': 'Staff title changed',
  'swimmer_deleted': 'Swimmer deleted',
  'swimmer_login_unlinked': 'Swimmer login unlinked',
  'swimmer_moved': 'Swimmer moved to another club',
  'swimmer_moved_in': 'Swimmer moved in',
  'swimmer_moved_out': 'Swimmer moved out',
  'swimmers_merged': 'Swimmers merged',
  'time_standard_added': 'Time standard added',
  'time_standard_deleted': 'Time standard deleted',
  'unofficial_time_deleted': 'Unofficial time deleted',
  'unofficial_time_made_official': 'Unofficial time made official',
};

/// A change in plain words. One the app doesn't know yet still reads
/// fairly well: "some_new_thing" is "Some new thing".
String changeLabel(String action) {
  final known = _changeWords[action];
  if (known != null) return known;
  final words = action.replaceAll('_', ' ').trim();
  return words.isEmpty
      ? 'Change'
      : '${words[0].toUpperCase()}${words.substring(1)}';
}

/// "26 Nov 2026, 7:05 PM".
String formatDateTime(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${formatDate(d)}, $hour:${d.minute.toString().padLeft(2, '0')} '
      '${d.hour < 12 ? 'AM' : 'PM'}';
}

String _money(num cents, String currency) => currency == 'PHP'
    ? formatMoney(cents / 100, currency)
    : '$currency ${cents / 100}';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  /// What the database says about plans; null while they're switched off.
  Map<String, dynamic>? _plans;

  @override
  void initState() {
    super.initState();
    _loadPlans();
  }

  Future<void> _loadPlans() async {
    try {
      final plans = Map<String, dynamic>.from(await db.rpc('admin_plans'));
      if (mounted) setState(() => _plans = plans['on'] == true ? plans : null);
    } catch (_) {
      // No plans to show; the other tabs say what is wrong, if anything.
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = _plans;
    return DefaultTabController(
      key: ValueKey(plans != null),
      length: plans == null ? 2 : 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin page'),
          actions: const [TopBarEnd()],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'People'),
              const Tab(text: 'Changes'),
              if (plans != null) const Tab(text: 'Plans'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            const _PeopleTab(),
            const _ChangesTab(),
            if (plans != null) _PlansTab(plans: plans, onChanged: _loadPlans),
          ],
        ),
      ),
    );
  }
}

/// Keeps lists easy to read on a wide screen.
Widget _page(Widget child) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 760),
    child: child,
  ),
);

/// The database update for this page hasn't been run yet.
Object? _explain(Object? error) =>
    error is PostgrestException && error.code == 'PGRST202'
    ? const PostgrestException(
        message:
            'The admin page needs its database update first. In Supabase, '
            'run the SQL file that ends in admin_page.sql.',
      )
    : error;

// ---------- People ----------

class _PeopleTab extends StatefulWidget {
  const _PeopleTab();

  @override
  State<_PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends State<_PeopleTab>
    with AutomaticKeepAliveClientMixin {
  late Future<List<AdminPerson>> _people = _load();
  String _query = '';
  PeopleOrder _order = PeopleOrder.name;

  @override
  bool get wantKeepAlive => true;

  Future<List<AdminPerson>> _load() async => [
    for (final r in await rpcAllRows('admin_people')) AdminPerson.fromRow(r),
  ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<AdminPerson>>(
      future: _people,
      builder: (context, snapshot) {
        final all = snapshot.data;
        if (all == null) {
          return LoadState(
            error: _explain(snapshot.error),
            onRetry: () => setState(() => _people = _load()),
          );
        }
        final people = sortPeople([
          for (final p in all)
            if (p.matches(_query)) p,
        ], _order);
        return _page(
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Find by name, email or club',
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final o in PeopleOrder.values)
                            ChoiceChip(
                              label: Text(o.label),
                              selected: _order == o,
                              onSelected: (_) => setState(() => _order = o),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      people.length == all.length
                          ? '${all.length} people'
                          : '${people.length} of ${all.length}',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: people.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Nobody found.'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: people.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) => _tile(people[i]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(AdminPerson p) => ListTile(
    title: Text(p.title),
    subtitle: Text(
      [
        p.places.join('  ·  '),
        'Signed up ${formatDate(p.signedUp)}  ·  Last sign-in: '
            '${p.lastSignIn == null ? 'never' : timeAgo(p.lastSignIn!)}',
      ].join('\n'),
    ),
    isThreeLine: true,
    trailing: const Icon(Icons.chevron_right),
    onTap: () => showDialog<void>(
      context: context,
      builder: (_) => _PersonDialog(person: p),
    ),
  );
}

/// One person: their details, a password email, and their screens.
class _PersonDialog extends StatefulWidget {
  const _PersonDialog({required this.person});
  final AdminPerson person;

  @override
  State<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends State<_PersonDialog> {
  AdminPerson get p => widget.person;
  bool _busy = false;
  String? _message;

  Future<void> _reset() async {
    final yes = await confirm(
      context,
      title: 'Send a password reset?',
      message:
          'SwimHQ emails ${p.email} a link to choose a new password. '
          'Their old password keeps working until they use it.',
      yes: 'Send',
    );
    if (!yes || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final problem = await sendPasswordEmail(p.email);
    if (problem == null) {
      try {
        await db.rpc('admin_log_password_reset', params: {'p_user_id': p.id});
      } catch (_) {
        // The email is on its way; only the line in the log is missing.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message =
          problem ??
          'Sent to ${p.email}. If it doesn\'t arrive, ask them to look in '
              'Spam.';
    });
  }

  /// Opens the parent's or swimmer's own screens, read-only, like
  /// "View as" on the All clubs page.
  Future<void> _view(Membership club) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    List<Swimmer> swimmers = const [];
    String? problem;
    try {
      var query = db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', club.clubId);
      if (club.role == 'parent') {
        final links = await db
            .from('parent_links')
            .select('swimmer_id')
            .eq('club_id', club.clubId)
            .eq('parent_user_id', p.id);
        query = query.inFilter('id', [for (final l in links) l['swimmer_id']]);
      } else {
        query = query.eq('user_id', p.id);
      }
      swimmers = [for (final r in await query) Swimmer.fromRow(r)]
        ..sort(compareSwimmers);
      if (swimmers.isEmpty) {
        problem = 'No swimmer is linked to this login in ${club.clubName}.';
      }
    } catch (_) {
      problem = 'Could not open their screens. Check your connection.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = problem;
    });
    if (problem != null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FamilyScreen(
          club: club,
          previewSwimmers: swimmers,
          previewName: '${p.title} (${club.role})',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final families = [
      for (final c in p.clubs)
        if (c.role == 'parent' || c.role == 'swimmer') c,
    ];
    return AlertDialog(
      title: Text(p.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(p.email),
              const SizedBox(height: 8),
              for (final line in p.places) Text(line),
              const SizedBox(height: 8),
              Text('Signed up: ${formatDateTime(p.signedUp)}'),
              Text(
                'Last sign-in: '
                '${p.lastSignIn == null ? 'never' : formatDateTime(p.lastSignIn!)}',
              ),
              const SizedBox(height: 4),
              Text(
                'SwimHQ keeps people signed in, so they may have used it '
                'since then.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _busy || p.email.isEmpty ? null : _reset,
                icon: const Icon(Icons.lock_reset),
                label: const Text('Send a password reset'),
              ),
              for (final c in families) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _view(c),
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(
                    'See what they see as a ${c.role}'
                    '${families.length > 1 ? ', ${c.clubName}' : ''}',
                  ),
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: 12),
                Text(_message!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// ---------- Changes ----------

class _ChangesTab extends StatefulWidget {
  const _ChangesTab();

  @override
  State<_ChangesTab> createState() => _ChangesTabState();
}

class _ChangesTabState extends State<_ChangesTab>
    with AutomaticKeepAliveClientMixin {
  static const _pageSize = 50;

  final _rows = <Map<String, dynamic>>[];
  DateTime _until = DateTime.now();
  bool _mine = false;
  bool _loading = false;
  bool _more = true;
  Object? _error;

  /// Goes up when the list starts over, so a late answer is ignored.
  int _version = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _restart(bool mine) {
    _version++;
    _rows.clear();
    _mine = mine;
    _until = DateTime.now();
    _more = true;
    _loading = false;
    _next();
  }

  Future<void> _next() async {
    if (_loading) return;
    final version = _version;
    setState(() {
      _loading = true;
      _error = null;
    });
    List<Map<String, dynamic>> page = const [];
    Object? error;
    try {
      page = List<Map<String, dynamic>>.from(
        await db.rpc(
          'admin_changes',
          params: {
            'p_until': _until.toUtc().toIso8601String(),
            'p_mine': _mine,
            'p_offset': _rows.length,
            'p_limit': _pageSize,
          },
        ),
      );
    } catch (e) {
      error = e;
    }
    if (!mounted || version != _version) return;
    setState(() {
      _loading = false;
      _error = error;
      _rows.addAll(page);
      _more = error != null || page.length == _pageSize;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _page(
      ListView.separated(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: _rows.length + 2,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == 0) return _top();
          if (i <= _rows.length) return _tile(_rows[i - 1]);
          return _bottom();
        },
      ),
    );
  }

  Widget _top() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Everyone'),
              selected: !_mine,
              onSelected: (_) => _restart(false),
            ),
            ChoiceChip(
              label: const Text('Only mine'),
              selected: _mine,
              onSelected: (_) => _restart(true),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Important changes only. Marking attendance and typing in times '
          'are not listed.',
        ),
      ],
    ),
  );

  Widget _tile(Map<String, dynamic> r) {
    final about = r['about'] as String?;
    final who = r['by_me'] == true
        ? 'You'
        : r['actor'] as String? ?? 'Deleted account or automatic';
    return ListTile(
      title: Text(
        [
          changeLabel(r['action'] as String? ?? ''),
          if (about != null && about.isNotEmpty) about,
        ].join(': '),
      ),
      subtitle: Text(
        [
          [who, ?r['place'] as String?].join('  ·  '),
          formatDateTime(DateTime.parse(r['happened_at'] as String).toLocal()),
        ].join('\n'),
      ),
      isThreeLine: true,
    );
  }

  Widget _bottom() {
    if (_loading || _error != null) {
      return LoadState(error: _explain(_error), onRetry: _next);
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: _more
            ? OutlinedButton(
                onPressed: _next,
                child: const Text('Show older changes'),
              )
            : Text(_rows.isEmpty ? 'No changes yet.' : 'That is everything.'),
      ),
    );
  }
}

// ---------- Plans (only once they are switched on) ----------

class _PlansTab extends StatelessWidget {
  const _PlansTab({required this.plans, required this.onChanged});
  final Map<String, dynamic> plans;
  final Future<void> Function() onChanged;

  Future<void> _setPlan(
    BuildContext context,
    Map<String, dynamic> club,
    String plan,
  ) async {
    final yes = await confirm(
      context,
      title: 'Change the plan?',
      message: '${club['name']} goes to the $plan plan.',
      yes: 'Change',
    );
    if (!yes || !context.mounted) return;
    final done = await runAction(
      context,
      () => db.rpc(
        'admin_set_club_plan',
        params: {'p_club_id': club['id'], 'p_plan': plan},
      ),
      done: '${club['name']} is on the $plan plan.',
    );
    if (done) await onChanged();
  }

  Future<void> _refund(BuildContext context, Map<String, dynamic> pay) async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _RefundDialog(payment: pay),
    );
    if (done == true) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final clubs = List<Map<String, dynamic>>.from(plans['clubs'] ?? const []);
    final payments = List<Map<String, dynamic>>.from(
      plans['payments'] ?? const [],
    );
    final heading = Theme.of(context).textTheme.titleMedium;
    return _page(
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Plans', style: heading),
          for (final c in clubs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${c['name']}'),
              trailing: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'free', label: Text('Free')),
                  ButtonSegment(value: 'paid', label: Text('Paid')),
                ],
                selected: {'${c['plan']}'},
                onSelectionChanged: (s) => _setPlan(context, c, s.first),
              ),
            ),
          const SizedBox(height: 16),
          Text('Payments', style: heading),
          if (payments.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No payments yet.'),
            ),
          for (final p in payments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${p['club']}: '
                '${_money(p['amount_cents'] as num, '${p['currency']}')}',
              ),
              subtitle: Text(
                [
                  formatDate(DateTime.parse('${p['paid_at']}').toLocal()),
                  if ((p['refund_cents'] as num) > 0)
                    'Refund asked: '
                        '${_money(p['refund_cents'] as num, '${p['currency']}')}',
                ].join('  ·  '),
              ),
              trailing: (p['refund_cents'] as num) < (p['amount_cents'] as num)
                  ? OutlinedButton(
                      onPressed: () => _refund(context, p),
                      child: const Text('Refund'),
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

class _RefundDialog extends StatefulWidget {
  const _RefundDialog({required this.payment});
  final Map<String, dynamic> payment;

  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  late final int _left =
      (widget.payment['amount_cents'] as num).toInt() -
      (widget.payment['refund_cents'] as num).toInt();
  late final _amount = TextEditingController(
    text: (_left / 100).toStringAsFixed(2),
  );
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final amount = parseMoney(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Type how much to give back.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await db.rpc(
        'admin_request_refund',
        params: {
          'p_payment_id': widget.payment['id'],
          'p_amount_cents': (amount * 100).round(),
          'p_reason': _reason.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is PostgrestException
            ? e.message
            : 'Something went wrong. Look at the payment before trying again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Refund ${widget.payment['club']}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount (${widget.payment['currency']})',
          ),
        ),
        TextField(
          controller: _reason,
          maxLength: 500,
          decoration: InputDecoration(labelText: 'Reason', errorText: _error),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _send,
        child: const Text('Ask for refund'),
      ),
    ],
  );
}
