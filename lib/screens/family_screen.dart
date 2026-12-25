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
import '../widgets/home_overview.dart';
import '../widgets/improvement_card.dart';
import '../widgets/new_bests.dart';
import '../widgets/swim_goals.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_events.dart';
import '../widgets/swimmer_schedule.dart';
import '../widgets/swimmer_shortcuts.dart';
import '../widgets/upcoming_birthdays.dart';
import 'invite_dialog.dart';
import 'swimmer_form.dart';

/// The tabs at the bottom, in order.
enum FamilyTab {
  /// The next training and meet, a few numbers and the latest best time.
  home(Icons.home_outlined, Icons.home, 'Home'),

  /// Training, upcoming events and attendance.
  schedule(Icons.calendar_month_outlined, Icons.calendar_month, 'Schedule'),

  /// Personal bests (with race pace) and improvement points.
  times(Icons.timer_outlined, Icons.timer, 'Times'),

  /// Leaderboards, Hall of Fame, rankings and birthdays.
  team(Icons.groups_outlined, Icons.groups, 'Team');

  const FamilyTab(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// What a swimmer or parent sees when they open their club: four tabs at
/// the bottom, [FamilyTab]. A parent of more than one child picks the
/// child at the top; their Home starts on "All", with one summary card per
/// child ([ChildSummaryCard]).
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
  FamilyTab _tab = FamilyTab.home;

  /// The child a parent picked at the top; null = "All" on Home.
  String? _childId;

  /// The pages opened so far, kept so switching back is instant.
  final List<(FamilyTab, String?)> _opened = [];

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
        .select(swimmerColumns)
        .eq('club_id', clubId)
        .eq('user_id', db.auth.currentUser!.id);
    return [for (final r in rows) Swimmer.fromRow(r)];
  }

  void _refresh() => setState(() {
    _swimmers = _load();
    _version++;
    _opened.clear();
  });

