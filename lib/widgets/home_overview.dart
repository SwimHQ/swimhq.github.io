import 'package:material_ui/material_ui.dart';

import '../club_extras.dart';
import '../open_club.dart';
import '../season_rules.dart';
import '../brand/brand_colors.dart';
import '../dues.dart';
import '../family_week.dart';
import '../last_meet.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/child_attendance_screen.dart';
import '../screens/last_meet_report_screen.dart';
import '../season_watch.dart';
import '../streak.dart';
import 'add_to_calendar.dart';
import 'brand_parts.dart';
import 'cant_make_it.dart';
import 'child_summary_card.dart';
import 'common.dart';
import 'fire_plate.dart';
import 'improvement_card.dart';
import 'meet_files.dart';
import 'place_badge.dart';
import 'swimmer_events.dart';

/// The space between the cards on the parents' and swimmers' pages.
const cardGap = SizedBox(height: 12);

/// Everything the Home tab shows about one swimmer.
class HomeData {
  HomeData({
    required this.swimmer,
    required this.summary,
    this.absences,
    this.best,
    this.fasterByCs,
    this.points,
    this.meetSwims = const [],
    this.goingTo = const {},
    this.group,
    this.dues,
    this.lastMeet,
  });
  final Swimmer swimmer;
  final ChildSummary summary;

  /// What was reported with "Can't make it", by session id. Null hides
  /// the button (the database update hasn't been run).
  final Map<String, Absence>? absences;
  final SwimResult? best;

  /// How much faster [best] was than the time before it.
  final int? fasterByCs;

  /// Only on a swimmer's own page.
  final SeasonImprovement? points;

  /// Their heats and lanes at the soonest meet with a program.
  final List<Map<String, dynamic>> meetSwims;

  /// The meets a coach ticked them for under "Swimmers going", by event id.
  final Set<String> goingTo;
  final Group? group;

  /// This month's dues, for parents. Null when the club doesn't track them.
  final ChildDues? dues;

  /// The club's last meet with a shared report, on a parent's page of one child.
  final LastMeet? lastMeet;

  /// The coming 2 weeks of training, for "Can't make it".
  SwimmerTraining get training {
    final today = dateOnly();
    return (
      swimmer: swimmer,
      entries: [
        for (final e in summary.schedule)
          if (!e.date.isBefore(today) &&
              e.date.isBefore(
                DateTime(today.year, today.month, today.day + 14),
              ))
            e,
      ],
      absences: absences,
    );
  }

