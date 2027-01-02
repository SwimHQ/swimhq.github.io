import 'package:material_ui/material_ui.dart';

import '../club_extras.dart';
import '../open_club.dart';
import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../club_logo/club_logo.dart';
import '../legal.dart';
import '../logic.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/playday_race.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart';
import '../widgets/family_schedule.dart';
import '../widgets/fire_plate.dart';
import '../widgets/group_coaches.dart';
import '../widgets/home_overview.dart';
import '../widgets/improvement_card.dart';
import '../widgets/new_bests.dart';
import '../widgets/swim_goals.dart';
import '../widgets/swimmer_attendance.dart';
import '../widgets/swimmer_bests.dart';
import '../widgets/swimmer_events.dart';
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
/// child at the top; their Home and Schedule start on "All", with every
/// child together ([AllChildrenHome]).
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
    OpenClub.enter(widget.club.clubId);
    if (_preview) PreviewMode.enter();
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    OpenClub.leave(widget.club.clubId);
    if (_preview) PreviewMode.leave();
    super.dispose();
  }

  /// The swimmer's own record, or a parent's linked children.
  Future<List<Swimmer>> _load() async {
    final preview = widget.previewSwimmers;
    if (preview != null) return _highestGroupFirst(preview);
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
            toolbarHeight: clubBarHeight,
            title: ClubBarTitle(clubName: widget.club.clubName),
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

  /// Home and Schedule can show all of a parent's children together.
  static bool _hasAll(FamilyTab tab) =>
      tab == FamilyTab.home || tab == FamilyTab.schedule;

  /// The child picker (parents of more than one child), then the page.
  Widget _tabbed(List<Swimmer> swimmers, FamilyTab tab) {
    final many = swimmers.length > 1;
    final picked = swimmers.where((s) => s.id == _childId).firstOrNull;
    final all = many && picked == null && _hasAll(tab);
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
            showAll: _hasAll(tab),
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
                        ? _allPage(t, swimmers)
                        : _page(t, swimmers.firstWhere((s) => s.id == id)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The page for all of a parent's children together.
  Widget _allPage(FamilyTab tab, List<Swimmer> swimmers) =>
      tab == FamilyTab.schedule
      ? _ScheduleTab(
          // Only those still in the club, unless they have all left.
          swimmers: swimmers.any((s) => s.active)
              ? [
                  for (final s in swimmers)
                    if (s.active) s,
                ]
              : swimmers,
          ownPage: false,
          onOpen: (s) => _open(FamilyTab.schedule, childId: s.id),
        )
      : ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            AllChildrenHome(
              swimmers: swimmers,
              clubId: widget.club.clubId,
              clubName: widget.club.clubName,
              // Only the real parent can read the dues.
              showDues: !_preview,
              onOpen: (s) => _open(FamilyTab.home, childId: s.id),
              onSchedule: () => _open(FamilyTab.schedule),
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
    FamilyTab.schedule => _ScheduleTab(
      swimmers: [swimmer],
      ownPage: _isSwimmer,
      onOpen: (_) {},
    ),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: ButtonRow<String?>(
      options: [
        if (showAll) (null, 'All'),
        for (final s in swimmers) (s.id, s.firstName),
      ],
      selected: selectedId,
      onSelected: onSelected,
    ),
  );
}

/// A parent's children, highest group first ([childrenByLevel]). By first
/// name when the groups can't be read.
Future<List<Swimmer>> _highestGroupFirst(List<Swimmer> children) async {
  if (children.length < 2) return children;
  final ids = {for (final s in children) ?s.currentGroupId};
  var levels = <String, int>{};
  if (ids.isNotEmpty) {
    try {
      final rows = await db.from('groups').select('id, name, level').inFilter(
        'id',
        [...ids],
      );
      levels = {for (final g in rows.map(Group.fromRow)) g.id: g.level};
    } catch (_) {
      // The order is not worth an error page.
    }
  }
  return childrenByLevel(children, levels);
}

/// The signed-in parent's children in a club, highest group first.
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
      .inFilter('id', ids);
  return _highestGroupFirst([for (final r in rows) Swimmer.fromRow(r)]);
}

/// The Home tab for one swimmer: name, group and details, then
/// [HomeOverview]. Swimmers also get [SwimmerShortcuts] on their own page;
/// parents get Edit, the monthly dues and a login link for their child.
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
    final name = _NameHeader(
      swimmer: swimmer,
      action: canEdit
          ? OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(tapHeight, tapHeight),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                side: BorderSide(color: BrandPalette.of(context).fieldBorder),
              ),
              onPressed: () => _edit(context),
              icon: const Icon(Icons.edit_outlined, size: 20),
              label: const Text('Edit', semanticsLabel: 'Edit details'),
            )
          : null,
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (!swimmer.active) ...[
          FirePlate(streak: null, ownPage: ownPage, child: name),
          _LeftNote(swimmer: swimmer, ownPage: ownPage),
          const Divider(height: 32),
          _bests(club, swimmer, ownPage),
        ] else ...[
          HomeOverview(
            swimmer: swimmer,
            clubId: club.clubId,
            clubName: club.clubName,
            ownPage: ownPage,
            header: (streak) {
              Widget plate(bool beside) => FirePlate(
                streak: streak,
                ownPage: ownPage,
                beside: beside,
                child: name,
              );
              // For swimmers only: Miguel doesn't want the race on parents'
              // pages.
              return ownPage
                  ? PlaydayRace(swimmers: [swimmer], name: plate)
                  : plate(false);
            },
            showDues: canEdit,
            shortcuts: ownPage
                ? SwimmerShortcuts(
                    swimmer: swimmer,
                    clubId: club.clubId,
                    clubName: club.clubName,
                  )
                : null,
            onSchedule: () => onOpen(FamilyTab.schedule),
            onTimes: () => onOpen(FamilyTab.times),
          ),
          if (canEdit)
            if (!swimmer.hasLogin)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TitledCard(
                  title: '${swimmer.firstName} has no login yet',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 2),
                      Text(
                        ageOn(swimmer.birthDate) < ownLoginAge
                            ? 'Children under $ownLoginAge get their login '
                                  'from a parent. Make a one-time link for '
                                  '${swimmer.firstName} to sign up with.'
                            : 'Make a one-time link for '
                                  '${swimmer.firstName} to sign up with.',
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(tapHeight, tapHeight),
                          side: BorderSide(
                            color: BrandPalette.of(context).fieldBorder,
                          ),
                        ),
                        onPressed: () => _makeLogin(context),
                        icon: const Icon(Icons.key_outlined),
                        label: const Text('Make login link'),
                      ),
                    ],
                  ),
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
  family: true,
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

