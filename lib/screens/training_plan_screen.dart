import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../playday.dart';
import '../settings/settings_button.dart';
import '../training_plan.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/training_plan_parts.dart';
import 'training_plan_upload_screen.dart';

/// The coaches' training plan: one group and one week at a time, kept calm
/// on purpose. Tap a day for its goal, what was swum, and to change it. On
/// wide screens the day is beside the week.
class TrainingPlanScreen extends StatefulWidget {
  const TrainingPlanScreen({super.key, required this.club, this.today});
  final Membership club;

  /// Only for tests and pictures.
  final DateTime? today;

  @override
  State<TrainingPlanScreen> createState() => _TrainingPlanScreenState();
}

/// What the page needs for one week, for every group.
typedef _Week = ({
  List<Group> groups,
  PlanSpan span,
  List<PlanDay> plan,
  List<SwumDay> swum,
  String? note,
  List<Playday> playday,
});

/// From this width the day is shown beside the week.
const _besideWidth = 900.0;

class _TrainingPlanScreenState extends State<TrainingPlanScreen> {
  /// The group looked at last, so it is still picked the next time.
  static final Map<String, String> _lastGroup = {};

  late final DateTime _today = dateOnly(widget.today);

  /// Null until the plan is read: then this week, or the plan's first or
  /// last week when today is outside it.
  DateTime? _monday;
  DateTime? _day;
  late Future<_Week> _week = _load();

  /// The week on screen while the next one loads.
  _Week? _shown;

  String get _clubId => widget.club.clubId;

  Future<_Week> _load() async {
    final span = await loadPlanSpan(_clubId) ?? (first: null, last: null);
    final monday = _monday ??= () {
      final first = span.first, last = span.last;
      if (first != null && _today.isBefore(first)) return weekStart(first);
      if (last != null && _today.isAfter(last)) return weekStart(last);
      return weekStart(_today);
    }();
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    final (groups, plan, swum, notes, playday) = await (
      db.from('groups').select().eq('club_id', _clubId),
      loadPlanDays(_clubId, monday, sunday),
      loadSwum(_clubId, monday, sunday),
      db
          .from('training_plan_weeks')
          .select()
          .eq('club_id', _clubId)
          .eq('monday', dbDate(monday)),
      monday == weekStart(_today)
          ? _loadPlayday()
          : Future.value(const <Playday>[]),
    ).wait;
    return (
      groups: sortGroups([for (final g in groups) Group.fromRow(g)]),
      span: span,
      plan: plan,
      swum: swum,
      note: notes.firstOrNull?['note'] as String?,
      playday: playday,
    );
  }

  /// This week's Saturday race, as the swimmers see it.
  Future<List<Playday>> _loadPlayday() async {
    try {
      final rows =
          await db.rpc('club_playday', params: {'p_club_id': _clubId}) as List;
      return [for (final r in rows) Playday.fromRow(r)];
    } catch (_) {
      return const [];
    }
  }

  void _reload() => setState(() {
    _week = _load();
  });

  void _showWeek(DateTime monday) => setState(() {
    _monday = monday;
    _day = null;
    _week = _load();
  });

