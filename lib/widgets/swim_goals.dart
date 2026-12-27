import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import 'brand_parts.dart';
import 'common.dart';

/// A swimmer's target time in one event, with their best time now.
class SwimGoal {
  const SwimGoal({
    required this.course,
    required this.event,
    required this.targetCs,
    this.startCs,
    this.bestCs,
  });

  factory SwimGoal.fromRow(
    Map<String, dynamic> row,
    Iterable<SwimResult> results,
  ) {
    final course = row['course'] as String;
    final event = SwimEvent(
      row['stroke'] as String,
      (row['distance'] as num).toInt(),
    );
    return SwimGoal(
      course: course,
      event: event,
      targetCs: (row['target_cs'] as num).toInt(),
      startCs: (row['start_cs'] as num?)?.toInt(),
      bestCs: swimsIn(results, course, event).firstOrNull?.timeCs,
    );
  }

  final String course; // lcm or scm
  final SwimEvent event;
  final int targetCs;

  /// The best time when the goal was set. Null = there was none.
  final int? startCs;
  final int? bestCs;

  bool get reached => bestCs != null && bestCs! <= targetCs;

  /// How far they have come, from 0 to 1.
  double get progress {
    final best = bestCs;
    final start = startCs ?? best;
    if (reached) return 1;
    if (best == null || start == null || start <= targetCs) return 0;
    return ((start - best) / (start - targetCs)).clamp(0, 1).toDouble();
  }

  /// "Best 29.90  ·  0.40 to go".
  String get status {
    final best = bestCs;
    if (best == null) return 'No time in this event yet';
    if (reached) return 'Goal reached with ${formatSwimTime(best)}!';
    return 'Best ${formatSwimTime(best)}  ·  '
        '${formatSwimTime(best - targetCs)} to go';
  }
}

/// Goals still open first, in the usual event order.
List<SwimGoal> sortGoals(Iterable<SwimGoal> goals) {
  final order = swimEvents('scm');
  int rank(SwimGoal g) =>
      (g.reached ? 1000 : 0) +
      order.indexOf(g.event) * 2 +
      (g.course == 'scm' ? 1 : 0);
  return goals.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
}

/// A swimmer's goals. The swimmer and their parents can set them
/// ([canEdit]); coaches only see them, and see nothing when there are
/// none. Hidden until the "my goals" SQL update has been run.
class SwimGoalsCard extends StatefulWidget {
  const SwimGoalsCard({
    super.key,
    required this.swimmerId,
    required this.title,
    required this.canEdit,
  });
  final String swimmerId;
  final String title;
  final bool canEdit;

  @override
  State<SwimGoalsCard> createState() => _SwimGoalsCardState();
}

class _SwimGoalsCardState extends State<SwimGoalsCard> {
  List<SwimGoal>? _goals;
  List<SwimResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await Future.wait([
        db.from('swim_goals').select().eq('swimmer_id', widget.swimmerId),
        db
            .from('swim_results')
            .select(swimResultColumns)
            .eq('swimmer_id', widget.swimmerId),
      ]);
      if (!mounted) return;
      setState(() {
        _results = [for (final r in rows[1]) SwimResult.fromRow(r)];
        _goals = sortGoals([
          for (final g in rows[0]) SwimGoal.fromRow(g, _results),
        ]);
      });
    } catch (_) {}
  }

  Map<String, dynamic> _key(String course, SwimEvent event) => {
    'p_swimmer_id': widget.swimmerId,
    'p_course': course,
    'p_stroke': event.stroke,
    'p_distance': event.distance,
  };

  Future<void> _edit(SwimGoal? goal) async {
    final answer = await showModalBottomSheet<GoalAnswer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SwimGoalSheet(goal: goal, results: _results),
    );
    if (answer == null || !mounted) return;
    final target = answer.targetCs;
    final ok = await runAction(
      context,
      () => target == null
          ? db.rpc(
              'delete_swim_goal',
              params: _key(answer.course, answer.event),
            )
          : db.rpc(
              'save_swim_goal',
              params: {
                ..._key(answer.course, answer.event),
                'p_target_cs': target,
              },
            ),
      done: target == null ? 'Goal removed.' : 'Goal saved.',
    );
    if (ok && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final goals = _goals;
    if (goals == null || (goals.isEmpty && !widget.canEdit)) {
      return const SizedBox.shrink();
    }
    return SwimGoalsView(
      title: widget.title,
      goals: goals,
      onAdd: widget.canEdit ? () => _edit(null) : null,
      onTap: widget.canEdit ? _edit : null,
    );
  }
}

/// [SwimGoalsCard] once everything is loaded.
class SwimGoalsView extends StatelessWidget {
  const SwimGoalsView({
    super.key,
    required this.title,
    required this.goals,
    this.onAdd,
    this.onTap,
  });
  final String title;
  final List<SwimGoal> goals;