/// The Schedule tab: training, upcoming events and attendance, for one
/// swimmer or for all of a parent's children ([swimmers]) together.
class _ScheduleTab extends StatelessWidget {
  const _ScheduleTab({
    required this.swimmers,
    required this.ownPage,
    required this.onOpen,
  });
  final List<Swimmer> swimmers;
  final bool ownPage;

  /// Opens one child's Schedule.
  final ValueChanged<Swimmer> onOpen;

  @override
  Widget build(BuildContext context) {
    final swimmer = swimmers.first;
    if (!swimmer.active) {
      return ListView(
        children: [_LeftNote(swimmer: swimmer, ownPage: ownPage)],
      );
    }
    final one = swimmers.length == 1;
    final whose = ownPage ? 'Your' : '${swimmer.firstName}\'s';
    const howItCounts = HelpLink.later(
      label: 'How it counts',
      title: 'Attendance',
      message: attendanceRule,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 24),
      children: [
        SideBySide(
          left: TitledCard(
            title: 'Training, next 7 days',
            child: FamilyTraining(swimmers: swimmers, showPlayday: ownPage),
          ),
          right: SwimmerEvents(swimmers: swimmers, limit: 3),
        ),
        const SizedBox(height: 12),
        SideBySide(
          left: one
              ? _box(
                  context,
                  '$whose attendance',
                  SwimmerAttendance(swimmerId: swimmer.id, recentDays: 3),
                  action: howItCounts,
                )
              : TitledCard(
                  title: 'Attendance',
                  action: howItCounts,
                  child: ChildrenAttendance(swimmers: swimmers, onOpen: onOpen),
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
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 24),
    children: [
      if (swimmer.active)
        SwimGoalsCard(
          swimmerId: swimmer.id,
          title: ownPage ? 'My goals' : '${swimmer.firstName}\'s goals',
          canEdit: true,
        ),
      _bests(club, swimmer, ownPage),
      if (ownPage && swimmer.active) ...[
        const SizedBox(height: 12),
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
      FamilyLeaderboards(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LeaderboardsCard(club: club),
        ),
      ),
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

/// The swimmer's name, group, coaches and details at the top of their page.
class _NameHeader extends StatefulWidget {
  const _NameHeader({required this.swimmer, this.action});
  final Swimmer swimmer;
  final Widget? action;

  @override
  State<_NameHeader> createState() => _NameHeaderState();
}

class _NameHeaderState extends State<_NameHeader> {
  Group? _group;
  bool _loaded = false;

  /// Who is in charge of the group. Null while it loads.
  String? _coaches;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.swimmer.currentGroupId;
    if (id == null) return;
    final group = await loadGroup(id);
    if (!mounted) return;
    setState(() {
      _group = group;
      _loaded = true;
    });
    String coaches;
    try {
      final names = await loadGroupCoachNames(id);
      coaches = names.isEmpty
          ? 'No coach assigned yet'
          : 'with ${coachesInCharge(names)}';
    } catch (_) {
      coaches = 'Could not load the coaches.';
    }
    if (mounted) setState(() => _coaches = coaches);
  }

  @override
  Widget build(BuildContext context) {
    final swimmer = widget.swimmer;
    final text = Theme.of(context).textTheme;
    final group = _group;
    return Row(
      children: [
        if (swimmer.active) ...[
          ExcludeSemantics(
            child: LevelBadge(level: group?.level, colour: group?.colour),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(swimmer.displayName, style: text.headlineSmall),
              if (swimmer.active)
                if (swimmer.currentGroupId == null)
                  const Text('No group yet')
                else if (_loaded)
                  Text(switch ((group?.name ?? 'Your group', _coaches)) {
                    (final name, null) => name,
                    (final name, final c?) when c.startsWith('with ') =>
                      '$name $c',
                    (final name, final c?) => '$name  ·  $c',
                  }),
              Text(
                swimmerDetailsLine(swimmer),
                style: text.bodyMedium!.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (widget.action != null) ...[
          const SizedBox(width: 12),
          widget.action!,
        ],
      ],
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