  void _open(FamilyTab tab, {String? childId}) => setState(() {
    _tab = tab;
    if (childId != null) _childId = childId;
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Swimmer>>(
      future: _swimmers,
      builder: (context, snapshot) {
        final swimmers = snapshot.data;
        Widget body;
        var tabs = false;
        if (swimmers == null) {
          body = LoadState(error: snapshot.error, onRetry: _refresh);
        } else if (swimmers.isEmpty) {
          body = const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No swimmer is linked to your account yet.'),
          );
        } else {
          // Someone who has left only has their times to look at, so the
          // tabs show once there is an active swimmer.
          tabs = swimmers.any((s) => s.active);
          body = _tabbed(swimmers, tabs ? _tab : FamilyTab.home);
        }
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Text(widget.club.clubName),
            // The bell would show the app owner's own alerts, not theirs.
            actions: _preview
                ? const [TopBarEnd()]
                : const [NotificationBell(), TopBarEnd()],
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
          bottomNavigationBar: tabs
              ? FamilyTabBar(selected: _tab, onSelected: _open)
              : null,
        );
      },
    );
  }

  /// The child picker (parents of more than one child), then the page.
  Widget _tabbed(List<Swimmer> swimmers, FamilyTab tab) {
    final many = swimmers.length > 1;
    final picked = swimmers.where((s) => s.id == _childId).firstOrNull;
    final all = many && picked == null && tab == FamilyTab.home;
    // The Team tab isn't about one child, so its page stays the same.
    final team = tab == FamilyTab.team;
    final swimmer = picked ?? swimmers.first;
    // The page on screen: its tab, and whose it is (null = all children).
    final page = (tab, all ? null : swimmer.id);
    if (!_opened.contains(page)) _opened.add(page);
    return Column(
      children: [
        if (many && !team)
          ChildPicker(
            swimmers: swimmers,
            selectedId: all ? null : swimmer.id,
            showAll: tab == FamilyTab.home,
            onSelected: (id) => setState(() => _childId = id),
          ),
        Expanded(
          child: IndexedStack(
            index: _opened.indexOf(page),
            children: [
              for (final (t, id) in _opened)
                KeyedSubtree(
                  key: ValueKey((t, id, _version)),
                  child: RefreshIndicator(
                    onRefresh: () async => _refresh(),
                    child: id == null
                        ? _summaries(swimmers)
                        : _page(t, swimmers.firstWhere((s) => s.id == id)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaries(List<Swimmer> swimmers) => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      for (final s in swimmers)
        ChildSummaryCard(
          swimmer: s,
          onTap: () => _open(FamilyTab.home, childId: s.id),
        ),
    ],
  );

  Widget _page(FamilyTab tab, Swimmer swimmer) => switch (tab) {
    FamilyTab.home => _HomeTab(
      club: widget.club,
      swimmer: swimmer,
      ownPage: _isSwimmer,
      preview: _preview,
      onOpen: _open,
      onChanged: _refresh,
    ),
    FamilyTab.schedule => _ScheduleTab(swimmer: swimmer, ownPage: _isSwimmer),
    FamilyTab.times => _TimesTab(
      club: widget.club,
      swimmer: swimmer,
      ownPage: _isSwimmer,
    ),
    FamilyTab.team => _TeamTab(
      club: widget.club,
      gender: swimmer.gender,
      ownPage: _isSwimmer,
    ),
  };
}

/// The bar with the four tabs.
class FamilyTabBar extends StatelessWidget {
  const FamilyTabBar({
    super.key,
    required this.selected,
    required this.onSelected,
  });
  final FamilyTab selected;
  final ValueChanged<FamilyTab> onSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selected.index,
    onDestinationSelected: (i) => onSelected(FamilyTab.values[i]),
    destinations: [
      for (final t in FamilyTab.values)
        NavigationDestination(
          icon: Icon(t.icon),
          selectedIcon: Icon(t.selectedIcon),
          label: t.label,
        ),
    ],
  );
}

/// A row of names at the top for a parent of more than one child. With
/// [showAll], "All" comes first ([selectedId] null).
class ChildPicker extends StatelessWidget {
  const ChildPicker({
    super.key,
    required this.swimmers,
    required this.selectedId,
    required this.showAll,
    required this.onSelected,
  });
  final List<Swimmer> swimmers;
  final String? selectedId;
  final bool showAll;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          for (final (id, name) in [
            if (showAll) (null, 'All'),
            for (final s in swimmers) (s.id, s.firstName),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(name),
                showCheckmark: false,
                selected: id == selectedId,
                onSelected: (_) => onSelected(id),
              ),
            ),
        ],
      ),
    ),
  );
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
      .select(swimmerColumns)
      .inFilter('id', ids)
      .order('first_name');
  return [for (final r in rows) Swimmer.fromRow(r)];
}

/// The Home tab for one swimmer: name and details, their heats and lanes
/// at the next meet, their group, then [HomeOverview]. Swimmers also get
/// [SwimmerShortcuts] on their own page; parents get Edit details, the
/// monthly dues and a login link for their child.
class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.club,
    required this.swimmer,
    required this.ownPage,
    required this.preview,
    required this.onOpen,
    required this.onChanged,
  });
  final Membership club;
  final Swimmer swimmer;
  final bool ownPage;

  /// The app owner's read-only "View as" preview: no Edit or login-link
  /// buttons, and no dues line (only the real parent can read it).
  final bool preview;
  final ValueChanged<FamilyTab> onOpen;

  /// Called after the parent changed their child's details.
  final VoidCallback onChanged;

  /// Parents can fix their child's name and birthday (not gender). The
  /// change is logged so the coaches can see it.
  Future<void> _edit(BuildContext context) async {
    final form = await showSwimmerForm(
      context,
      swimmer: swimmer,
      canChangeGender: false,
    );
    if (form == null || !context.mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'update_child_details',
        params: {
          'p_swimmer_id': swimmer.id,
          'p_first_name': form.firstName,
          'p_last_name': form.lastName,
          'p_birth_date': dbDate(form.birthDate),
        },
      ),
      done: 'Details saved.',
    );
    if (ok && context.mounted) onChanged();
  }

  /// A parent makes a one-time login link for their own child. For
  /// children under [ownLoginAge] this is the only way to get a login.
  Future<void> _makeLogin(BuildContext context) => createAndShowInvite(
    context,
    clubId: club.clubId,
    role: 'swimmer',
    swimmerId: swimmer.id,
    forWhom: swimmer.fullName,
  );

  @override
  Widget build(BuildContext context) {
    final canEdit = club.role == 'parent' && swimmer.active && !preview;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _NameHeader(
          swimmer: swimmer,
          action: canEdit
              ? TextButton.icon(
                  onPressed: () => _edit(context),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit details'),
                )
              : null,
        ),
        if (!swimmer.active) ...[
          _LeftNote(swimmer: swimmer, ownPage: ownPage),
          const Divider(height: 32),
          _bests(club, swimmer, ownPage),
        ] else ...[
          if (canEdit) _DuesLine(swimmerId: swimmer.id),
          _GroupCard(clubId: club.clubId, groupId: swimmer.currentGroupId),
          if (ownPage)
            SwimmerShortcuts(swimmer: swimmer, clubName: club.clubName),
          HomeOverview(
            swimmer: swimmer,
            clubId: club.clubId,
            ownPage: ownPage,
            onSchedule: () => onOpen(FamilyTab.schedule),
            onTimes: () => onOpen(FamilyTab.times),
          ),
          if (canEdit)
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
                  onPressed: () => _makeLogin(context),
                  child: const Text('Make login link'),
                ),
              ),
        ],
      ],
    );
  }
}