  /// Null for people who can only look.
  final VoidCallback? onAdd;
  final ValueChanged<SwimGoal>? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(title, style: text.titleMedium),
                  if (onAdd case final add?)
                    CardLink(
                      label: 'Set a goal',
                      icon: Icons.flag_outlined,
                      onPressed: add,
                    ),
                ],
              ),
            ),
            if (goals.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Pick an event and a time to aim for.'),
              ),
            for (final g in goals) _row(context, g),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, SwimGoal g) {
    final text = Theme.of(context).textTheme;
    final c = BrandPalette.of(context);
    final tap = onTap;
    return InkWell(
      onTap: tap == null ? null : () => tap(g),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${g.event.label} ${g.course.toUpperCase()}',
                    style: text.titleSmall,
                  ),
                ),
                if (g.reached)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(Icons.check_circle, size: 18, color: c.success),
                  ),
                Text(
                  formatSwimTime(g.targetCs),
                  style: text.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: g.progress,
              minHeight: 10,
              borderRadius: BorderRadius.circular(5),
              backgroundColor: c.border,
              color: g.reached ? c.success : c.accent,
            ),
            const SizedBox(height: 4),
            Text(
              g.status,
              style: text.bodyMedium?.copyWith(
                color: g.reached ? c.success : c.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What was picked in [SwimGoalSheet]. No target = remove the goal.
typedef GoalAnswer = ({String course, SwimEvent event, int? targetCs});

/// Sets a new goal, or changes or removes [goal].
class SwimGoalSheet extends StatefulWidget {
  const SwimGoalSheet({super.key, this.goal, required this.results});
  final SwimGoal? goal;

  /// The swimmer's times, to show their best in the picked event.
  final List<SwimResult> results;

  @override
  State<SwimGoalSheet> createState() => _SwimGoalSheetState();
}

class _SwimGoalSheetState extends State<SwimGoalSheet> {
  late String _course =
      widget.goal?.course ?? widget.results.firstOrNull?.course ?? 'lcm';
  late SwimEvent? _event = widget.goal?.event;
  late final _time = TextEditingController(
    text: widget.goal == null ? '' : formatSwimTime(widget.goal!.targetCs),
  );

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final event = _event;
    final best = event == null
        ? null
        : swimsIn(widget.results, _course, event).firstOrNull?.timeCs;
    final target = parseSwimTime(_time.text);
    final tooSlow = best != null && target != null && target >= best;
    const gap = SizedBox(height: 16);
    return Padding(
      // Stays above the keyboard while typing.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              goal == null
                  ? 'Set a goal'
                  : '${goal.event.label} ${goal.course.toUpperCase()}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            gap,
            if (goal == null) ...[
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final c in const ['lcm', 'scm'])
                    ButtonSegment(value: c, label: Text(courseShort(c))),
                ],
                selected: {_course},
                onSelectionChanged: (s) => setState(() {
                  _course = s.first;
                  if (!swimEvents(_course).contains(_event)) _event = null;
                }),
              ),
              gap,
              DropdownMenu<SwimEvent>(
                // Rebuilt when the course changes, so the list is right.
                key: ValueKey(_course),
                expandedInsets: EdgeInsets.zero,
                menuHeight: 320,
                label: const Text('Event'),
                initialSelection: _event,
                dropdownMenuEntries: [
                  for (final e in swimEvents(_course))
                    DropdownMenuEntry(value: e, label: e.label),
                ],
                onSelected: (e) => setState(() => _event = e),
              ),
              gap,
            ],
            TextField(
              controller: _time,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                labelText: 'Target time',
                hintText: 'e.g. 1:05.42 or 29.84',
                helperText: best == null
                    ? (event == null ? null : 'No time in this event yet')
                    : target == null || tooSlow
                    ? 'Best time: ${formatSwimTime(best)}'
                    : 'Best time: ${formatSwimTime(best)}. '
                          'That\'s ${formatSwimTime(best - target)} faster.',
                errorText: _time.text.trim().isNotEmpty && target == null
                    ? 'Type minutes:seconds.hundredths, like 1:05.42'
                    : tooSlow
                    ? 'Pick a time faster than ${formatSwimTime(best)}'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            gap,
            FilledButton(
              onPressed: event == null || target == null || tooSlow
                  ? null
                  : () => Navigator.pop(context, (
                      course: _course,
                      event: event,
                      targetCs: target,
                    )),
              child: const Text('Save goal'),
            ),
            if (goal != null)
              TextButton(
                onPressed: () => Navigator.pop(context, (
                  course: goal.course,
                  event: goal.event,
                  targetCs: null,
                )),
                child: const Text('Remove this goal'),
              ),
          ],
        ),
      ),
    );
  }
}