  void _move(int weeks) {
    final m = _monday!;
    _showWeek(DateTime(m.year, m.month, m.day + 7 * weeks));
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted) _reload();
  }

  Future<void> _upload() async {
    final saved = await uploadTrainingPlan(context, widget.club);
    if (!saved || !mounted) return;
    _monday = null;
    _day = null;
    _reload();
  }

  Group _group(_Week w) => w.groups.firstWhere(
    (g) => g.id == _lastGroup[_clubId],
    orElse: () => w.groups.first,
  );

  Future<void> _seeAllWeeks(_Week w) async {
    final picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(
        builder: (_) => _AllWeeksScreen(
          clubId: _clubId,
          group: _group(w),
          first: w.span.first!,
          last: w.span.last!,
        ),
      ),
    );
    if (picked != null && mounted) _showWeek(picked);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text('Training plan'),
        actions: [
          if (widget.club.isHeadCoach)
            IconButton(
              tooltip: 'Upload a plan',
              icon: const Icon(Icons.upload_file),
              onPressed: _upload,
            ),
          const TopBarEnd(),
        ],
      ),
      body: FutureBuilder<_Week>(
        future: _week,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData) {
            _shown = snapshot.data;
          }
          final w = _shown;
          if (w == null || snapshot.hasError) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          if (w.groups.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Add your training groups first, then the plan.'),
            );
          }
          final beside = width >= _besideWidth;
          return PageWidth(
            maxWidth: beside ? 1120 : 640,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: beside ? _sideways(w) : _upright(w),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _spaced(List<Widget> cards) => [
    for (final (i, card) in cards.indexed) ...[
      if (i > 0) const SizedBox(height: 16),
      card,
    ],
  ];

  List<Widget> _upright(_Week w) => _spaced([
    if (w.span.first == null) _emptyCard(),
    _groupAndWeek(w),
    _days(w, (day) => _push(_dayScreen(w, day))),
    ..._totals(w),
    _links(w),
  ]);

  List<Widget> _sideways(_Week w) {
    final monday = _monday!;
    final day =
        _day ??
        (monday == weekStart(_today) && _today.weekday < DateTime.sunday
            ? _today
            : monday);
    return [
      if (w.span.first == null) ...[_emptyCard(), const SizedBox(height: 16)],
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _spaced([
                _groupAndWeek(w),
                _days(w, (d) => setState(() => _day = d), selected: day),
              ]),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _spaced([
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    longDay(day),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                _DayDetails(
                  club: widget.club,
                  group: _group(w),
                  day: day,
                  today: _today,
                  plan: _planOf(w, day),
                  swum: _swumOf(w, day),
                  onChanged: _reload,
                ),
                ..._totals(w),
                _links(w),
              ]),
            ),
          ),
        ],
      ),
    ];
  }

  PlanDay? _planOf(_Week w, DateTime day) {
    final id = _group(w).id;
    return w.plan.where((p) => p.groupId == id && p.day == day).firstOrNull;
  }

  SwumDay? _swumOf(_Week w, DateTime day) {
    final id = _group(w).id;
    return w.swum.where((s) => s.groupId == id && s.day == day).firstOrNull;
  }

  Widget _dayScreen(_Week w, DateTime day) =>
      _DayScreen(club: widget.club, group: _group(w), day: day, today: _today);

  Widget _emptyCard() => TitledCard(
    title: 'No training plan yet',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Text(
          widget.club.isHeadCoach
              ? 'Upload your plan as a PDF, or tap a day below to type it '
                    'in. Only coaches can see it.'
              : 'The head coach can upload one. You can also tap a day below '
                    'to type it in. Only coaches can see it.',
        ),
        if (widget.club.isHeadCoach) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(tapHeight, tapHeight),
            ),
            onPressed: _upload,
            icon: const Icon(Icons.upload_file),
            label: const Text('Upload a plan'),
          ),
        ],
      ],
    ),
  );

  Widget _groupAndWeek(_Week w) {
    final monday = _monday!;
    final first = w.span.first, last = w.span.last;
    final inPlan =
        first != null &&
        last != null &&
        !monday.isBefore(weekStart(first)) &&
        !monday.isAfter(last);
    final text = Theme.of(context).textTheme;
    final easy = w.plan.any((p) => p.groupId == _group(w).id && p.easyWeek);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PickMenu<String>(
          label: 'Group',
          options: [for (final g in w.groups) (g.id, g.name)],
          selected: _group(w).id,
          onSelected: (id) => setState(() => _lastGroup[_clubId] = id),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Week before',
              onPressed: () => _move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Column(
                children: [
                  if (inPlan)
                    Text(
                      'Week ${weekNumber(first, monday)}'
                      '${easy ? ', easy week' : ''}',
                      textAlign: TextAlign.center,
                      style: text.titleMedium,
                    ),
                  Text(
                    weekDates(monday),
                    textAlign: TextAlign.center,
                    style: inPlan ? quietText(context) : text.titleMedium,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Week after',
              onPressed: () => _move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (w.note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              w.note!,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  Widget _days(_Week w, void Function(DateTime) onTap, {DateTime? selected}) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final monday = _monday!;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: LinedRows(
        rows: [
          for (var i = 0; i < 7; i++)
            if (DateTime(monday.year, monday.month, monday.day + i)
                case final day
                // Sunday only when something is planned.
                when i < 6 || _planOf(w, day) != null)
              _dayRow(
                day: day,
                plan: _planOf(w, day),
                swum: _swumOf(w, day),
                picked: day == selected,
                onTap: () => onTap(day),
                c: c,
                text: text,
              ),
        ],
      ),
    );
  }

  Widget _dayRow({
    required DateTime day,
    required PlanDay? plan,
    required SwumDay? swum,
    required bool picked,
    required VoidCallback onTap,
    required BrandPalette c,
    required TextTheme text,
  }) {
    final asPlanned = swum != null && swum.matches(plan);
    final under = [
      if (swum != null && !asPlanned)
        'Swam ${plan?.metres == null ? swum.metres : '${swum.metres} of ${plan!.metres}'}'
      else if (plan?.metres case final m?)
        plan!.optional ? '$m, optional' : m,
      if (plan != null && plan.changed) 'changed',
    ].join(', ');
    final today = day == _today;
    return Semantics(
      selected: picked,
      child: Material(
        color: picked ? c.blueTint : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          weekdayShort(day.weekday),
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: today ? c.accent : null,
                          ),
                        ),
                        Text('${day.day}', style: quietText(context)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan?.focus ?? 'Nothing planned',
                          style: plan == null
                              ? quietText(context)
                              : text.titleMedium?.copyWith(height: 1.3),
                        ),
                        if (under.isNotEmpty)
                          Text(under, style: quietText(context)),
                      ],
                    ),
                  ),
                  if (swum != null) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.check,
                      size: 20,
                      color: asPlanned ? c.success : c.secondaryText,
                      semanticLabel: 'Metres saved',
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, size: 22, color: c.secondaryText),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _totals(_Week w) {
    final id = _group(w).id;
    final plan = [
      for (final p in w.plan)
        if (p.groupId == id) p,
    ];
    final planned = plannedMetres(plan);
    final swum = swumMetres(w.swum.where((s) => s.groupId == id), plan);
    final started = !_monday!.isAfter(_today);
    final race = w.playday.where((p) => p.groupIds.contains(id)).firstOrNull;
    return [
      if (planned.to > 0)
        _ValueCard(
          title: started ? 'Swum this week' : 'Planned this week',
          value: started ? formatMetres(swum.from, swum.to) : null,
          rest: started
              ? 'of ${formatMetres(planned.from, planned.to)}'
              : formatMetres(planned.from, planned.to),
          bar: started ? swum.to / planned.to : null,
        ),
      if (race != null)
        _ValueCard(
          title: 'Play day',
          value: race.alwaysFun || race.percent == null
              ? null
              : '${race.percent}%',
          rest: race.alwaysFun
              ? 'Every Saturday is fun'
              : race.percent == null
              ? 'goal ${race.goal}%'
              : 'of the ${race.goal}% goal',
          // Groups that race together share one percentage.
          under: race.alwaysFun || race.groupNames.length < 2
              ? null
              : 'Together: ${race.names}',
        ),
    ];
  }

  Widget _links(_Week w) => Wrap(
    alignment: WrapAlignment.spaceEvenly,
    spacing: 16,
    children: [
      if (w.span.first != null) ...[
        CardLink(
          label: 'See all ${weekNumber(w.span.first!, w.span.last!)} weeks',
          onPressed: () => _seeAllWeeks(w),
        ),
        CardLink(
          label: 'All groups this week',
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => _AllGroupsScreen(
                monday: _monday!,
                note: w.note,
                groups: w.groups,
                plan: w.plan,
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// One line: a title, and a number with the rest in grey.
class _ValueCard extends StatelessWidget {
  const _ValueCard({
    required this.title,
    required this.value,
    required this.rest,
    this.bar,
    this.under,
  });
  final String title;
  final String? value;
  final String rest;
  final double? bar;
  final String? under;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(title, style: text.titleMedium),
                Text.rich(
                  TextSpan(
                    children: [
                      if (value != null)
                        TextSpan(
                          text: '$value ',
                          style: TextStyle(
                            color: c.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      TextSpan(text: rest),
                    ],
                  ),
                  style: quietText(context),
                ),
              ],
            ),
            if (bar != null) ...[
              const SizedBox(height: 8),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: bar!.clamp(0, 1).toDouble(),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: c.border,
                ),
              ),
            ],
            if (under != null) ...[
              const SizedBox(height: 2),
              Text(under!, style: quietText(context)),
            ],
          ],
        ),
      ),
    );
  }
}