  /// Today's marks that a coach wrote a note with, in the order of the day.
  List<AttendanceRecord> get todaysNotes {
    final today = dateOnly();
    return [
      for (final m in summary.marks)
        if (dateOnly(m.date) == today && (m.note ?? '').trim().isNotEmpty) m,
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// What was said about the next training, if they can't make it.
  Absence? get nextAbsence => absences?[summary.nextTraining?.sessionId];
}

/// A group's name, level and colour; null when it can't be read.
Future<Group?> loadGroup(String? id) async {
  if (id == null) return null;
  try {
    final row = await db
        .from('groups')
        .select('id, name, level, colour')
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : Group.fromRow(row);
  } catch (_) {
    return null;
  }
}

/// The meets a coach ticked a swimmer for, by event id. Empty when it can't
/// be read (the SQL update hasn't been run), so parents can still join.
Future<Set<String>> loadGoingTo(String swimmerId) async {
  try {
    final rows = await db.rpc(
      'swimmer_going_to',
      params: {'p_swimmer_id': swimmerId},
    );
    return {for (final r in rows as List) (r as Map)['event_id'] as String};
  } catch (_) {
    return const {};
  }
}

/// This month's dues of a parent's child. Null when the club doesn't track
/// dues, or the dues SQL update hasn't been run yet.
Future<ChildDues?> loadChildDues(String swimmerId) async {
  try {
    final rows = await db.rpc(
      'child_dues_status',
      params: {'p_swimmer_id': swimmerId},
    );
    final list = rows as List;
    return list.isEmpty
        ? null
        : ChildDues.fromRow(Map<String, dynamic>.from(list.first as Map));
  } catch (_) {
    return null;
  }
}

/// Loads a swimmer's Home tab. All reads start together, so the page only
/// waits for the slowest one.
Future<HomeData> loadHome(
  Swimmer swimmer, {
  required String clubId,
  bool withPoints = false,
  bool withDues = false,
  bool withLastMeet = false,
}) async {
  final id = swimmer.id;
  final (
    summary,
    absences,
    rows,
    points,
    swims,
    goingTo,
    group,
    dues,
    lastMeet,
  ) = await (
    loadChildSummary(swimmer),
    loadSwimmerAbsences(id),
    db.from('swim_results').select(swimResultColumns).eq('swimmer_id', id),
    withPoints
        ? loadSeasonImprovement(id, clubId)
        : Future<SeasonImprovement?>.value(),
    loadMeetSwims(id),
    loadGoingTo(id),
    loadGroup(swimmer.currentGroupId),
    withDues ? loadChildDues(id) : Future<ChildDues?>.value(),
    withLastMeet ? loadLastMeet(clubId) : Future<LastMeet?>.value(),
  ).wait;
  final results = [for (final r in rows) SwimResult.fromRow(r)];
  final best = latestBest(results);
  return HomeData(
    swimmer: swimmer,
    summary: summary,
    absences: absences,
    best: best,
    fasterByCs: best == null ? null : fasterThanBefore(results, best),
    points: points,
    meetSwims: swims,
    goingTo: goingTo,
    group: group,
    dues: dues,
    lastMeet: lastMeet,
  );
}

/// The heart of the Home tab for one swimmer: next training with "Can't
/// make it", this week, the next meet with heats and lanes, attendance and
/// the latest best time. Swimmers ([ownPage]) also get [shortcuts] and
/// their improvement points. Tapping something opens its tab.
class HomeOverview extends StatefulWidget {
  const HomeOverview({
    super.key,
    required this.swimmer,
    required this.clubId,
    required this.clubName,
    required this.ownPage,
    this.showDues = false,
    this.shortcuts,
    this.header,
    required this.onSchedule,
    required this.onTimes,
  });
  final Swimmer swimmer;
  final String clubId;
  final String clubName;
  final bool ownPage;
  final bool showDues;

  /// Buttons right under the training card.
  final Widget? shortcuts;

  /// Drawn on top at all times, with the training streak once it is known.
  final Widget Function(Streak? streak)? header;

  /// Opens the Schedule tab.
  final VoidCallback onSchedule;

  /// Opens the Times tab.
  final VoidCallback onTimes;

  @override
  State<HomeOverview> createState() => _HomeOverviewState();
}

class _HomeOverviewState extends State<HomeOverview>
    with NewSeasonReload, AbsenceReload {
  @override
  void loadNewSeason() => _data = _load();
  @override
  void loadAbsences() => _data = _load();

  late Future<HomeData> _data = _load();

  Future<HomeData> _load() => loadHome(
    widget.swimmer,
    clubId: widget.clubId,
    withPoints: widget.ownPage,
    withDues: widget.showDues,
    withLastMeet: !widget.ownPage,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HomeData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?widget.header?.call(data?.summary.streak),
            _page(data, snapshot.error),
          ],
        );
      },
    );
  }

  Widget _page(HomeData? data, Object? error) {
    if (data == null) {
      final shortcuts = widget.shortcuts;
      return Column(
        children: [
          LoadState(
            error: error,
            onRetry: () => setState(() {
              loadAbsences();
            }),
          ),
          // These work without the rest of the page.
          if (shortcuts != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: shortcuts,
            ),
        ],
      );
    }
    return HomeOverviewView(
      data: data,
      forParent: !widget.ownPage,
      shortcuts: widget.shortcuts,
      place: widget.ownPage
          ? ImprovementPlace(
              clubId: widget.clubId,
              swimmerId: widget.swimmer.id,
            )
          : null,
      onSchedule: widget.onSchedule,
      onTimes: widget.onTimes,
      onLastMeet: () =>
          openLastMeetReport(context, widget.clubId, widget.clubName),
      onAttendance: widget.ownPage
          ? null
          : () => _openAttendance(context, widget.swimmer),
    );
  }
}

/// [HomeOverview] once everything is loaded.
class HomeOverviewView extends StatelessWidget {
  const HomeOverviewView({
    super.key,
    required this.data,
    this.forParent = false,
    this.shortcuts,
    this.place,
    required this.onSchedule,
    required this.onTimes,
    this.onLastMeet,
    this.onAttendance,
  });
  final HomeData data;

  /// A parent looking at their child's page.
  final bool forParent;
  final Widget? shortcuts;

  /// Shown under the improvement points.
  final Widget? place;
  final VoidCallback onSchedule;
  final VoidCallback onTimes;

  /// Opens the last meet's report.
  final VoidCallback? onLastMeet;

  /// Opens the whole season's attendance; without it, the attendance
  /// opens the Schedule tab.
  final VoidCallback? onAttendance;

