import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart';
import '../widgets/group_coaches.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_events.dart';
import '../widgets/swimmer_schedule.dart';
import '../widgets/upcoming_birthdays.dart';
import 'swimmer_form.dart';

/// What a swimmer or parent sees when they open their club.
///
/// A swimmer sees their own page straight away ([SwimmerDetails]).
/// A parent sees one short card per child (next training, attendance and
/// next meet) and taps a card to open that child's full page, where the
/// best times are.
class FamilyScreen extends StatefulWidget {
  const FamilyScreen({super.key, required this.club});
  final Membership club;

  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  late Future<List<Swimmer>> _swimmers = _load();
  int _version = 0;

  bool get _isSwimmer => widget.club.role == 'swimmer';

  // Shows the club's logo in the top right while the club is open.
  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.club.clubId);
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    super.dispose();
  }

  /// The swimmer's own record, or a parent's linked children.
  Future<List<Swimmer>> _load() async {
    final me = db.auth.currentUser!.id;
    final clubId = widget.club.clubId;
    List<dynamic> rows;
    if (_isSwimmer) {
      rows = await db
          .from('swimmers')
          .select('$swimmerColumns, status')
          .eq('club_id', clubId)
          .eq('user_id', me);
    } else {
      final links = await db
          .from('parent_links')
          .select('swimmer_id')
          .eq('club_id', clubId)
          .eq('parent_user_id', me);
      final ids = [for (final l in links) l['swimmer_id'] as String];
      rows = ids.isEmpty
          ? []
          : await db
                .from('swimmers')
                .select('$swimmerColumns, status')
                .inFilter('id', ids)
                .order('first_name');
    }
    return [for (final r in rows) Swimmer.fromRow(r)];
  }

  void _refresh() => setState(() {
    _swimmers = _load();
    _version++;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.club.clubName),
        actions: const [NotificationBell(), ClubLogoBadge()],
      ),
      body: FutureBuilder<List<Swimmer>>(
        future: _swimmers,
        builder: (context, snapshot) {
          final swimmers = snapshot.data;
          if (swimmers == null) {
            return LoadState(error: snapshot.error, onRetry: _refresh);
          }
          if (swimmers.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No swimmer is linked to your account yet.'),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: _isSwimmer
                ? SwimmerDetails(
                    key: ValueKey('me-$_version'),
                    swimmer: swimmers.first,
                    club: widget.club,
                    ownPage: true,
                  )
                : ListView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    children: [
                      for (final s in swimmers)
                        ChildCard(
                          key: ValueKey('card-${s.id}-$_version'),
                          swimmer: s,
                          onTap: () => Navigator.of(context)
                              .push(
                                MaterialPageRoute(
                                  builder: (_) => ChildProfileScreen(
                                    club: widget.club,
                                    swimmer: s,
                                  ),
                                ),
                              )
                              .then((_) {
                                if (mounted) _refresh();
                              }),
                        ),
                      const SizedBox(height: 20),
                      ClubBoards(
                        key: ValueKey('boards-$_version'),
                        club: widget.club,
                        showRankings: false,
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// A parent's view of one child: everything about them, including their
/// best times. Opened by tapping the child's card on the home screen.
class ChildProfileScreen extends StatefulWidget {
  const ChildProfileScreen({
    super.key,
    required this.club,
    required this.swimmer,
  });
  final Membership club;
  final Swimmer swimmer;

  @override
  State<ChildProfileScreen> createState() => _ChildProfileScreenState();
}

class _ChildProfileScreenState extends State<ChildProfileScreen> {
  int _version = 0;
  late Swimmer _swimmer = widget.swimmer;

  /// Parents can fix their child's name and birthday (not gender). The
  /// change is logged so the coaches can see it.
  Future<void> _edit() async {
    final s = _swimmer;
    final form = await showSwimmerForm(
      context,
      swimmer: s,
      canChangeGender: false,
    );
    if (form == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'update_child_details',
        params: {
          'p_swimmer_id': s.id,
          'p_first_name': form.firstName,
          'p_last_name': form.lastName,
          'p_birth_date': dbDate(form.birthDate),
        },
      ),
      done: 'Details saved.',
    );
    if (!ok || !mounted) return;
    final row = await db
        .from('swimmers')
        .select('$swimmerColumns, status')
        .eq('id', s.id)
        .maybeSingle();
    if (!mounted) return;
    setState(() {
      if (row != null) _swimmer = Swimmer.fromRow(row);
      _version++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final swimmer = _swimmer;
    return Scaffold(
      appBar: AppBar(
        title: Text(swimmer.fullName),
        actions: [
          if (widget.club.role == 'parent' && swimmer.active)
            TextButton.icon(
              onPressed: _edit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit details'),
            ),
          const ClubLogoBadge(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _version++),
        child: SwimmerDetails(
          key: ValueKey('child-$_version'),
          swimmer: swimmer,
          club: widget.club,
          ownPage: false,
        ),
      ),
    );
  }
}

/// What the child's card loads: the next session, this season's marks and
/// the next meet.
class _CardData {
  _CardData(this.next, this.attendance, this.meet, this.dues);
  final ScheduleEntry? next;
  final AttendanceSummary attendance;
  final ClubEvent? meet;

  /// This month's dues, or null when the club doesn't track dues.
  final ChildDues? dues;
}

/// This month's dues for a parent's child, or null when the club has no
/// monthly fee (or the dues SQL update hasn't been run yet).
Future<ChildDues?> _loadDues(String swimmerId) async {
  try {
    final rows = await db.rpc(
      'child_dues_status',
      params: {'p_swimmer_id': swimmerId},
    );
    final list = rows as List;
    return list.isEmpty
        ? null
        : ChildDues.fromRow(Map<String, dynamic>.from(list.first));
  } catch (_) {
    return null;
  }
}

/// One child on a parent's home screen: name, next training, attendance
/// this season ("84%  ·  5 / 6 training days attended") and the next meet.
class ChildCard extends StatefulWidget {
  const ChildCard({super.key, required this.swimmer, required this.onTap});
  final Swimmer swimmer;
  final VoidCallback onTap;

  @override
  State<ChildCard> createState() => _ChildCardState();
}

class _ChildCardState extends State<ChildCard> {
  late Future<_CardData>? _data = widget.swimmer.active ? _load() : null;

  Future<_CardData> _load() async {
    final id = widget.swimmer.id;
    final today = dateOnly();
    final results = await Future.wait<dynamic>([
      db.rpc(
        'swimmer_schedule',
        params: {
          'p_swimmer_id': id,
          'p_from': dbDate(today),
          'p_to': dbDate(today.add(const Duration(days: 13))),
        },
      ),
      db.rpc(
        'swimmer_attendance',
        params: {
          'p_swimmer_id': id,
          'p_from': dbDate(DateTime(today.year, 1, 1)),
          'p_to': dbDate(today),
        },
      ),
      db.rpc(
        'swimmer_events',
        params: {
          'p_swimmer_id': id,
          'p_from': dbDate(today),
          'p_to': dbDate(today.add(const Duration(days: 183))),
        },
      ),
      _loadDues(id),
    ]);
    final schedule =
        [for (final r in results[0] as List) ScheduleEntry.fromRow(r)]..sort(
          byDayThenStart((e) => e.date.millisecondsSinceEpoch, (e) => e.start),
        );
    final marks = [
      for (final r in results[1] as List) AttendanceRecord.fromRow(r),
    ];
    final meets =
        ([for (final r in results[2] as List) ClubEvent.fromRow(r)]..sort(
              byDayThenStart(
                (e) => e.startDate.millisecondsSinceEpoch,
                (e) => e.start,
              ),
            ))
            .where((e) => e.kind == 'meet');
    return _CardData(
      nextSession(schedule),
      AttendanceSummary(marks.map((m) => m.status)),
      meets.isEmpty ? null : meets.first,
      results[3] as ChildDues?,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.swimmer.fullName,
                      style: text.titleLarge,
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 4),
              if (_data == null)
                const Padding(
                  padding: EdgeInsets.only(top: 4, right: 8),
                  child: Text(
                    'Has left the club. Tap to see their best times.',
                  ),
                )
              else
                FutureBuilder<_CardData>(
                  future: _data,
                  builder: (context, snapshot) {
                    final d = snapshot.data;
                    if (d == null) {
                      return LoadState(
                        error: snapshot.error,
                        onRetry: () => setState(() => _data = _load()),
                      );
                    }
                    return _details(context, d);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _details(BuildContext context, _CardData d) {
    final next = d.next;
    final meet = d.meet;
    final a = d.attendance;
    final dues = d.dues;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dues != null)
          _InfoRow(
            icon: dues.paid
                ? Icons.check_circle_outline
                : Icons.payments_outlined,
            label: 'Monthly dues',
            value: dues.line(DateTime.now()),
            warn: dues.overdue(DateTime.now()),
          ),
        _InfoRow(
          icon: Icons.pool,
          label: 'Next training',
          value: next == null
              ? 'None in the next 2 weeks'
              : [
                  formatDayShort(next.date),
                  timeRange(next.start!, next.end!),
                  if (next.label != null) next.label!,
                ].join('  ·  '),
        ),
        _InfoRow(
          icon: Icons.fact_check_outlined,
          label: 'Attendance this season',
          value: a.percent == null
              ? 'No attendance taken yet'
              : '${a.percent}%  ·  ${attendedLine(a)}',
        ),
        _InfoRow(
          icon: Icons.emoji_events_outlined,
          label: 'Upcoming meet',
          value: meet == null
              ? 'No meet coming up'
              : [
                  meet.title,
                  eventWhen(meet),
                  if (meet.venue != null) meet.venue!,
                ].join('  ·  '),
        ),
      ],
    );
  }
}

/// A small icon, a grey label and the value under it.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.warn = false,
  });
  final IconData icon;
  final String label;
  final String value;

  /// Shows the value in red (overdue dues).
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, right: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelMedium),
                Text(
                  value,
                  style: warn
                      ? theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        )
                      : theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything about one swimmer: group and coaches, upcoming events,
/// next training, recent attendance, upcoming events (with the club's
/// birthdays next to them) and personal bests. A swimmer sees this as
/// their home page ([ownPage]), with the Hall of Fame, Team Rankings and
/// Leaderboards cards; a parent sees it after tapping a child.
class SwimmerDetails extends StatelessWidget {
  const SwimmerDetails({
    super.key,
    required this.swimmer,
    required this.club,
    required this.ownPage,
  });
  final Swimmer swimmer;
  final Membership club;
  final bool ownPage;

  @override
  Widget build(BuildContext context) {
    final chosen = swimmer;
    final title = Theme.of(context).textTheme.titleMedium;
    final whose = ownPage ? 'Your' : '${chosen.firstName}\'s';
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (!chosen.active) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              ownPage
                  ? 'You have left this club. You can still see your own '
                        'times and personal bests here.'
                  : '${chosen.firstName} has left this club. You can still '
                        'see their times and personal bests here.',
            ),
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Text('$whose personal bests', style: title),
          ),
          SwimmerBests(swimmer: chosen, club: club),
        ] else ...[
          _GroupCard(clubId: club.clubId, groupId: chosen.currentGroupId),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('$whose next training', style: title),
          ),
          SwimmerSchedule(swimmerId: chosen.id, nextOnly: true),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('$whose attendance', style: title),
          ),
          SwimmerAttendance(swimmerId: chosen.id, recentDays: 3),
          const Divider(height: 32),
          // Upcoming events next to the club's birthdays on wide screens.
          // Parents only see their own children in the swimmer list, so
          // birthdays are on the swimmer's own page only.
          SideBySide(
            left: _box(
              context,
              'Upcoming events',
              SwimmerEvents(swimmerId: chosen.id, limit: 3),
            ),
            right: ownPage ? ClubBirthdays(clubId: club.clubId) : null,
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Text('$whose personal bests', style: title),
          ),
          SwimmerBests(swimmer: chosen, club: club),
          // Swimmers: Hall of Fame, Team Rankings and Leaderboards
          // cards on their home page. Parents see them on their home
          // screen, under the children's cards.
          if (ownPage) ...[const Divider(height: 32), ClubBoards(club: club)],
        ],
      ],
    );
  }
}

/// An outlined card with a heading, matching the birthdays card.
Widget _box(BuildContext context, String heading, Widget child) => Card(
  margin: EdgeInsets.zero,
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(heading, style: Theme.of(context).textTheme.titleMedium),
        ),
        child,
      ],
    ),
  ),
);

/// The swimmer's current group and who is in charge of it, like
/// "Seniors" / "Coaches in charge: Coach Miguel and Coach Jhazee".
class _GroupCard extends StatefulWidget {
  const _GroupCard({required this.clubId, required this.groupId});
  final String clubId;
  final String? groupId;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  late final Future<String?> _name = _load();

  Future<String?> _load() async {
    final id = widget.groupId;
    if (id == null) return null;
    final row = await db
        .from('groups')
        .select('name')
        .eq('id', id)
        .maybeSingle();
    return row?['name'] as String?;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.groupId;
    if (id == null) {
      return const ListTile(
        leading: Icon(Icons.groups_outlined),
        title: Text('No group yet'),
      );
    }
    return FutureBuilder<String?>(
      future: _name,
      builder: (context, snapshot) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: GroupCoachesTile(
          groupId: id,
          groupName: snapshot.data ?? 'Your group',
        ),
      ),
    );
  }
}