/// One day of one group: its goal, what was swum, and a way to change each.
class _DayDetails extends StatelessWidget {
  const _DayDetails({
    required this.club,
    required this.group,
    required this.day,
    required this.today,
    required this.plan,
    required this.swum,
    required this.onChanged,
  });
  final Membership club;
  final Group group;
  final DateTime day;
  final DateTime today;
  final PlanDay? plan;
  final SwumDay? swum;
  final VoidCallback onChanged;

  Future<void> _open(BuildContext context, Widget page) async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => page));
    if (saved == true) onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = plan, s = swum;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(tapHeight),
    );
    void openSwum() => _open(
      context,
      SwumScreen(
        groupId: group.id,
        groupName: group.name,
        day: day,
        plan: p,
        swum: s,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p == null)
          const Text('Nothing planned on this day.')
        else
          PlanBox(plan: p, note: p.changed ? 'Changed by a coach' : null),
        const SizedBox(height: 12),
        if (s != null)
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text('Swam ${s.metres}'),
              subtitle: s.note == null ? null : Text(s.note!),
              trailing: club.isCoach ? const Icon(Icons.edit_outlined) : null,
              onTap: club.isCoach ? openSwum : null,
            ),
          )
        else if (club.isCoach && !day.isAfter(today))
          OutlinedButton(
            style: style,
            onPressed: openSwum,
            child: const Text('Write down what you swam'),
          ),
        if (club.isCoach) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            style: style,
            onPressed: () => _open(
              context,
              _ChangeDayScreen(group: group, day: day, plan: p),
            ),
            child: Text(p == null ? 'Plan this day' : 'Change this day'),
          ),
        ],
      ],
    );
  }
}

