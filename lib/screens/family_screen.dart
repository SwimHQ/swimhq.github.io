import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../club_logo/club_logo.dart';
import '../dues.dart';
import '../legal.dart';
import '../logic.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/meet_files.dart';
import '../widgets/child_summary_card.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart';
import '../widgets/group_coaches.dart';
import '../widgets/improvement_card.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_events.dart';
import '../widgets/swimmer_schedule.dart';
import '../widgets/upcoming_birthdays.dart';
import 'invite_dialog.dart';
import 'swimmer_form.dart';

/// What a swimmer or parent sees when they open their club.
///
/// A swimmer sees their own page straight away ([SwimmerDetails]), with
/// their name at the top. A parent sees their child's full page straight
/// away too: name and details, attendance, events and best times. With
/// more than one child, a Summary tab comes first with one card per child
/// ([ChildSummaryCard]), then each child gets a tab with their first name.
///
/// The app owner can open this screen as a read-only preview ("View as"):
/// [previewSwimmers] are then the swimmer (or the parent's children) to
/// show, [previewName] says whose view it is, a banner with an Exit button
/// sits on top, and nothing can be changed.
class FamilyScreen extends StatefulWidget {
  const FamilyScreen({
    super.key,
    required this.club,
    this.previewSwimmers,
    this.previewName,
  });
  final Membership club;
  final List<Swimmer>? previewSwimmers;
  final String? previewName;

  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  late Future<List<Swimmer>> _swimmers = _load();
  int _version = 0;

  bool get _isSwimmer => widget.club.role == 'swimmer';
  bool get _preview => widget.previewSwimmers != null;

  // Shows the club's logo in the top right while the club is open.
  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.club.clubId);
    if (_preview) PreviewMode.enter();
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    if (_preview) PreviewMode.leave();
    super.dispose();
  }

  /// The swimmer's own record, or a parent's linked children.
  Future<List<Swimmer>> _load() async {
    final preview = widget.previewSwimmers;
    if (preview != null) return preview;
    final clubId = widget.club.clubId;
    if (!_isSwimmer) return loadMyChildren(clubId);
    final rows = await db
        .from('swimmers')
        .select('$swimmerColumns, status')
        .eq('club_id', clubId)
        .eq('user_id', db.auth.currentUser!.id);
    return [for (final r in rows) Swimmer.fromRow(r)];
  }

  void _refresh() => setState(() {
    _swimmers = _load();
    _version++;
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Swimmer>>(
      future: _swimmers,
      builder: (context, snapshot) {
        final swimmers = snapshot.data;
        Widget body;
        PreferredSizeWidget? tabs;
        if (swimmers == null) {
          body = LoadState(error: snapshot.error, onRetry: _refresh);
        } else if (swimmers.isEmpty) {
          body = const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No swimmer is linked to your account yet.'),
          );
        } else if (_isSwimmer) {
          body = RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: SwimmerDetails(
              key: ValueKey('me-$_version'),
              swimmer: swimmers.first,
              club: widget.club,
              ownPage: true,
            ),
          );
        } else if (swimmers.length == 1) {
          body = ChildPage(
            key: ValueKey('child-${swimmers.first.id}-$_version'),
            club: widget.club,
            swimmer: swimmers.first,
            preview: _preview,
          );
        } else {
          // First tab: one summary card per child. Then each child's page.
          tabs = TabBar(
            isScrollable: true,
            tabs: [
              const Tab(text: 'Summary'),
              for (final s in swimmers) Tab(text: s.firstName),
            ],
          );
          body = TabBarView(
            children: [
              Builder(
                builder: (context) => RefreshIndicator(
                  onRefresh: () async => _refresh(),
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final (i, s) in swimmers.indexed)
                        ChildSummaryCard(
                          key: ValueKey('summary-${s.id}-$_version'),
                          swimmer: s,
                          onTap: () =>
                              DefaultTabController.of(context).animateTo(i + 1),
                        ),
                    ],
                  ),
                ),
              ),
              for (final s in swimmers)
                ChildPage(
                  key: ValueKey('child-${s.id}-$_version'),
                  club: widget.club,
                  swimmer: s,
                  preview: _preview,
                ),
            ],
          );
        }
        final page = Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Text(widget.club.clubName),
            // The bell would show the app owner's own alerts, not theirs.
            actions: _preview
                ? const [TopBarEnd()]
                : const [NotificationBell(), TopBarEnd()],
            bottom: tabs,
          ),
          body: PageWidth(
            child: _preview
                ? Column(
                    children: [
                      PreviewBanner(name: widget.previewName ?? ''),
                      Expanded(child: body),
                    ],
                  )
                : body,
          ),
        );
        return tabs == null
            ? page
            : DefaultTabController(length: swimmers!.length + 1, child: page);
      },
    );
  }
}