/// The personal bests with their heading.
Widget _bests(Membership club, Swimmer swimmer, bool ownPage) => SwimmerBests(
  swimmer: swimmer,
  club: club,
  title: ownPage
      ? 'Your personal bests'
      : '${swimmer.firstName}\'s personal bests',
  titlePadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
);

/// Shown for a swimmer who has left the club.
class _LeftNote extends StatelessWidget {
  const _LeftNote({required this.swimmer, required this.ownPage});
  final Swimmer swimmer;
  final bool ownPage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Text(
      ownPage
          ? 'You have left this club. You can still see your own '
                'times and personal bests here.'
          : '${swimmer.firstName} has left this club. You can still '
                'see their times and personal bests here.',
    ),
  );
}

/// The Schedule tab: training, upcoming events and attendance.
class _ScheduleTab extends StatelessWidget {
  const _ScheduleTab({required this.swimmer, required this.ownPage});
  final Swimmer swimmer;
  final bool ownPage;

  @override
  Widget build(BuildContext context) {
    if (!swimmer.active) {
      return ListView(
        children: [_LeftNote(swimmer: swimmer, ownPage: ownPage)],
      );
    }
    final whose = ownPage ? 'Your' : '${swimmer.firstName}\'s';
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
      children: [
        SideBySide(
          left: _box(
            context,
            '$whose training, next 7 days',
            SwimmerSchedule(
              swimmerId: swimmer.id,
              firstDays: 7,
              canReportAbsence: true,
            ),
          ),
          right: _box(
            context,
            'Upcoming events',
            SwimmerEvents(swimmerId: swimmer.id, limit: 3),
          ),
        ),
        const SizedBox(height: 12),
        SideBySide(
          left: _box(
            context,
            '$whose attendance',
            SwimmerAttendance(swimmerId: swimmer.id, recentDays: 3),
            action: const HelpLink(
              label: 'How it counts',
              title: 'Attendance',
              message: attendanceRule,
            ),
          ),
        ),
      ],
    );
  }
}

/// The Times tab: goals, personal bests, then a swimmer's own improvement points.
class _TimesTab extends StatelessWidget {
  const _TimesTab({
    required this.club,
    required this.swimmer,
    required this.ownPage,
  });
  final Membership club;
  final Swimmer swimmer;
  final bool ownPage;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
    children: [
      if (swimmer.active)
        SwimGoalsCard(
          swimmerId: swimmer.id,
          title: ownPage ? 'My goals' : '${swimmer.firstName}\'s goals',
          canEdit: true,
        ),
      _bests(club, swimmer, ownPage),
      if (ownPage && swimmer.active) ...[
        const SizedBox(height: 20),
        // Worked out live from their times each time the page opens, so
        // new results show up straight away.
        SideBySide(
          left: ImprovementCard(swimmerId: swimmer.id, clubId: club.clubId),
        ),
      ],
    ],
  );
}

/// The Team tab: teammates' new best times to high five (swimmers only),
/// Leaderboards, then Hall of Fame and the rankings as rows
/// that open full screen on [gender], then (swimmers only) birthdays.
/// Parents only see their own children in the swimmer list, so they get
/// no Team Rankings and no birthdays.
class _TeamTab extends StatelessWidget {
  const _TeamTab({
    required this.club,
    required this.gender,
    required this.ownPage,
  });
  final Membership club;
  final String gender;
  final bool ownPage;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
    children: [
      if (ownPage) NewBestsCard(clubId: club.clubId),
      LeaderboardsCard(club: club),
      const SizedBox(height: 12),
      ClubBoardLinks(club: club, gender: gender, showRankings: ownPage),
      if (ownPage) ...[
        const SizedBox(height: 12),
        ClubBirthdays(clubId: club.clubId),
      ],
    ],
  );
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
        Text(swimmer.displayName, style: text.headlineSmall),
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

/// An outlined card with a heading, matching the birthdays card.
/// [action] sits at the end of the heading.
Widget _box(
  BuildContext context,
  String heading,
  Widget child, {
  Widget? action,
}) => Card(
  margin: EdgeInsets.zero,
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  heading,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?action,
            ],
          ),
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
