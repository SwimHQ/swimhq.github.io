import 'package:material_ui/material_ui.dart';

import '../attendance_rules.dart';
import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../playday.dart';
import '../season_watch.dart';
import 'brand_parts.dart';
import 'cant_make_it.dart';
import 'common.dart';
import 'home_overview.dart' show loadGroup;
import 'playday_race.dart';
import 'swimmer_attendance.dart';
import 'swimmer_schedule.dart';

/// Training for one swimmer, or for all of a parent's children together:
/// the next 7 days (2 weeks with "Show all"), with "Can't make it".
class FamilyTraining extends StatefulWidget {
  const FamilyTraining({
    super.key,
    required this.swimmers,
    this.showPlayday = false,
  });
  final List<Swimmer> swimmers;

  /// Says if Saturday is relay / playday. For swimmers, not for parents.
  final bool showPlayday;

  @override
  State<FamilyTraining> createState() => _FamilyTrainingState();
}

class _FamilyTrainingState extends State<FamilyTraining> with AbsenceReload {
  @override
  void loadAbsences() => _data = _load();

  late Future<List<SwimmerTraining>> _data = _load();

  /// The children's groups, for the coloured circles.
  Map<String, Group> _groups = const {};

  /// The race for a relay / playday on Saturday.
  List<Playday> _playdays = const [];

  Future<List<SwimmerTraining>> _load() => Future.wait([
    for (final s in widget.swimmers)
      () async {
        final (entries, absences, _) = await (
          loadTraining(s.id, 14),
          loadSwimmerAbsences(s.id),
          AttendanceRules.ready(),
        ).wait;
        return (swimmer: s, entries: entries, absences: absences);
      }(),
  ]);

  @override
  void initState() {
    super.initState();
    if (widget.swimmers.length > 1) _loadGroups();
    if (widget.showPlayday) _loadPlaydays();
  }

  Future<void> _loadPlaydays() async {
    final races = await loadRace(widget.swimmers);
    if (mounted) setState(() => _playdays = races);
  }

  Future<void> _loadGroups() async {
    final groups = await Future.wait([
      for (final s in widget.swimmers) loadGroup(s.currentGroupId),
    ]);
    if (!mounted) return;
    setState(() => _groups = {for (final g in groups.nonNulls) g.id: g});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SwimmerTraining>>(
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
        return FamilyTrainingView(
          trainings: data,
          groups: _groups,
          playdays: _playdays,
          onReport: () => reportCantMakeIt(context, data),
          onTakeBack: (id, e) => takeBackCantMakeIt(context, id, e),
        );
      },
    );
  }
}

/// [FamilyTraining] once everything is loaded.
class FamilyTrainingView extends StatefulWidget {
  const FamilyTrainingView({
    super.key,
    required this.trainings,
    this.groups = const {},
    this.playdays = const [],
    required this.onReport,
    required this.onTakeBack,
  });
  final List<SwimmerTraining> trainings;

  /// Groups by id, for the coloured circles.
  final Map<String, Group> groups;

  /// Says what Saturday's training is.
  final List<Playday> playdays;

  /// Opens "Can't make it".
  final VoidCallback onReport;

  /// Takes back what was said about a swimmer's session.
  final void Function(String swimmerId, ScheduleEntry entry) onTakeBack;

  @override
  State<FamilyTrainingView> createState() => _FamilyTrainingViewState();
}

