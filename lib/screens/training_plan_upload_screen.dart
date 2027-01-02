import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../club_logo/image_picker_io.dart'
    if (dart.library.js_interop) '../club_logo/image_picker_web.dart'
    as picker;
import '../export/export.dart' show saveBytesFile;
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../training_plan.dart';
import '../training_plan_excel.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/training_plan_parts.dart';
import 'training_plan_screen.dart' show PlanTable;

/// Opens the phone's or browser's file picker. Tests put their own here.
@visibleForTesting
Future<({String name, Uint8List bytes})?> Function() pickPlanExcel =
    picker.pickExcelFile;

/// Saves the template on the phone or computer. Tests put their own here.
@visibleForTesting
Future<void> Function(String name, Uint8List bytes, String type) savePlanFile =
    saveBytesFile;

/// The two ways to upload a plan: the Excel template, which fits any plan,
/// and a PDF with a table for each week. Closes with true when a plan was
/// saved.
class UploadPlanScreen extends StatefulWidget {
  const UploadPlanScreen({super.key, required this.club, this.today});
  final Membership club;

  /// Only for tests.
  final DateTime? today;

  @override
  State<UploadPlanScreen> createState() => _UploadPlanScreenState();
}

class _UploadPlanScreenState extends State<UploadPlanScreen> {
  late Future<List<Group>> _groups = _load();
  late DateTime _first;
  int _weeks = 12;

  /// What is wrong with the file picked last.
  String? _problem;
  bool _busy = false;

  Future<List<Group>> _load() async {
    final (rows, span) = await (
      db.from('groups').select().eq('club_id', widget.club.clubId),
      loadPlanSpan(widget.club.clubId),
    ).wait;
    // Next Monday, or the Monday after the plan there is now.
    final today = dateOnly(widget.today);
    final last = span?.last;
    final monday = weekStart(
      last != null && last.isAfter(today) ? last : today,
    );
    _first = DateTime(monday.year, monday.month, monday.day + 7);
    return sortGroups([for (final r in rows) Group.fromRow(r)]);
  }

  /// The Saturday the template ends on.
  DateTime get _last {
    final m = weekStart(_first);
    return DateTime(m.year, m.month, m.day + 7 * _weeks - 2);
  }

  Future<void> _pickFirst() async {
    final today = dateOnly(widget.today);
    final day = await showDatePicker(
      context: context,
      initialDate: _first,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3),
      helpText: 'When does the plan start?',
    );
    if (day != null && mounted) setState(() => _first = day);
  }

  Future<void> _getTemplate(List<Group> groups) => runAction(
    context,
    () => savePlanFile(
      'Training plan from ${dbDate(_first)}.xlsx',
      buildPlanTemplate(
        groups: [for (final g in groups) g.name],
        first: _first,
        last: _last,
      ),
      xlsxMimeType,
    ),
  );

  /// Picks and reads a file, then opens the check page. [read] gives null
  /// when nothing was picked, and a text when something is wrong.
  Future<void> _upload(
    Future<Object?> Function() read,
    String notReadable,
  ) async {
    setState(() {
      _problem = null;
      _busy = true;
    });
    Object? result;
    try {
      result = await read();
    } catch (_) {
      result = notReadable;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result is String) _problem = result;
    });
    if (result is! (String, ParsedPlan)) return;
    final (fileName, plan) = result;
    final navigator = Navigator.of(context);
    final saved = await navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            CheckPlanScreen(club: widget.club, plan: plan, fileName: fileName),
      ),
    );
    if (saved == true && mounted) navigator.pop(true);
  }

  void _uploadExcel() => _upload(
    () async {
      final file = await pickPlanExcel();
      if (file == null) return null;
      final plan = parsePlanExcel(file.bytes);
      if (plan == null) {
        return '${file.name} is not the SwimHQ template. It needs a sheet '
            'with the headings Date, Group and Training.';
      }
      if (plan.groups.isEmpty) {
        return [
          'No training found in ${file.name}. Fill in the template first.',
          ...plan.problems.take(3),
        ].join('\n');
      }
      return (file.name, plan);
    },
    'That file can\'t be read. Save it as an Excel file (.xlsx) and try again.',
  );

  void _uploadPdf() => _upload(
    () async {
      final file = await pickPdfWords();
      if (file == null) return null;
      final plan = parseTrainingPlan(file.pagesJson, fileName: file.fileName);
      if (plan.groups.isEmpty) {
        return 'No training plan found in ${file.fileName}. Use the Excel '
            'template instead: it works for any plan.';
      }
      return (file.fileName, plan);
    },
    'Could not read that PDF. Check that it opens on this device and that '
    'you are online, then try again.',
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: const Text('Upload a plan'),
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
          if (groups.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Add your training groups first, then the plan.'),
            );
          }
          final style = OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(tapHeight),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              if (_problem != null) ...[
                TitledCard(
                  title: 'That didn\'t work',
                  icon: Icon(
                    Icons.error_outline,
                    color: BrandPalette.of(context).danger,
                  ),
                  child: Text(_problem!),
                ),
                const SizedBox(height: 16),
              ],
              TitledCard(
                title: 'Excel template',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Works for any plan. Your groups and the dates are '
                      'filled in already. Add the training, metres and goals '
                      'in Excel or Google Sheets.',
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      style: style,
                      onPressed: _pickFirst,
                      child: Text('Starts ${longDay(_first)}'),
                    ),
                    const SizedBox(height: 10),
                    PickMenu<int>(
                      label: 'How many weeks',
                      options: [
                        for (final n in const [4, 8, 12, 16, 20, 26, 39, 52])
                          (n, '$n weeks'),
                      ],
                      selected: _weeks,
                      onSelected: (n) => setState(() => _weeks = n),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Ends ${longDay(_last)}, ${_last.year}',
                      style: quietText(context),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: style,
                      onPressed: () => _getTemplate(groups),
                      icon: const Icon(Icons.download),
                      label: const Text('Get the template'),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(tapHeight),
                      ),
                      onPressed: _busy ? null : _uploadExcel,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Upload the filled-in template'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TitledCard(
                title: 'PDF',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Only works when every week is a table under a heading '
                      'like "Week 1: January 4 to 9", with a row for each '
                      'group and a column for each day.',
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: style,
                      onPressed: _busy ? null : _uploadPdf,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Upload a PDF'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'You can check everything before it is saved.',
                style: quietText(context),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// What was read from the file. Nothing is saved before the coach taps Save.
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

/// The plan as read, week by week, to hold next to the file.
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
