import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../training_plan.dart';
import 'brand_parts.dart';
import 'common.dart';

/// The first and last day of a club's plan, both null when it has none yet.
typedef PlanSpan = ({DateTime? first, DateTime? last});

/// Null when the plan can't be read, e.g. before its SQL update is run: the
/// screens then leave it out.
Future<PlanSpan?> loadPlanSpan(String clubId) async {
  try {
    final rows = await db.rpc(
      'training_plan_span',
      params: {'p_club_id': clubId},
    ) as List?;
    if (rows == null) return null;
    final r = rows.firstOrNull as Map<String, dynamic>?;
    return (
      first: DateTime.tryParse(r?['first_day'] as String? ?? ''),
      last: DateTime.tryParse(r?['last_day'] as String? ?? ''),
    );
  } catch (_) {
    return null;
  }
}

/// Every group's plan from [from] to [to].
Future<List<PlanDay>> loadPlanDays(
  String clubId,
  DateTime from,
  DateTime to,
) async => [
  for (final r in await selectAllRows(
    () => db
        .from('training_plan_days')
        .select()
        .eq('club_id', clubId)
        .gte('day', dbDate(from))
        .lte('day', dbDate(to))
        .order('day')
        .order('group_id'),
  ))
    PlanDay.fromRow(r),
];

/// What every group swam from [from] to [to].
Future<List<SwumDay>> loadSwum(
  String clubId,
  DateTime from,
  DateTime to,
) async => [
  for (final r in await selectAllRows(
    () => db
        .from('training_swum')
        .select()
        .eq('club_id', clubId)
        .gte('day', dbDate(from))
        .lte('day', dbDate(to))
        .order('day')
        .order('group_id'),
  ))
    SwumDay.fromRow(r),
];

/// The plan of one day by group id. Empty when it can't be read, so the
/// dashboard and attendance always open.
Future<Map<String, PlanDay>> loadPlanOfDay(String clubId, DateTime day) async {
  try {
    return {for (final d in await loadPlanDays(clubId, day, day)) d.groupId: d};
  } catch (_) {
    return const {};
  }
}

/// The sessions that end their group's day: a day's plan counts morning and
/// afternoon together, so it is shown and asked about once, at the last one.
Set<String> lastSessionsOfDay(Iterable<SessionOverview> sessions) {
  final last = <(String, DateTime), SessionOverview>{};
  for (final s in sessions) {
    if (s.cancelled) continue;
    final key = (s.groupId, dateOnly(s.date));
    final other = last[key];
    if (other == null || s.start > other.start) last[key] = s;
  }
  return {for (final s in last.values) s.sessionId};
}

/// A light colour for each kind of training, as in most printed plans.
Color _tint(String focus) => switch (focus.toLowerCase()) {
  'technique' => const Color(0xFFFBF3CF),
  'easy' || 'no training' => const Color(0xFFEEF3F6),
  'aerobic' => const Color(0xFFDFF0EA),
  'threshold' => const Color(0xFFFDE8D4),
  'im' => const Color(0xFFFBE6C0),
  'vo2' => const Color(0xFFFBD9D3),
  'race pace' => const Color(0xFFDFE3F7),
  'power' => const Color(0xFFE0D2F1),
  'test' => const Color(0xFFF6DCEA),
  'meet' => const Color(0xFFF6D5D7),
  _ => const Color(0xFFEBE5F6),
};

/// [focus]'s colour behind text, toned down in dark mode.
Color planColour(BuildContext context, String focus) =>
    Theme.of(context).brightness == Brightness.dark
    ? Color.alphaBlend(
        _tint(focus).withValues(alpha: 0.16),
        BrandPalette.of(context).surface,
      )
    : _tint(focus);

/// One day's plan: the focus and metres, then the goal.
class PlanBox extends StatelessWidget {
  const PlanBox({super.key, required this.plan, this.note});
  final PlanDay plan;

  /// A last line, in grey.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final strong = Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontWeight: FontWeight.w600);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: planColour(context, plan.focus),
        borderRadius: BorderRadius.circular(BrandRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(plan.focus, style: strong),
              if (plan.metres != null)
                Text(
                  '${plan.metres}${plan.optional ? ', optional' : ''}',
                  style: strong,
                ),
            ],
          ),
          if (plan.goal.isNotEmpty) Text(plan.goal),
          if (note != null) Text(note!, style: quietText(context)),
        ],
      ),
    );
  }
}

/// Saves what a group swam.
Future<void> _saveSwum(
  String groupId,
  DateTime day,
  int? from, [
  int? to,
  String? note,
]) => db.rpc(
  'save_training_swum',
  params: {
    'p_group_id': groupId,
    'p_day': dbDate(day),
    'p_metres_from': from,
    'p_metres_to': to,
    'p_note': note,
  },
);