/// The signed-in parent's children in a club, by first name.
Future<List<Swimmer>> loadMyChildren(String clubId) async {
  final links = await db
      .from('parent_links')
      .select('swimmer_id')
      .eq('club_id', clubId)
      .eq('parent_user_id', db.auth.currentUser!.id);
  final ids = [for (final l in links) l['swimmer_id'] as String];
  if (ids.isEmpty) return [];
  final rows = await db
      .from('swimmers')
      .select('$swimmerColumns, status')
      .inFilter('id', ids)
      .order('first_name');
  return [for (final r in rows) Swimmer.fromRow(r)];
}

/// A parent's view of one child: name and details at the top (with an
/// Edit button), then everything about them, including their best times.
/// The Hall of Fame and Leaderboards cards are at the bottom.
class ChildPage extends StatefulWidget {
  const ChildPage({
    super.key,
    required this.club,
    required this.swimmer,
    this.preview = false,
  });
  final Membership club;
  final Swimmer swimmer;

  /// The app owner's read-only "View as" preview: no Edit or login-link
  /// buttons, and no dues line (only the real parent can read it).
  final bool preview;

  @override
  State<ChildPage> createState() => _ChildPageState();
}

class _ChildPageState extends State<ChildPage>
    with AutomaticKeepAliveClientMixin {
  int _version = 0;
  late Swimmer _swimmer = widget.swimmer;

  // Keeps each child's tab loaded when switching between children.
  @override
  bool get wantKeepAlive => true;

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

  /// A parent makes a one-time login link for their own child. For
  /// children under [ownLoginAge] this is the only way to get a login.
  Future<void> _makeLogin() async {
    final s = _swimmer;
    await createAndShowInvite(
      context,
      clubId: widget.club.clubId,
      role: 'swimmer',
      swimmerId: s.id,
      forWhom: s.fullName,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final swimmer = _swimmer;
    final canEdit =
        widget.club.role == 'parent' && swimmer.active && !widget.preview;
    return RefreshIndicator(
      onRefresh: () async => setState(() => _version++),
      child: SwimmerDetails(
        key: ValueKey('child-$_version'),
        swimmer: swimmer,
        club: widget.club,
        ownPage: false,
        headerAction: canEdit
            ? TextButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit details'),
              )
            : null,
        underHeader: canEdit
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DuesLine(swimmerId: swimmer.id),
                  if (!swimmer.hasLogin)
                    ListTile(
                      leading: const Icon(Icons.no_accounts_outlined),
                      title: Text('${swimmer.firstName} has no login yet'),
                      subtitle: Text(
                        ageOn(swimmer.birthDate) < ownLoginAge
                            ? 'Children under $ownLoginAge get their login '
                                  'from a parent. Make a one-time link for '
                                  '${swimmer.firstName} to sign up with.'
                            : 'Make a one-time link for '
                                  '${swimmer.firstName} to sign up with.',
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: _makeLogin,
                        child: const Text('Make login link'),
                      ),
                    ),
                ],
              )
            : null,
        footer: ClubBoards(club: widget.club, showRankings: false),
      ),
    );
  }
}