  @override
  Widget build(BuildContext context) {
    final dues = data.dues;
    final best = data.best;
    final points = data.points;
    final attendance = AttendanceCard(
      percent: data.summary.seasonPercent,
      notes: data.todaysNotes,
      onTap: onAttendance ?? onSchedule,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dues != null) ...[
            DuesNotice(dues: dues, name: data.swimmer.firstName),
            cardGap,
          ],
          NextTrainingCard(data: data, onSchedule: onSchedule),
          if (shortcuts != null) ...[cardGap, shortcuts!],
          cardGap,
          _TwoColumns(
            left: [
              WeekCard(data: data, onTap: onSchedule),
              NextMeetCard(
                canJoin: forParent,
                groups: [
                  [data],
                ],
              ),
              if (data.lastMeet case final meet?)
                LastMeetCard(meet: meet, onOpen: onLastMeet),
            ],
            right: [
              if (points == null)
                attendance
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: attendance),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _PointsCard(
                          total: points.total,
                          place: place,
                          onTap: onTimes,
                        ),
                      ),
                    ],
                  ),
                ),
              if (best != null)
                _BestCard(
                  best: best,
                  fasterByCs: data.fasterByCs,
                  onTap: onTimes,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Two columns of cards on a wide screen, one on a phone.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.left, required this.right});
  final List<Widget> left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) {
    Widget column(List<Widget> cards) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, card) in cards.indexed) ...[if (i > 0) cardGap, card],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 720 || right.isEmpty
          ? column([...left, ...right])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: column(left)),
                const SizedBox(width: 12),
                Expanded(child: column(right)),
              ],
            ),
    );
  }
}

typedef _AllHome = ({List<(Swimmer, HomeData?)> children, LastMeet? lastMeet});

/// The Home tab for a parent of more than one child ("All"): every child's
/// next training with one "Can't make it" button, dues that are late, then
/// a card for each child and the next meet.
class AllChildrenHome extends StatefulWidget {
  const AllChildrenHome({
    super.key,
    required this.swimmers,
    required this.clubId,
    required this.clubName,
    required this.showDues,
    required this.onOpen,
    required this.onSchedule,
  });
  final List<Swimmer> swimmers;
  final String clubId;
  final String clubName;
  final bool showDues;

  /// Opens one child's page.
  final ValueChanged<Swimmer> onOpen;
  final VoidCallback onSchedule;

  @override
  State<AllChildrenHome> createState() => _AllChildrenHomeState();
}

class _AllChildrenHomeState extends State<AllChildrenHome>
    with NewSeasonReload, AbsenceReload {
  @override
  void loadNewSeason() => _data = _load();
  @override
  void loadAbsences() => _data = _load();

  late Future<_AllHome> _data = _load();

  /// One child that can't be read doesn't hide the others.
  Future<_AllHome> _load() async {
    final lastMeet = loadLastMeet(widget.clubId);
    Object? problem;
    final all = await Future.wait([
      for (final s in widget.swimmers)
        if (s.active)
          loadHome(
            s,
            clubId: widget.clubId,
            withDues: widget.showDues,
          ).then<(Swimmer, HomeData?)>(
            (d) => (s, d),
            onError: (Object e) {
              problem = e;
              return (s, null);
            },
          ),
    ]);
    if (problem case final e? when all.every((c) => c.$2 == null)) throw e;
    return (children: all, lastMeet: await lastMeet);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AllHome>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() {
              loadAbsences();
            }),
          );
        }
        return AllChildrenView(
          children: [for (final (_, d) in data.children) ?d],
          failed: [
            for (final (s, d) in data.children)
              if (d == null) s,
          ],
          onRetry: () => setState(() {
            loadAbsences();
          }),
          left: [
            for (final s in widget.swimmers)
              if (!s.active) s,
          ],
          onOpen: widget.onOpen,
          onSchedule: widget.onSchedule,
          lastMeet: data.lastMeet,
          onLastMeet: () =>
              openLastMeetReport(context, widget.clubId, widget.clubName),
        );
      },
    );
  }
}

/// [AllChildrenHome] once everything is loaded.
class AllChildrenView extends StatelessWidget {
  const AllChildrenView({
    super.key,
    required this.children,
    this.left = const [],
    this.failed = const [],
    this.onRetry,
    required this.onOpen,
    required this.onSchedule,
    this.lastMeet,
    this.onLastMeet,
  });
  final List<HomeData> children;

  /// The club's last meet with a shared report, and how to open its report.
  final LastMeet? lastMeet;
  final VoidCallback? onLastMeet;

  /// Children who have left the club.
  final List<Swimmer> left;

  /// Children whose page couldn't be read just now.
  final List<Swimmer> failed;
  final VoidCallback? onRetry;
  final ValueChanged<Swimmer> onOpen;
  final VoidCallback onSchedule;