/// After attendance is saved: asks whether the groups swam what was
/// planned. Closing it without an answer saves nothing.
Future<void> askWhatTheySwam(
  BuildContext context,
  List<({String groupId, String groupName, PlanDay plan})> groups,
) async {
  if (groups.isEmpty) return;
  final one = groups.length == 1 ? groups.first : null;
  final text = Theme.of(context).textTheme;
  final asPlanned = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              one == null
                  ? 'Did they swim as planned?'
                  : 'Did ${one.groupName} swim ${one.plan.metres}?',
              style: text.titleLarge,
            ),
            const SizedBox(height: 4),
            if (one != null)
              Text('Attendance is saved.', style: quietText(context))
            else
              for (final g in groups)
                Text(
                  '${g.groupName}: ${g.plan.metres}',
                  style: quietText(context),
                ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(tapHeight),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes, as planned'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(tapHeight),
              ),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Different'),
            ),
          ],
        ),
      ),
    ),
  );
  if (asPlanned == null || !context.mounted) return;
  if (asPlanned) {
    await runAction(context, () async {
      for (final g in groups) {
        await _saveSwum(g.groupId, g.plan.day, g.plan.from, g.plan.to);
      }
    }, done: 'Metres saved.');
    return;
  }
  for (final g in groups) {
    if (!context.mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SwumScreen(
          groupId: g.groupId,
          groupName: g.groupName,
          day: g.plan.day,
          plan: g.plan,
        ),
      ),
    );
  }
}

/// Reads "3,200", "3200 m" or "1,000-1,300". Null when it isn't metres, or
/// more than anyone swims in a day.
({int from, int to})? parseMetres(String text, {bool range = true}) {
  final m = RegExp(r'^(\d+)(?:-(\d+))?m?$')
      .firstMatch(text.replaceAll(RegExp(r'[,\s]'), '').toLowerCase());
  if (m == null || m[2] != null && !range) return null;
  final from = int.tryParse(m[1]!);
  final to = m[2] == null ? from : int.tryParse(m[2]!);
  if (from == null || to == null || to < from || to > 50000) return null;
  return (from: from, to: to);
}

/// The boxes of a short form, with Save under them.
class PlanFormPage extends StatelessWidget {
  const PlanFormPage({
    super.key,
    required this.title,
    required this.groupName,
    required this.day,
    required this.onSave,
    required this.children,
    this.after = const [],
  });
  final String title;
  final String groupName;
  final DateTime day;
  final VoidCallback onSave;
  final List<Widget> children;

  /// Other buttons, under Save.
  final List<Widget> after;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Text(title),
      actions: const [TopBarEnd()],
    ),
    body: PageWidth(
      maxWidth: 560,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(groupName, style: Theme.of(context).textTheme.titleMedium),
          Text(longDay(day), style: quietText(context)),
          const SizedBox(height: 16),
          for (final child in children) ...[child, const SizedBox(height: 16)],
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(tapHeight),
            ),
            onPressed: onSave,
            child: const Text('Save'),
          ),
          for (final b in after) ...[const SizedBox(height: 10), b],
        ],
      ),
    ),
  );
}

/// "Thursday, January 7".
String longDay(DateTime d) =>
    '${weekdayNames[d.weekday - 1]}, ${monthName(d.month)} ${d.day}';

final metreKeys = FilteringTextInputFormatter.allow(RegExp('[0-9, -]'));

/// What a group swam on a day: the metres, and a note for the coaches.
class SwumScreen extends StatefulWidget {
  const SwumScreen({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.day,
    this.plan,
    this.swum,
  });
  final String groupId;
  final String groupName;
  final DateTime day;
  final PlanDay? plan;
  final SwumDay? swum;

  @override
  State<SwumScreen> createState() => _SwumScreenState();
}

class _SwumScreenState extends State<SwumScreen> {
  late final _metres = TextEditingController(
    text: switch (widget.swum) {
      null => '',
      final s when s.from == s.to => withCommas(s.from),
      final s => '${withCommas(s.from)}-${withCommas(s.to)}',
    },
  );
  late final _note = TextEditingController(text: widget.swum?.note);
  String? _error;

  @override
  void dispose() {
    _metres.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final m = parseMetres(_metres.text);
    if (m == null) {
      setState(() => _error = 'Write the metres, for example 3,200.');
      return;
    }
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => _saveSwum(
        widget.groupId,
        widget.day,
        m.from,
        m.to,
        _note.text.trim(),
      ),
      done: 'Metres saved.',
    );
    if (ok) navigator.pop(true);
  }

  Future<void> _remove() async {
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => _saveSwum(widget.groupId, widget.day, null),
      done: 'Metres taken away.',
    );
    if (ok) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) => PlanFormPage(
    title: 'What did you swim?',
    groupName: widget.groupName,
    day: widget.day,
    onSave: _save,
    after: [
      if (widget.swum != null)
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(tapHeight),
          ),
          onPressed: _remove,
          child: const Text('Take these metres away'),
        ),
    ],
    children: [
      TextField(
        controller: _metres,
        autofocus: widget.swum == null,
        keyboardType: TextInputType.datetime,
        inputFormatters: [metreKeys],
        decoration: InputDecoration(
          labelText: 'Metres in the whole day',
          helperText: widget.plan?.metres == null
              ? null
              : 'Planned: ${widget.plan!.metres}',
          errorText: _error,
        ),
      ),
      TextField(
        controller: _note,
        maxLength: 300,
        minLines: 1,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Note, if you like',
          helperText: 'Only coaches can see this.',
        ),
      ),
    ],
  );
}
