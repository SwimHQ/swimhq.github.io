import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../training_plan.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import 'training_plan_screen.dart' show PlanTable;

/// Lets the head coach pick a plan PDF, check what was read, and save it.
/// Returns true when it was saved.
Future<bool> uploadTrainingPlan(BuildContext context, Membership club) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 10)),
    );
  PickedPdfWords? picked;
  final ParsedPlan plan;
  try {
    picked = await pickPdfWords();
    if (picked == null) return false;
    plan = parseTrainingPlan(picked.pagesJson, fileName: picked.fileName);
  } catch (_) {
    say(
      'Could not read that PDF. Check that it opens on this device and '
      'that you are online, then try again.',
    );
    return false;
  }
  if (!context.mounted) return false;
  if (plan.groups.isEmpty) {
    say(
      'No training plan found in ${picked.fileName}. It needs a table for '
      'each week under a heading like "Week 1: January 4 to 9", with a row '
      'for each group and a column for each day. You can also type the plan '
      'in: tap a day.',
    );
    return false;
  }
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) =>
          CheckPlanScreen(club: club, plan: plan, fileName: picked!.fileName),
    ),
  );
  return saved == true;
}

/// What was read from the PDF. Nothing is saved before the coach taps Save.
class CheckPlanScreen extends StatefulWidget {
  const CheckPlanScreen({
    super.key,
    required this.club,
    required this.plan,
    required this.fileName,
  });
  final Membership club;
  final ParsedPlan plan;
  final String fileName;

  @override
  State<CheckPlanScreen> createState() => _CheckPlanScreenState();
}

class _CheckPlanScreenState extends State<CheckPlanScreen> {
  late Future<List<Group>> _groups = _load();

  /// The club's group for each of the plan's, by the plan's name. Null
  /// leaves that one out.
  final Map<String, String?> _match = {};
  bool _saving = false;

  Future<List<Group>> _load() async {
    final rows = await db
        .from('groups')
        .select()
        .eq('club_id', widget.club.clubId);
    final groups = sortGroups([for (final r in rows) Group.fromRow(r)]);
    for (final g in widget.plan.groups) {
      final id = matchPlanGroup(g, [
        for (final c in groups) (id: c.id, name: c.name),
      ]);
      // Never two of the plan's groups in one of the club's.
      _match[g.name] = _match.containsValue(id) ? null : id;
    }
    return groups;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_training_plan',
        params: {
          'p_club_id': widget.club.clubId,
          'p_days': [
            for (final g in widget.plan.groups)
              if (_match[g.name] case final id?)
                for (final d in g.days) d.toRow(id),
          ],
          'p_weeks': [
            for (final e in widget.plan.weekNotes.entries)
              {'monday': dbDate(e.key), 'note': e.value},
          ],
        },
      ),
      done: 'Training plan saved.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) navigator.pop(true);
  }

  String _date(DateTime d) => '${monthName(d.month)} ${d.day}';

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text('Check the plan'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        maxWidth: 640,
        child: FutureBuilder<List<Group>>(
          future: _groups,
          builder: (context, snapshot) {
            final groups = snapshot.data;
            if (groups == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() {
                  _groups = _load();
                }),
              );
            }
            final picked = _match.values.nonNulls.toList();
            final twice = picked.length != picked.toSet().length;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Text(widget.fileName, style: text.titleMedium),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: LinedRows(
                    rows: [
                      _found(
                        '${plan.weeks} ${plan.weeks == 1 ? 'week' : 'weeks'}',
                        '${_date(plan.first)} to ${_date(plan.last)}, '
                            '${plan.last.year}',
                      ),
                      _found(
                        '${plan.goals} daily goals',
                        plan.noTraining.isEmpty
                            ? 'For ${plan.groups.length} groups'
                            : 'No training on '
                                  '${plan.noTraining.map(_date).join(', ')}',
                      ),
                    ],
                  ),
                ),
                if (plan.problems.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  TitledCard(
                    title: 'Please check these',
                    icon: Icon(
                      Icons.error_outline,
                      color: BrandPalette.of(context).warning,
                    ),
                    child: Text(
                      [
                        ...plan.problems.take(10),
                        if (plan.problems.length > 10)
                          'And ${plan.problems.length - 10} more.',
                      ].join('\n'),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TitledCard(
                  title: 'Your groups',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final g in plan.groups)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              Expanded(flex: 2, child: Text(g.name)),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                child: PickMenu<String?>(
                                  label: 'Group for ${g.name}',
                                  options: [
                                    for (final c in groups) (c.id, c.name),
                                    (null, 'Leave out'),
                                  ],
                                  selected: _match[g.name],
                                  onSelected: (id) =>
                                      setState(() => _match[g.name] = id),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (twice)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Two of these go to the same group. Pick a '
                            'different one.',
                            style: TextStyle(
                              color: BrandPalette.of(context).dangerText,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(tapHeight),
                  ),
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => _LookThrough(plan: plan)),
                  ),
                  child: const Text('Look through the weeks'),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(tapHeight),
                  ),
                  onPressed: _saving || twice || picked.isEmpty ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save the plan'),
                ),
                const SizedBox(height: 12),
                Text(
                  'Only coaches can see it. If there is a plan already, this '
                  'one replaces its days from today on. Days that are over '
                  'stay as they are.',
                  style: quietText(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _found(String title, String under) => ListTile(
    leading: Icon(Icons.check, color: BrandPalette.of(context).success),
    title: Text(title),
    subtitle: Text(under),
  );
}

/// The plan as read, week by week, to hold next to the PDF.
class _LookThrough extends StatefulWidget {
  const _LookThrough({required this.plan});
  final ParsedPlan plan;

  @override
  State<_LookThrough> createState() => _LookThroughState();
}

class _LookThroughState extends State<_LookThrough> {
  late DateTime _monday = weekStart(widget.plan.first);

  void _move(int weeks) => setState(() {
    _monday = DateTime(_monday.year, _monday.month, _monday.day + 7 * weeks);
  });

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final sunday = DateTime(_monday.year, _monday.month, _monday.day + 6);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          'Week ${weekNumber(plan.first, _monday)}: ${weekDates(_monday)}',
        ),
        actions: [
          IconButton(
            tooltip: 'Week before',
            onPressed: _monday.isAfter(plan.first) ? () => _move(-1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Week after',
            onPressed: sunday.isBefore(plan.last) ? () => _move(1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (plan.weekNotes[_monday] case final note?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(note, style: Theme.of(context).textTheme.titleMedium),
            ),
          PlanTable(
            monday: _monday,
            groups: [
              for (final g in plan.groups)
                Group(id: g.name, name: g.name, level: 1),
            ],
            plan: [
              for (final g in plan.groups)
                for (final d in g.days)
                  if (weekStart(d.day) == _monday)
                    PlanDay(
                      groupId: g.name,
                      day: d.day,
                      focus: d.focus,
                      from: d.from,
                      to: d.to,
                      optional: d.optional,
                      goal: d.goal,
                    ),
            ],
          ),
        ],
      ),
    );
  }
}