  /// The children who share their next meet together, the soonest meet
  /// first and those without a meet last.
  static List<List<HomeData>> _byMeet(List<HomeData> children) {
    final groups = <String?, List<HomeData>>{};
    for (final d in children) {
      (groups[d.summary.nextMeet?.id] ??= []).add(d);
    }
    return groups.values.toList()..sort((a, b) {
      final x = a.first.summary.nextMeet?.startDate;
      final y = b.first.summary.nextMeet?.startDate;
      if (x == null || y == null) return x == y ? 0 : (x == null ? 1 : -1);
      return x.compareTo(y);
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (children.isNotEmpty) ...[
            _AllTrainingCard(children: children, onSchedule: onSchedule),
            cardGap,
          ],
          for (final d in children)
            if (d.dues case final dues? when dues.overdue(now)) ...[
              DuesNotice(dues: dues, name: d.swimmer.firstName),
              cardGap,
            ],
          _TwoColumns(
            left: [
              for (final d in children)
                _ChildCard(data: d, onOpen: () => onOpen(d.swimmer)),
              for (final s in failed)
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(s.displayName),
                    subtitle: const Text('Could not load this just now.'),
                    trailing: TextButton(
                      onPressed: onRetry,
                      child: const Text('Try again'),
                    ),
                    onTap: () => onOpen(s),
                  ),
                ),
              for (final s in left)
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(s.displayName),
                    subtitle: Text(
                      'Age ${ageOn(s.birthDate)}, '
                      'born ${formatDate(s.birthDate)}\n'
                      '${s.firstName} has left this club.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onOpen(s),
                  ),
                ),
            ],
            right: [
              if (children.isNotEmpty)
                NextMeetCard(
                  groups: _byMeet(children),
                  named: true,
                  canJoin: true,
                ),
              if (lastMeet case final meet?)
                LastMeetCard(meet: meet, onOpen: onLastMeet),
            ],
          ),
        ],
      ),
    );
  }
}

/// Grey supporting text.
TextStyle _soft(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// "Coaches told. Can't make it (School)" with Undo, on a navy card.
class _Told extends StatelessWidget {
  const _Told({required this.absence, required this.onUndo});
  final Absence absence;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 14),
    decoration: BoxDecoration(
      color: const Color(0x1FFFFFFF),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Coaches told. ',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: absenceText(absence)),
                ],
              ),
            ),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: BrandColors.white,
            minimumSize: const Size(tapHeight, tapHeight),
          ),
          onPressed: onUndo,
          child: const Text(
            'Undo',
            style: TextStyle(
              decoration: TextDecoration.underline,
              decorationColor: BrandColors.white,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Where a session is and what the coach wrote: "PM  ·  Main pool".
String _where(ScheduleEntry e) =>
    [?e.label, ?e.venue, ?e.sessionNotes].join('  ·  ');

/// One swimmer's next training, with the "Can't make it" button.
class NextTrainingCard extends StatelessWidget {
  const NextTrainingCard({
    super.key,
    required this.data,
    required this.onSchedule,
  });
  final HomeData data;
  final VoidCallback onSchedule;

  @override
  Widget build(BuildContext context) {
    final next = data.summary.nextTraining;
    if (next == null) {
      return InkWell(
        onTap: onSchedule,
        child: const HeroCard(
          title: 'Next training',
          children: [SizedBox(height: 4), Text('None in the next 2 weeks')],
        ),
      );
    }
    final told = data.nextAbsence;
    final where = _where(next);
    final big = Theme.of(context).textTheme.headlineMedium!
        .copyWith(color: BrandColors.white);
    final day = dayWord(next.date);
    final date = formatDayShort(next.date);
    return HeroCard(
      title: 'Next training',
      trailing: day == date ? null : date,
      children: [
        const SizedBox(height: 6),
        Semantics(
          button: true,
          hint: 'Opens Schedule',
          child: InkWell(
            onTap: onSchedule,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The day and the time each stay on one line.
                Wrap(
                  spacing: 8,
                  children: [
                    Text('$day,', style: big),
                    Text(timeRange(next.start!, next.end!), style: big),
                  ],
                ),
                if (where.isNotEmpty) Text(where),
              ],
            ),
          ),
        ),
        if (told != null && canReportAbsence(next)) ...[
          const SizedBox(height: 14),
          _Told(
            absence: told,
            onUndo: () => takeBackCantMakeIt(context, data.swimmer.id, next),
          ),
        ] else if (data.absences != null && canReportAbsence(next)) ...[
          const SizedBox(height: 14),
          HeroButton(
            icon: Icons.event_busy,
            label: 'Can\'t make it',
            onPressed: () =>
                reportCantMakeIt(context, [data.training], pickFirst: true),
          ),
        ],
      ],
    );
  }
}