/// The strip on top of the app owner's "View as" preview: whose view it
/// is, that nothing can be changed, and an Exit button.
class PreviewBanner extends StatelessWidget {
  const PreviewBanner({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.tertiaryContainer,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                color: scheme.onTertiaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Preview: you are seeing what $name sees. '
                  'Nothing can be changed here.',
                  style: TextStyle(color: scheme.onTertiaryContainer),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
                label: const Text('Exit'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// This month's dues for a parent's child: "Paid for December" or
/// "₱3,000 due Sat 5 Dec" (red when overdue). Shows nothing when the club
/// doesn't track dues (or the dues SQL update hasn't been run yet).
class _DuesLine extends StatefulWidget {
  const _DuesLine({required this.swimmerId});
  final String swimmerId;

  @override
  State<_DuesLine> createState() => _DuesLineState();
}

class _DuesLineState extends State<_DuesLine> {
  late final Future<ChildDues?> _dues = _load();

  Future<ChildDues?> _load() async {
    try {
      final rows = await db.rpc(
        'child_dues_status',
        params: {'p_swimmer_id': widget.swimmerId},
      );
      final list = rows as List;
      return list.isEmpty
          ? null
          : ChildDues.fromRow(Map<String, dynamic>.from(list.first));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ChildDues?>(
      future: _dues,
      builder: (context, snapshot) {
        final dues = snapshot.data;
        if (dues == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final now = DateTime.now();
        final warn = dues.overdue(now);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Icon(
                dues.paid || dues.free
                    ? Icons.check_circle_outline
                    : Icons.payments_outlined,
                size: 20,
                color: warn
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Monthly dues: ${dues.line(now)}',
                  style: warn
                      ? theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        )
                      : theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The swimmer's name and details at the top of their page.
class _NameHeader extends StatelessWidget {
  const _NameHeader({required this.swimmer, this.action});
  final Swimmer swimmer;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(swimmer.fullName, style: text.headlineSmall),
        const SizedBox(height: 2),
        Text(swimmerDetailsLine(swimmer), style: text.bodyMedium),
      ],
    );
    // Their event, heat and lane at the next meet: next to the name on
    // wide screens, under it on phones.
    final meet = swimmer.active ? MeetSwimsCard(swimmerId: swimmer.id) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 640;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: name),
                  if (wide && meet != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, right: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: meet,
                      ),
                    ),
                  ?action,
                ],
              ),
              if (!wide && meet != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: meet,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Everything about one swimmer: group and coaches, upcoming events,
/// next training, recent attendance, upcoming events (with the club's
/// birthdays next to them) and personal bests. A swimmer sees this as
/// their home page ([ownPage]), with the Hall of Fame, Team Rankings and
/// Leaderboards cards; a parent sees it for each child ([ChildPage]).
class SwimmerDetails extends StatelessWidget {
  const SwimmerDetails({
    super.key,
    required this.swimmer,
    required this.club,
    required this.ownPage,
    this.headerAction,
    this.underHeader,
    this.footer,
  });
  final Swimmer swimmer;
  final Membership club;
  final bool ownPage;

  /// Shown next to the name at the top, like a parent's Edit button.
  final Widget? headerAction;

  /// Shown just under the name, like a parent's monthly dues line.
  final Widget? underHeader;

  /// Shown at the very bottom, like the parent's Hall of Fame cards.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final chosen = swimmer;
    final title = Theme.of(context).textTheme.titleMedium;
    final whose = ownPage ? 'Your' : '${chosen.firstName}\'s';
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _NameHeader(swimmer: chosen, action: headerAction),
        ?underHeader,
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
          SwimmerBests(
            swimmer: chosen,
            club: club,
            title: '$whose personal bests',
            titlePadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          ),
        ] else ...[
          _GroupCard(clubId: club.clubId, groupId: chosen.currentGroupId),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('$whose next training', style: title),
          ),
          SwimmerSchedule(swimmerId: chosen.id, nextOnly: true),
          const Divider(height: 32),
          // Attendance next to the swimmer's improvement points on wide
          // screens. Worked out live from their times each time the page
          // opens, so new results show up straight away.
          SideBySide(
            left: _box(
              context,
              '$whose attendance',
              SwimmerAttendance(swimmerId: chosen.id, recentDays: 3),
            ),
            right: ownPage
                ? ImprovementCard(swimmerId: chosen.id, clubId: club.clubId)
                : null,
          ),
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
          SwimmerBests(
            swimmer: chosen,
            club: club,
            title: '$whose personal bests',
            titlePadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          ),
          // Swimmers: Hall of Fame, Team Rankings and Leaderboards
          // cards on their home page. Parents see them on their home
          // screen, under the children's cards.
          if (ownPage) ...[const Divider(height: 32), ClubBoards(club: club)],
          if (footer != null) ...[const Divider(height: 32), footer!],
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