class _FamilyTrainingViewState extends State<FamilyTrainingView> {
  static const _firstDays = 7;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final all =
        [
          for (final t in widget.trainings)
            for (final e in t.entries) (training: t, entry: e),
        ]..sort(
          byDayThenStart(
            (r) => r.entry.date.millisecondsSinceEpoch,
            (r) => r.entry.start,
          ),
        );
    if (all.isEmpty) {
      return const Text('No training on the calendar yet.');
    }
    final until = dateOnly().add(const Duration(days: _firstDays));
    final shown = _showAll
        ? all
        : all.where((r) => r.entry.date.isBefore(until)).toList();
    final c = BrandPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('No training in the next $_firstDays days.'),
          ),
        for (final (i, r) in shown.indexed) ...[
          if (i > 0) Divider(height: 1, color: c.border),
          // Screen readers read each session as one line.
          Semantics(container: true, child: _row(context, r.training, r.entry)),
        ],
        if (all.length > shown.length || _showAll)
          Align(
            alignment: Alignment.centerLeft,
            child: CardLink(
              label: _showAll
                  ? 'Show less'
                  : 'Show all, next 2 weeks (${all.length})',
              icon: _showAll ? Icons.expand_less : Icons.expand_more,
              onPressed: () => setState(() => _showAll = !_showAll),
            ),
          ),
        if (widget.trainings.any(
          (t) => t.absences != null && t.entries.any(canReportAbsence),
        ))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(tapHeight, tapHeight),
                side: BorderSide(color: c.fieldBorder),
              ),
              onPressed: widget.onReport,
              icon: const Icon(Icons.event_busy),
              label: const Text('Can\'t make it'),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, SwimmerTraining t, ScheduleEntry e) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final soft = text.bodyMedium!.copyWith(color: c.secondaryText);
    final absence = e.isCancelled ? null : t.absences?[e.sessionId];
    final off = e.isCancelled || absence != null;
    // Name the group only when it changes inside the range.
    final manyGroups = t.entries.map((x) => x.groupId).toSet().length > 1;
    final many = widget.trainings.length > 1;
    final today = dateOnly(e.date) == dateOnly();
    final saturday = e.isCancelled || e.isRest
        ? null
        : widget.playdays
              .map((p) => p.saturdayLabel(e.date, e.groupId))
              .nonNulls
              .firstOrNull;
    final details = [
      if (many) t.swimmer.firstName,
      if (manyGroups) e.groupName,
      ?e.venue,
      if (!e.isCancelled) ?e.sessionNotes,
      if (e.isExtra) 'Extra session',
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          DateBlock(
            day: weekdayShort(e.date.weekday),
            date: e.date.day,
            filled: today && !off,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.isRest
                      ? e.note ?? 'Rest day'
                      : [timeRange(e.start!, e.end!), ?e.label].join('  ·  '),
                  style: text.titleSmall!.copyWith(
                    decoration: off ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (e.isCancelled)
                  Text(
                    'Cancelled${e.note != null ? ': ${e.note}' : ''}',
                    style: soft.copyWith(color: c.danger),
                  ),
                if (saturday != null)
                  Text(
                    saturday,
                    style: text.titleSmall!.copyWith(color: c.accent),
                  ),
                if (absence != null) Text(absenceText(absence)),
                if (details.isNotEmpty) Text(details, style: soft),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (absence != null && canReportAbsence(e))
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(tapHeight, tapHeight),
              ),
              onPressed: () => widget.onTakeBack(t.swimmer.id, e),
              child: const Text('Undo'),
            )
          else if (many)
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: 28,
                child: FittedBox(
                  child: LevelBadge(
                    level: widget.groups[e.groupId]?.level,
                    colour: widget.groups[e.groupId]?.colour,
                  ),
                ),
              ),
            )
          else if (today)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.blueTint,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Today',
                style: text.titleSmall!.copyWith(color: c.accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// The season's attendance of all of a parent's children, one bar each.
class ChildrenAttendance extends StatefulWidget {
  const ChildrenAttendance({
    super.key,
    required this.swimmers,
    required this.onOpen,
  });
  final List<Swimmer> swimmers;

  /// Opens one child's Schedule page.
  final ValueChanged<Swimmer> onOpen;

  @override
  State<ChildrenAttendance> createState() => _ChildrenAttendanceState();
}

class _ChildrenAttendanceState extends State<ChildrenAttendance>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _data = _load();

  late Future<List<(Swimmer, int?)>> _data = _load();

  Future<List<(Swimmer, int?)>> _load() => Future.wait([
    for (final s in widget.swimmers)
      () async {
        final records = await loadSeasonAttendance(s.id);
        return (s, AttendanceSummary.of(records).percent);
      }(),
  ]);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<(Swimmer, int?)>>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() {
              loadNewSeason();
            }),
          );
        }
        final c = BrandPalette.of(context);
        final text = Theme.of(context).textTheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (s, percent) in data)
              InkWell(
                onTap: () => widget.onOpen(s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(s.firstName, style: text.titleMedium),
                          ),
                          Text(
                            percent == null ? 'Not marked yet' : '$percent%',
                            style: percent == null
                                ? text.bodyMedium
                                : text.headlineSmall!.copyWith(
                                    color: percent >= lowAttendancePercent
                                        ? c.success
                                        : c.text,
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      GoalBar(
                        percent: percent ?? 0,
                        goal: lowAttendancePercent,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'This season. The line marks the $lowAttendancePercent% goal.',
              style: text.bodyMedium!.copyWith(color: c.secondaryText),
            ),
          ],
        );
      },
    );
  }
}