/// Every child's next training on one card.
class _AllTrainingCard extends StatelessWidget {
  const _AllTrainingCard({required this.children, required this.onSchedule});
  final List<HomeData> children;
  final VoidCallback onSchedule;

  @override
  Widget build(BuildContext context) {
    final today = dateOnly();
    final allToday = children.every(
      (d) => d.summary.nextTraining?.date == today,
    );
    return HeroCard(
      title: allToday ? 'Training today' : 'Next training',
      trailing: allToday ? formatDayShort(today) : null,
      children: [
        const SizedBox(height: 10),
        for (final d in children) ..._row(context, d, allToday),
        if (missableSessions([for (final d in children) d.training])
            case final sessions when sessions.isNotEmpty) ...[
          const SizedBox(height: 2),
          HeroButton(
            icon: Icons.event_busy,
            label: 'Can\'t make it',
            onPressed: () => reportCantMakeIt(context, [
              for (final d in children) d.training,
            ]),
          ),
        ],
      ],
    );
  }

  List<Widget> _row(BuildContext context, HomeData d, bool allToday) {
    final text = Theme.of(context).textTheme;
    final strong = text.titleMedium!.copyWith(color: BrandColors.white);
    final next = d.summary.nextTraining;
    final told = d.nextAbsence;
    return [
      Container(height: 1, color: HeroCard.line),
      InkWell(
        onTap: onSchedule,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              ExcludeSemantics(
                child: LevelBadge(
                  level: d.group?.level,
                  colour: d.group?.colour,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.swimmer.firstName, style: strong),
                        if (d.group != null) Text(d.group!.name),
                      ],
                    ),
                    if (next == null)
                      const Text('None in the next 2 weeks')
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!allToday)
                            Text(dayWord(next.date), style: strong),
                          Text(
                            timeRange(next.start!, next.end!),
                            style: strong,
                          ),
                          if (_where(next).isNotEmpty) Text(_where(next)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      if (told != null && next != null && canReportAbsence(next))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _Told(
            absence: told,
            onUndo: () => takeBackCantMakeIt(context, d.swimmer.id, next),
          ),
        ),
    ];
  }
}