/// A day on its own page, on phones.
class _DayScreen extends StatefulWidget {
  const _DayScreen({
    required this.club,
    required this.group,
    required this.day,
    required this.today,
  });
  final Membership club;
  final Group group;
  final DateTime day;
  final DateTime today;

  @override
  State<_DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends State<_DayScreen> {
  late Future<(PlanDay?, SwumDay?)> _data = _load();

  Future<(PlanDay?, SwumDay?)> _load() async {
    final id = widget.club.clubId;
    final (plan, swum) = await (
      loadPlanDays(id, widget.day, widget.day),
      loadSwum(id, widget.day, widget.day),
    ).wait;
    return (
      plan
          .where((p) => p.groupId == widget.group.id && p.day == widget.day)
          .firstOrNull,
      swum
          .where((s) => s.groupId == widget.group.id && s.day == widget.day)
          .firstOrNull,
    );
  }

  void _reload() => setState(() {
    _data = _load();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Text(longDay(widget.day)),
      actions: const [TopBarEnd()],
    ),
    body: PageWidth(
      maxWidth: 560,
      child: FutureBuilder<(PlanDay?, SwumDay?)>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                widget.group.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              _DayDetails(
                club: widget.club,
                group: widget.group,
                day: widget.day,
                today: widget.today,
                plan: data.$1,
                swum: data.$2,
                onChanged: _reload,
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Changes one day, or types one in.
class _ChangeDayScreen extends StatefulWidget {
  const _ChangeDayScreen({required this.group, required this.day, this.plan});
  final Group group;
  final DateTime day;
  final PlanDay? plan;

  @override
  State<_ChangeDayScreen> createState() => _ChangeDayScreenState();
}

class _ChangeDayScreenState extends State<_ChangeDayScreen> {
  static const _focuses = [
    'Technique',
    'Easy',
    'Aerobic',
    'Threshold',
    'IM',
    'VO2',
    'Race pace',
    'Speed',
    'Power',
    'Test',
    'Meet',
    'No training',
  ];
  late final _focus = TextEditingController(text: widget.plan?.focus);
  late final _metres = TextEditingController(
    text: widget.plan?.metres?.replaceAll(' m', ''),
  );
  late final _goal = TextEditingController(text: widget.plan?.goal);
  late bool _optional =
      widget.plan?.optional ?? widget.day.weekday == DateTime.saturday;
  String? _focusError;
  String? _metresError;

  @override
  void dispose() {
    _focus.dispose();
    _metres.dispose();
    _goal.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final empty = _metres.text.trim().isEmpty;
    final m = empty ? null : parseMetres(_metres.text);
    setState(() {
      _focusError = _focus.text.trim().isEmpty
          ? 'Pick one, or write your own.'
          : null;
      _metresError = !empty && m == null
          ? 'Write metres, for example 3,200 or 1,000-1,300.'
          : null;
    });
    if (_focusError != null || _metresError != null) return;
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc(
        'change_training_plan_day',
        params: {
          'p_group_id': widget.group.id,
          'p_day': dbDate(widget.day),
          'p_focus': _focus.text.trim(),
          'p_metres_from': m?.from,
          'p_metres_to': m?.to,
          'p_optional': _optional && m != null,
          'p_goal': _goal.text.trim(),
        },
      ),
      done: 'Plan changed.',
    );
    if (ok) navigator.pop(true);
  }

  Future<void> _putBack() async {
    final navigator = Navigator.of(context);
    final ok = await runAction(
      context,
      () => db.rpc(
        'put_back_training_plan_day',
        params: {'p_group_id': widget.group.id, 'p_day': dbDate(widget.day)},
      ),
      done: widget.plan!.canPutBack ? 'Put back.' : 'Taken out of the plan.',
    );
    if (ok) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    return PlanFormPage(
      title: plan == null ? 'Plan this day' : 'Change this day',
      groupName: widget.group.name,
      day: widget.day,
      onSave: _save,
      after: [
        if (plan != null && plan.changed)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(tapHeight),
            ),
            onPressed: _putBack,
            child: Text(
              plan.canPutBack
                  ? 'Put back what the plan said'
                  : 'Take this day out of the plan',
            ),
          ),
      ],
      children: [
        DropdownMenu<String>(
          controller: _focus,
          expandedInsets: EdgeInsets.zero,
          menuHeight: 320,
          requestFocusOnTap: true,
          enableSearch: false,
          label: const Text('Type of training'),
          errorText: _focusError,
          dropdownMenuEntries: [
            for (final f in _focuses) DropdownMenuEntry(value: f, label: f),
          ],
        ),
        TextField(
          controller: _metres,
          keyboardType: TextInputType.datetime,
          inputFormatters: [metreKeys],
          decoration: InputDecoration(
            labelText: 'Metres in the whole day',
            helperText: 'Leave it empty for a meet.',
            errorText: _metresError,
          ),
        ),
        TextField(
          controller: _goal,
          maxLength: 500,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: 'Goal'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('The metres are optional'),
          value: _optional,
          onChanged: (on) => setState(() => _optional = on),
        ),
      ],
    );
  }
}

/// Every week of the plan, one line each. Gives back the Monday tapped.
class _AllWeeksScreen extends StatefulWidget {
  const _AllWeeksScreen({
    required this.clubId,
    required this.group,
    required this.first,
    required this.last,
  });
  final String clubId;
  final Group group;
  final DateTime first;
  final DateTime last;

  @override
  State<_AllWeeksScreen> createState() => _AllWeeksScreenState();
}

class _AllWeeksScreenState extends State<_AllWeeksScreen> {
  late Future<(List<PlanDay>, Map<DateTime, String>)> _data = _load();

  Future<(List<PlanDay>, Map<DateTime, String>)> _load() async {
    final (days, notes) = await (
      loadPlanDays(widget.clubId, widget.first, widget.last),
      db.from('training_plan_weeks').select().eq('club_id', widget.clubId),
    ).wait;
    return (
      [
        for (final d in days)
          if (d.groupId == widget.group.id) d,
      ],
      {
        for (final n in notes)
          DateTime.parse(n['monday'] as String): n['note'] as String,
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: const Text('All weeks'),
      actions: const [TopBarEnd()],
    ),
    body: PageWidth(
      maxWidth: 640,
      child: FutureBuilder<(List<PlanDay>, Map<DateTime, String>)>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() {
                _data = _load();
              }),
            );
          }
          final text = Theme.of(context).textTheme;
          final (days, notes) = data;
          final byWeek = <DateTime, List<PlanDay>>{};
          for (final d in days) {
            (byWeek[weekStart(d.day)] ??= []).add(d);
          }
          final months = <DateTime, List<DateTime>>{};
          final start = weekStart(widget.first);
          for (
            var monday = start;
            !monday.isAfter(widget.last);
            monday = DateTime(monday.year, monday.month, monday.day + 7)
          ) {
            (months[DateTime(monday.year, monday.month)] ??= []).add(monday);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(widget.group.name, style: text.titleLarge),
              Text('Metres are Monday to Friday.', style: quietText(context)),
              for (final e in months.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(monthLabel(e.key), style: text.titleMedium),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: LinedRows(
                    rows: [
                      for (final monday in e.value)
                        _row(
                          context,
                          monday,
                          byWeek[monday] ?? const [],
                          notes[monday],
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget _row(
    BuildContext context,
    DateTime monday,
    List<PlanDay> days,
    String? note,
  ) {
    final sum = plannedMetres(days);
    final easy = days.any((d) => d.easyWeek);
    return ListTile(
      title: Text(
        'Week ${weekNumber(widget.first, monday)}${easy ? ', easy week' : ''}',
      ),
      subtitle: Text([weekDates(monday), ?note].join('\n')),
      trailing: Text(
        sum.to == 0 ? '' : formatMetres(sum.from, sum.to),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      onTap: () => Navigator.pop(context, monday),
    );
  }
}

/// The whole week of every group as one table, like a printed plan.
class _AllGroupsScreen extends StatelessWidget {
  const _AllGroupsScreen({
    required this.monday,
    required this.note,
    required this.groups,
    required this.plan,
  });
  final DateTime monday;
  final String? note;
  final List<Group> groups;
  final List<PlanDay> plan;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Text(weekDates(monday)),
      actions: const [TopBarEnd()],
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(note!, style: Theme.of(context).textTheme.titleMedium),
          ),
        PlanTable(monday: monday, groups: groups, plan: plan),
      ],
    ),
  );
}

/// A row for each group with something planned, a column for each day.
/// Slides sideways on phones.
class PlanTable extends StatelessWidget {
  const PlanTable({
    super.key,
    required this.monday,
    required this.groups,
    required this.plan,
  });
  final DateTime monday;
  final List<Group> groups;
  final List<PlanDay> plan;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final strong = text.bodyMedium!.copyWith(fontWeight: FontWeight.w600);
    final byCell = {for (final p in plan) (p.groupId, p.day): p};
    final days = [
      for (var i = 0; i < 7; i++)
        if (DateTime(monday.year, monday.month, monday.day + i) case final d
            when i < 6 || plan.any((p) => p.day == d))
          d,
    ];
    final shown = [
      for (final g in groups)
        if (plan.any((p) => p.groupId == g.id)) g,
    ];
    if (shown.isEmpty) return const Text('Nothing planned this week.');
    Widget cell(Widget child, [Color? colour]) => Container(
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colour,
        borderRadius: BorderRadius.circular(6),
      ),
      child: child,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final least = 120.0 + 160 * days.length;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: box.maxWidth > least ? box.maxWidth : least,
            child: Table(
              columnWidths: const {0: FixedColumnWidth(120)},
              defaultVerticalAlignment: TableCellVerticalAlignment.fill,
              children: [
                TableRow(
                  children: [
                    TableCell(
                      verticalAlignment: TableCellVerticalAlignment.top,
                      child: cell(Text('Group', style: strong)),
                    ),
                    for (final d in days)
                      TableCell(
                        verticalAlignment: TableCellVerticalAlignment.top,
                        child: cell(
                          Text(
                            '${weekdayNames[d.weekday - 1]} ${d.day}',
                            style: strong,
                          ),
                        ),
                      ),
                  ],
                ),
                for (final g in shown)
                  TableRow(
                    children: [
                      TableCell(
                        verticalAlignment:
                            TableCellVerticalAlignment.intrinsicHeight,
                        child: cell(Text(g.name, style: strong)),
                      ),
                      for (final d in days)
                        TableCell(
                          verticalAlignment:
                              TableCellVerticalAlignment.intrinsicHeight,
                          child: switch (byCell[(g.id, d)]) {
                            null => const SizedBox.shrink(),
                            final p => cell(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.focus, style: strong),
                                  if (p.metres != null)
                                    Text(
                                      '${p.metres}'
                                      '${p.optional ? ', optional' : ''}',
                                    ),
                                  if (p.goal.isNotEmpty)
                                    Text(p.goal, style: smallPrint(context)),
                                ],
                              ),
                              planColour(context, p.focus),
                            ),
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