/// This month's dues: red with the child's name when they're late, a quiet
/// line otherwise.
class DuesNotice extends StatelessWidget {
  const DuesNotice({super.key, required this.dues, required this.name});
  final ChildDues dues;
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final late = dues.overdue(now);
    // A shade deeper than the usual red, to read well on the pink.
    final lateText = Theme.of(context).brightness == Brightness.dark
        ? c.danger
        : const Color(0xFFB91C1C);
    return Material(
      color: late
          ? Color.alphaBlend(c.danger.withValues(alpha: 0.12), c.surface)
          : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: late ? BorderSide.none : BorderSide(color: c.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(
              dues.paid || dues.free
                  ? Icons.check_circle_outline
                  : Icons.payments_outlined,
              color: late
                  ? lateText
                  : dues.paid
                  ? c.success
                  : c.secondaryText,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: late
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${formatMoney(dues.fee)} dues not paid for $name',
                          style: text.titleSmall!.copyWith(color: lateText),
                        ),
                        Text('Was due ${formatDayShort(dues.dueDate)}'),
                      ],
                    )
                  : Text('Monthly dues: ${dues.line(now)}'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Monday to Sunday as seven circles: a tick for training done, a trophy
/// for a meet, blue for today. A day the swimmer can't make has the reason
/// under its circle.
class WeekRow extends StatelessWidget {
  const WeekRow({super.key, required this.week});
  final List<WeekDay> week;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final today = dateOnly();
    Widget day(WeekDay d) {
      final now = d.date == today;
      final (IconData? icon, String said) = switch (d.kind) {
        DayKind.attended => (Icons.check, 'came to training'),
        DayKind.missed => (Icons.close, 'absent'),
        DayKind.excused => (Icons.remove, 'excused'),
        DayKind.meet => (Icons.emoji_events, 'meet'),
        DayKind.training => (null, 'training'),
        DayKind.cancelled => (null, 'training cancelled'),
        DayKind.free => (null, 'nothing on'),
      };
      final on = now && (d.kind == DayKind.training || d.kind == DayKind.meet);
      final colour = on
          ? BrandColors.white
          : switch (d.kind) {
              DayKind.attended => c.success,
              DayKind.missed => c.danger,
              DayKind.meet => c.accent,
              DayKind.training => c.text,
              _ => c.secondaryText,
            };
      final fill = on
          ? BrandColors.action
          : switch (d.kind) {
              DayKind.attended => Color.alphaBlend(
                c.success.withValues(alpha: 0.12),
                c.surface,
              ),
              DayKind.missed => Color.alphaBlend(
                c.danger.withValues(alpha: 0.10),
                c.surface,
              ),
              DayKind.meet => c.blueTint,
              _ => null,
            };
      final reasons = {for (final m in d.missing) excuseLabel(m.absence.reason)}
          .join(', ');
      return Expanded(
        child: Semantics(
          label:
              '${weekdayNames[d.date.weekday - 1]}${now ? ', today' : ''}: '
              '$said${reasons.isEmpty ? '' : ', can\'t make it, $reasons'}',
          excludeSemantics: true,
          child: Column(
            children: [
              // Seven names always fit: they shrink before they break.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  weekdayShort(d.date.weekday),
                  style: text.labelMedium!.copyWith(
                    color: now ? c.text : c.secondaryText,
                    fontWeight: now ? FontWeight.w700 : null,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fill,
                  border: d.kind == DayKind.training && !on
                      ? Border.all(color: c.fieldBorder)
                      : now && !on
                      ? Border.all(color: c.accent, width: 2)
                      : null,
                ),
                child: icon != null
                    ? Icon(icon, size: 20, color: colour)
                    : Text(
                        '${d.date.day}',
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.3),
                        style: text.titleSmall!.copyWith(
                          color: colour,
                          decoration: d.kind == DayKind.cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
              ),
              if (reasons.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      reasons,
                      style: text.labelMedium!.copyWith(
                        color: c.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final d in week) day(d)],
    );
  }
}

/// Under the seven circles: which training this week will be missed, and
/// what the swimmer or parent said about it. Takes no room when there is
/// nothing.
class WeekMissing extends StatelessWidget {
  const WeekMissing({super.key, required this.week});
  final List<WeekDay> week;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final strong = Theme.of(context).textTheme.titleSmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in week)
          for (final m in d.missing)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.event_busy, size: 20, color: c.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                'Can\'t make it ${formatDayShort(d.date)}, '
                                '${timeRange(m.entry.start!, m.entry.end!)}: ',
                            style: strong,
                          ),
                          TextSpan(text: absenceReason(m.absence)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

List<WeekDay> _week(HomeData data) => swimmerWeek(
  today: dateOnly(),
  schedule: data.summary.schedule,
  marks: data.summary.marks,
  meets: data.summary.meets,
  absences: data.absences ?? const {},
);

/// "1 of 4 sessions" from "1/4".
String _sessions(String week) => '${week.replaceFirst('/', ' of ')} sessions';

/// This week for one swimmer.
class WeekCard extends StatelessWidget {
  const WeekCard({super.key, required this.data, this.onTap});
  final HomeData data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final week = _week(data);
    return TitledCard(
      title: 'This week',
      action: Text(
        _sessions(data.summary.week),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          WeekRow(week: week),
          WeekMissing(week: week),
          const SizedBox(height: 10),
          Text(weekNote(week, dateOnly()), style: _soft(context)),
        ],
      ),
    );
  }
}

/// One child on the "All" page: attendance with today's note, this week,
/// and the way to their own page. The rest of the card opens the whole
/// season's attendance (Miguel, 2026-12-29).
class _ChildCard extends StatelessWidget {
  const _ChildCard({required this.data, required this.onOpen});
  final HomeData data;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final s = data.swimmer;
    final percent = data.summary.seasonPercent;
    final week = _week(data);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openAttendance(context, s),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: LevelBadge(
                      level: data.group?.level,
                      colour: data.group?.colour,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.displayName, style: text.titleLarge),
                        if (data.group != null) Text(data.group!.name),
                        Text(
                          'Age ${ageOn(s.birthDate)}, '
                          'born ${formatDate(s.birthDate)}',
                          style: _soft(context),
                        ),
                        if (data.summary.streak case final streak?)
                          StreakBadge(streak: streak),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        percent == null ? '–' : '$percent%',
                        style: text.headlineSmall!.copyWith(
                          color: _rateColour(c, percent),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text('attendance', style: _soft(context)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              WeekRow(week: week),
              WeekMissing(week: week),
              const SizedBox(height: 10),
              Text(
                '${_sessions(data.summary.week)} this week',
                style: _soft(context),
              ),
              TodaysNotes(notes: data.todaysNotes),
              const SizedBox(height: 12),
              Divider(height: 1, color: c.border),
              InkWell(
                onTap: onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: tapHeight),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Open ${s.firstName}\'s page',
                          style: text.labelLarge!.copyWith(color: c.accent),
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 20, color: c.accent),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _openAttendance(BuildContext context, Swimmer swimmer) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChildAttendanceScreen(swimmer: swimmer),
      ),
    );

/// What the coaches wrote with today's attendance: "Late today: 5pm
/// arrive". Takes no room when there is nothing.
class TodaysNotes extends StatelessWidget {
  const TodaysNotes({super.key, required this.notes});
  final List<AttendanceRecord> notes;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final strong = Theme.of(context).textTheme.titleSmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in notes)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.blueTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.sticky_note_2_outlined, size: 20, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: notes.length > 1
                              ? '${attendanceLabel(m.status)} today, '
                                    '${timeRange(m.start, m.end)}: '
                              : '${attendanceLabel(m.status)} today: ',
                          style: strong,
                        ),
                        TextSpan(text: m.note!.trim()),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Green once the goal is reached, plain otherwise.
Color _rateColour(BrandPalette c, int? percent) =>
    (percent ?? 0) >= lowAttendancePercent ? c.success : c.text;

/// The next meet, with each swimmer's events, heats and lanes. For a
/// parent's children together ([named]), every child's name stands above
/// their next meet, also when it is the same meet for all of them.
class NextMeetCard extends StatelessWidget {
  const NextMeetCard({
    super.key,
    required this.groups,
    this.named = false,
    this.canJoin = false,
  });

  /// The swimmers who share their next meet together.
  final List<List<HomeData>> groups;
  final bool named;

  /// Shows "Join this meet", which opens the web link the coach put on the
  /// meet. For parents (Miguel, 2027-01-02); hidden when there is no link,
  /// and for swimmers who are already going.
  final bool canJoin;

  @override
  Widget build(BuildContext context) => TitledCard(
    title: 'Next meet',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, group) in groups.indexed) ...[
          if (i > 0) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: BrandPalette.of(context).border),
          ],
          if (named)
            Padding(
              padding: EdgeInsets.only(top: i > 0 ? 12 : 8),
              child: Text(
                andList([for (final d in group) d.swimmer.firstName]),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          _NextMeet(all: group, canJoin: canJoin),
        ],
      ],
    ),
  );
}

/// One meet on the [NextMeetCard], for the swimmers going to it.
class _NextMeet extends StatelessWidget {
  const _NextMeet({required this.all, required this.canJoin});
  final List<HomeData> all;
  final bool canJoin;

  @override
  Widget build(BuildContext context) {
    final meet = all.first.summary.nextMeet;
    // One swimmer's name is already above the meet.
    final named = all.length > 1;
    // Swims at another meet than the one shown here (one that already
    // started) keep that meet's name.
    final here = [
      for (final d in all)
        if (d.meetSwims.isNotEmpty && d.meetSwims.first['event_id'] == meet?.id)
          d,
    ];
    final elsewhere = [
      for (final d in all)
        if (d.meetSwims.isNotEmpty && !here.contains(d)) d,
    ];
    // Ticked by a coach, or already in the heats: nothing left to join.
    final toJoin = [
      for (final d in all)
        if (!d.goingTo.contains(meet?.id) && !here.contains(d)) d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (meet == null)
          Text('No meet coming up', style: _soft(context))
        else ...[
          const SizedBox(height: 8),
          InkWell(
            onTap: () => showEventDetails(context, meet),
            child: _MeetLine(
              icon: Icons.emoji_events,
              name: meet.title,
              about: [
                [
                  eventWhen(meet),
                  if (meet.course != null) meet.course!.toUpperCase(),
                ].join(', '),
                ?meet.venue,
              ],
            ),
          ),
        ],
        for (final d in here) ...[
          const SizedBox(height: 12),
          MeetSwimsTable(
            rows: d.meetSwims,
            heading: named ? d.swimmer.firstName : null,
          ),
        ],
        for (final d in elsewhere) ...[
          const SizedBox(height: 12),
          MeetSwimsTable(
            rows: d.meetSwims,
            heading: [
              if (named) d.swimmer.firstName,
              d.meetSwims.first['title'] as String? ?? 'Meet',
            ].join(', '),
          ),
        ],
        if (meet?.webLink case final link?
            when canJoin && toJoin.isNotEmpty) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => openWebPage(context, link),
            child: Text(
              toJoin.length == all.length
                  ? 'Join this meet'
                  : 'Join this meet for '
                        '${andList([for (final d in toJoin) d.swimmer.firstName])}',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (meet != null)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              AddToCalendarTile(
                event: meet,
                builder: (add) => CardLink(
                  label: 'Add to my calendar',
                  icon: Icons.edit_calendar,
                  onPressed: add,
                ),
              ),
              CardLink(
                label: 'Meet details',
                onPressed: () => showEventDetails(context, meet),
              ),
            ],
          ),
      ],
    );
  }
}

/// A meet's name with [about] under it, beside an icon.
class _MeetLine extends StatelessWidget {
  const _MeetLine({
    required this.icon,
    required this.name,
    required this.about,
  });
  final IconData icon;
  final String name;
  final List<String> about;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.blueTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: c.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              for (final line in about) Text(line, style: _soft(context)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the team's report of the club's last meet.
void openLastMeetReport(BuildContext context, String clubId, String clubName) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            LastMeetReportScreen(clubId: clubId, clubName: clubName),
      ),
    );

/// The last meet whose team report a coach shared. For parents (Miguel,
/// 2026-12-29).
class LastMeetCard extends StatelessWidget {
  const LastMeetCard({super.key, required this.meet, required this.onOpen});
  final LastMeet meet;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => TitledCard(
    title: 'Last meet',
    onTap: onOpen,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _MeetLine(
          icon: Icons.assignment_turned_in,
          name: meet.name,
          about: [meet.when, 'The whole team\'s meet report is ready.'],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: CardLink(
            label: 'View meet report',
            onPressed: () => onOpen?.call(),
          ),
        ),
      ],
    ),
  );
}

/// The season's attendance with the 70% goal marked.
class AttendanceCard extends StatelessWidget {
  const AttendanceCard({
    super.key,
    required this.percent,
    this.notes = const [],
    this.onTap,
  });
  final int? percent;

  /// Today's marks with a coach's note.
  final List<AttendanceRecord> notes;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Attendance', style: text.titleSmall),
              Text(
                percent == null ? '–' : '$percent%',
                style: text.displaySmall!.copyWith(
                  color: _rateColour(BrandPalette.of(context), percent),
                ),
              ),
              GoalBar(percent: percent ?? 0, goal: lowAttendancePercent),
              const SizedBox(height: 4),
              Text('Goal $lowAttendancePercent%', style: _soft(context)),
              TodaysNotes(notes: notes),
            ],
          ),
        ),
      ),
    );
  }
}

class _PointsCard extends StatelessWidget {
  const _PointsCard({
    required this.total,
    required this.place,
    required this.onTap,
  });
  final double total;
  final Widget? place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Improvement points', style: text.titleSmall),
              Text(improvementTotal(total), style: text.displaySmall),
              ?place,
            ],
          ),
        ),
      ),
    );
  }
}

/// A swimmer's place on the Most improved leaderboard: "2 of 80 swimmers".
/// Shows nothing while it loads, when they aren't ranked, or while the
/// coaches hide the names.
class ImprovementPlace extends StatefulWidget {
  const ImprovementPlace({
    super.key,
    required this.clubId,
    required this.swimmerId,
  });
  final String clubId;
  final String swimmerId;

  @override
  State<ImprovementPlace> createState() => _ImprovementPlaceState();
}

class _ImprovementPlaceState extends State<ImprovementPlace> {
  late final Future<(int, int)?> _place = _load();

  Future<(int, int)?> _load() async {
    try {
      await OpenClub.ready();
      if (!ClubExtras.shown.leaderboards) return null;
      final rows = [
        for (final r in await rpcAllRows(
          'season_improvement_leaderboard',
          params: {
            'p_club_id': widget.clubId,
            'p_year': SeasonRules.shown.seasonOf(),
          },
        ))
          LeaderboardRow.fromRow(r),
      ];
      final mine = rows
          .where((r) => r.swimmerId == widget.swimmerId)
          .firstOrNull;
      return mine == null ? null : (mine.place, rows.length);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(int, int)?>(
    future: _place,
    builder: (context, snapshot) {
      final place = snapshot.data;
      if (place == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            PlaceBadge(place.$1, radius: 13),
            const SizedBox(width: 8),
            Expanded(child: Text('of ${place.$2} swimmers')),
          ],
        ),
      );
    },
  );
}

/// The newest best time, and how much faster it was.
class _BestCard extends StatelessWidget {
  const _BestCard({
    required this.best,
    required this.fasterByCs,
    required this.onTap,
  });
  final SwimResult best;
  final int? fasterByCs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final faster = fasterByCs;
    return TitledCard(
      title: 'Latest best time',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${best.event.label} ${best.course.toUpperCase()}',
                      style: text.titleSmall,
                    ),
                    Text(
                      [
                        if (tidyMeetName(best.meetName).isNotEmpty)
                          tidyMeetName(best.meetName),
                        formatDate(best.date),
                      ].join(', '),
                      style: _soft(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(formatSwimTime(best.timeCs), style: text.displaySmall),
            ],
          ),
          if (faster != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  c.success.withValues(alpha: 0.08),
                  c.surface,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${formatSwimTime(faster)}${faster < 6000 ? ' seconds' : ''} faster',
                style: text.titleSmall!.copyWith(color: c.success),
              ),
            ),
          ],
          CardLink(label: 'All best times', onPressed: onTap),
        ],
      ),
    );
  }
}
