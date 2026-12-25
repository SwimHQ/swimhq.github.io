import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';

// The small forms used on a group's Schedule tab. Each returns what the
// coach filled in, or null if they tapped Cancel.

/// A time button that opens the clock picker. [minutes] is after midnight.
class _TimeButton extends StatelessWidget {
  const _TimeButton({
    required this.label,
    required this.minutes,
    required this.onChanged,
  });
  final String label;
  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          helpText: label,
        );
        if (picked != null) onChanged(picked.hour * 60 + picked.minute);
      },
      child: Text('$label  ${formatTime(minutes)}'),
    );
  }
}

/// A date button that opens the calendar picker.
class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.date,
    required this.onChanged,
    required this.first,
  });
  final String label;
  final DateTime date;
  final DateTime first;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today, size: 18),
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date.isBefore(first) ? first : date,
          firstDate: first,
          lastDate: first.add(const Duration(days: 365)),
          helpText: label,
        );
        if (picked != null) onChanged(dateOnly(picked));
      },
      label: Text('$label  ${formatDate(date)}'),
    );
  }
}

String? _clean(TextEditingController c) {
  final t = c.text.trim();
  return t.isEmpty ? null : t;
}

// ---------- Weekly session ----------

class WeeklyForm {
  WeeklyForm(
    this.weekdays,
    this.start,
    this.end,
    this.label,
    this.venue,
    this.startsOn,
    this.swimmerIds,
  );
  final Set<int> weekdays;
  final int start;
  final int end;
  final String? label;
  final String? venue;
  final DateTime startsOn;

  /// Null = the whole group. Otherwise only these swimmers are expected.
  final Set<String>? swimmerIds;
}

/// [swimmers] are the swimmers to pick from when the session is only for
/// some of them (the whole club; [groups] name their groups and
/// [homeGroupId]'s swimmers are listed first).
Future<WeeklyForm?> showWeeklyForm(
  BuildContext context, {
  required List<Swimmer> swimmers,
  List<Group> groups = const [],
  String? homeGroupId,
}) => showDialog<WeeklyForm>(
  context: context,
  builder: (_) =>
      _Weekly(swimmers: swimmers, groups: groups, homeGroupId: homeGroupId),
);

class _Weekly extends StatefulWidget {
  const _Weekly({
    required this.swimmers,
    required this.groups,
    required this.homeGroupId,
  });
  final List<Swimmer> swimmers;
  final List<Group> groups;
  final String? homeGroupId;
  @override
  State<_Weekly> createState() => _WeeklyState();
}

class _WeeklyState extends State<_Weekly> {
  final Set<int> _days = {};
  int _start = 16 * 60 + 30;
  int _end = 19 * 60;
  DateTime _from = dateOnly();
  final _label = TextEditingController();
  final _venue = TextEditingController();
  bool _someOnly = false;
  final Set<String> _picked = {};
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _venue.dispose();
    super.dispose();
  }

  void _save() {
    if (_days.isEmpty) {
      setState(() => _error = 'Tick at least one day.');
    } else if (_end <= _start) {
      setState(() => _error = 'The end time must be after the start time.');
    } else if (_someOnly && _picked.isEmpty) {
      setState(() => _error = 'Tick at least one swimmer.');
    } else {
      Navigator.pop(
        context,
        WeeklyForm(
          _days,
          _start,
          _end,
          _clean(_label),
          _clean(_venue),
          _from,
          _someOnly ? _picked : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add weekly session'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Which days?'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(weekdayShort(d)),
                    selected: _days.contains(d),
                    onSelected: (on) =>
                        setState(() => on ? _days.add(d) : _days.remove(d)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TimeButton(
                  label: 'From',
                  minutes: _start,
                  onChanged: (m) => setState(() => _start = m),
                ),
                _TimeButton(
                  label: 'To',
                  minutes: _end,
                  onChanged: (m) => setState(() => _end = m),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _DateButton(
              label: 'Starts',
              date: _from,
              first: dateOnly(),
              onChanged: (d) => setState(() => _from = d),
            ),
            TextField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. AM, Dryland',
              ),
            ),
            TextField(
              controller: _venue,
              decoration: const InputDecoration(labelText: 'Pool (optional)'),
            ),
            const SizedBox(height: 16),
            WhoIsItFor(
              swimmers: widget.swimmers,
              groups: widget.groups,
              homeGroupId: widget.homeGroupId,
              someOnly: _someOnly,
              picked: _picked,
              onChanged: (some) => setState(() => _someOnly = some),
              onPicked: (ids) => setState(
                () => _picked
                  ..clear()
                  ..addAll(ids),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}

// ---------- Who a session is for ----------

/// "Whole group" or "Only some swimmers", with a button to tick them.
class WhoIsItFor extends StatelessWidget {
  const WhoIsItFor({
    super.key,
    required this.swimmers,
    this.groups = const [],
    this.homeGroupId,
    required this.someOnly,
    required this.picked,
    required this.onChanged,
    required this.onPicked,
  });
  final List<Swimmer> swimmers;
  final List<Group> groups;
  final String? homeGroupId;
  final bool someOnly;
  final Set<String> picked;
  final ValueChanged<bool> onChanged;
  final ValueChanged<Set<String>> onPicked;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Who is it for?'),
        const SizedBox(height: 4),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Whole group')),
            ButtonSegment(value: true, label: Text('Some swimmers')),
          ],
          selected: {someOnly},
          onSelectionChanged: (v) async {
            onChanged(v.first);
            if (v.first && picked.isEmpty) {
              final ids = await pickSwimmers(
                context,
                swimmers,
                picked,
                groups: groups,
                homeGroupId: homeGroupId,
              );
              if (ids != null) onPicked(ids);
            }
          },
        ),
        if (someOnly) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.people_outline, size: 18),
            onPressed: () async {
              final ids = await pickSwimmers(
                context,
                swimmers,
                picked,
                groups: groups,
                homeGroupId: homeGroupId,
              );
              if (ids != null) onPicked(ids);
            },
            label: Text(
              picked.isEmpty
                  ? 'Tick swimmers'
                  : '${picked.length} swimmer${picked.length == 1 ? '' : 's'} '
                        'ticked  ·  change',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Only ticked swimmers see it. It counts as an extra session: '
            'coming adds half a session, and missing it is not counted.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

/// Asks which day a change counts from. Returns null on Cancel.
Future<DateTime?> askFromDate(
  BuildContext context, {
  required String title,
  required String message,
  required DateTime initial,
}) => showDialog<DateTime>(
  context: context,
  builder: (_) =>
      _FromDateDialog(title: title, message: message, initial: initial),
);

class _FromDateDialog extends StatefulWidget {
  const _FromDateDialog({
    required this.title,
    required this.message,
    required this.initial,
  });
  final String title;
  final String message;
  final DateTime initial;
  @override
  State<_FromDateDialog> createState() => _FromDateDialogState();
}

class _FromDateDialogState extends State<_FromDateDialog> {
  late DateTime _date = widget.initial;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today, size: 18),
            onPressed: () async {
              final today = dateOnly();
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(today.year - 2),
                lastDate: today.add(const Duration(days: 365)),
                helpText: 'From',
              );
              if (picked != null) setState(() => _date = dateOnly(picked));
            },
            label: Text('From  ${formatDate(_date)}'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _date),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// A list of [swimmers] with tick boxes, by group: [homeGroupId]'s
/// swimmers first, then the other groups. Returns the ticked ids, or null
/// on Cancel.
Future<Set<String>?> pickSwimmers(
  BuildContext context,
  List<Swimmer> swimmers,
  Set<String> initial, {
  List<Group> groups = const [],
  String? homeGroupId,
}) => showDialog<Set<String>>(
  context: context,
  builder: (_) => _SwimmerPicker(
    swimmers: swimmers,
    initial: initial,
    groups: groups,
    homeGroupId: homeGroupId,
  ),
);

class _SwimmerPicker extends StatefulWidget {
  const _SwimmerPicker({
    required this.swimmers,
    required this.initial,
    required this.groups,
    required this.homeGroupId,
  });
  final List<Swimmer> swimmers;
  final Set<String> initial;
  final List<Group> groups;
  final String? homeGroupId;
  @override
  State<_SwimmerPicker> createState() => _SwimmerPickerState();
}

class _SwimmerPickerState extends State<_SwimmerPicker> {
  late final Set<String> _ticked = {...widget.initial};
  String _search = '';

  /// The swimmers in sections: (heading, swimmers). One section with no
  /// heading when there are no groups to sort by.
  List<(String?, List<Swimmer>)> _sections() {
    final q = _search.trim().toLowerCase();
    final list =
        widget.swimmers
            .where((s) => q.isEmpty || s.searchName.toLowerCase().contains(q))
            .toList()
          ..sort(
            (a, b) => a.lastName.toLowerCase() == b.lastName.toLowerCase()
                ? a.firstName.toLowerCase().compareTo(b.firstName.toLowerCase())
                : a.lastName.toLowerCase().compareTo(b.lastName.toLowerCase()),
          );
    if (widget.groups.isEmpty) return [(null, list)];
    final order = [
      ...widget.groups.where((g) => g.id == widget.homeGroupId),
      ...widget.groups.where((g) => g.id != widget.homeGroupId),
    ];
    final known = {for (final g in order) g.id};
    return [
      for (final g in order)
        (
          g.id == widget.homeGroupId ? '${g.name} (this group)' : g.name,
          list.where((s) => s.currentGroupId == g.id).toList(),
        ),
      (
        'No group',
        list.where((s) => !known.contains(s.currentGroupId)).toList(),
      ),
    ].where((section) => section.$2.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections();
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text('Tick swimmers (${_ticked.length})'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.swimmers.length > 8)
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search a name',
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            Flexible(
              child: widget.swimmers.isEmpty
                  ? const Text('No swimmers yet.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final (heading, people) in sections) ...[
                          if (heading != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                              child: Text(heading, style: text.titleSmall),
                            ),
                          for (final s in people)
                            CheckboxListTile(
                              dense: true,
                              value: _ticked.contains(s.id),
                              title: Text(s.listName),
                              onChanged: (on) => setState(
                                () => on == true
                                    ? _ticked.add(s.id)
                                    : _ticked.remove(s.id),
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ticked),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

// ---------- One-off session ----------

class OneOffForm {
  OneOffForm(
    this.groupIds,
    this.date,
    this.start,
    this.end,
    this.label,
    this.venue,
  );
  final List<String> groupIds;
  final DateTime date;
  final int start;
  final int end;
  final String? label;
  final String? venue;
}

/// [groups] are the groups the coach may add to; [groupId] starts ticked.
/// [date] is the day it starts on (today if not given).
Future<OneOffForm?> showOneOffForm(
  BuildContext context, {
  required String groupId,
  required List<Group> groups,
  DateTime? date,
}) => showDialog<OneOffForm>(
  context: context,
  builder: (_) => _OneOff(groupId: groupId, groups: groups, date: date),
);

class _OneOff extends StatefulWidget {
  const _OneOff({required this.groupId, required this.groups, this.date});
  final String groupId;
  final List<Group> groups;
  final DateTime? date;
  @override
  State<_OneOff> createState() => _OneOffState();
}

class _OneOffState extends State<_OneOff> {
  late final Set<String> _groups = {widget.groupId};
  late DateTime _date = widget.date ?? dateOnly();
  int _start = 7 * 60;
  int _end = 9 * 60;
  final _label = TextEditingController();
  final _venue = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _venue.dispose();
    super.dispose();
  }

  void _save() {
    if (_groups.isEmpty) {
      setState(() => _error = 'Tick at least one group.');
    } else if (_end <= _start) {
      setState(() => _error = 'The end time must be after the start time.');
    } else {
      Navigator.pop(
        context,
        OneOffForm(
          _groups.toList(),
          _date,
          _start,
          _end,
          _clean(_label),
          _clean(_venue),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add one-off session'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DateButton(
              label: 'Date',
              date: _date,
              first: dateOnly(),
              onChanged: (d) => setState(() => _date = d),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TimeButton(
                  label: 'From',
                  minutes: _start,
                  onChanged: (m) => setState(() => _start = m),
                ),
                _TimeButton(
                  label: 'To',
                  minutes: _end,
                  onChanged: (m) => setState(() => _end = m),
                ),
              ],
            ),
            TextField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. Time trial',
              ),
            ),
            TextField(
              controller: _venue,
              decoration: const InputDecoration(labelText: 'Pool (optional)'),
            ),
            if (widget.groups.length > 1) ...[
              const SizedBox(height: 12),
              const Text('For which groups?'),
              for (final g in widget.groups)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _groups.contains(g.id),
                  title: Text(g.name),
                  onChanged: (v) => setState(
                    () => v == true ? _groups.add(g.id) : _groups.remove(g.id),
                  ),
                ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}

// ---------- Rest days ----------

class RestForm {
  RestForm(this.start, this.end, this.isBreak, this.title, this.wholeClub);
  final DateTime start;
  final DateTime end;
  final bool isBreak;
  final String? title;
  final bool wholeClub;
}

/// [canDoWholeClub] shows the "Whole club" choice (head coach).
Future<RestForm?> showRestForm(
  BuildContext context, {
  required String groupName,
  required bool canDoWholeClub,
}) => showDialog<RestForm>(
  context: context,
  builder: (_) => _Rest(groupName: groupName, canDoWholeClub: canDoWholeClub),
);

class _Rest extends StatefulWidget {
  const _Rest({required this.groupName, required this.canDoWholeClub});
  final String groupName;
  final bool canDoWholeClub;
  @override
  State<_Rest> createState() => _RestState();
}

class _RestState extends State<_Rest> {
  DateTime _start = dateOnly();
  DateTime _end = dateOnly();
  bool _isBreak = false;
  bool _wholeClub = false;
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add rest days'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Rest day')),
                ButtonSegment(value: true, label: Text('Break')),
              ],
              selected: {_isBreak},
              onSelectionChanged: (s) => setState(() => _isBreak = s.first),
            ),
            const SizedBox(height: 12),
            _DateButton(
              label: 'First day',
              date: _start,
              first: dateOnly(),
              onChanged: (d) => setState(() {
                _start = d;
                if (_end.isBefore(d)) _end = d;
              }),
            ),
            const SizedBox(height: 8),
            _DateButton(
              label: 'Last day',
              date: _end,
              first: _start,
              onChanged: (d) => setState(() => _end = d),
            ),
            TextField(
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. Christmas break',
              ),
            ),
            if (widget.canDoWholeClub) ...[
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(widget.groupName)),
                  const ButtonSegment(value: true, label: Text('Whole club')),
                ],
                selected: {_wholeClub},
                onSelectionChanged: (s) => setState(() => _wholeClub = s.first),
              ),
            ],
            const SizedBox(height: 8),
            const Text('Sessions on these days will be cancelled.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            RestForm(_start, _end, _isBreak, _clean(_title), _wholeClub),
          ),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

// ---------- Edit a session (a weekly line or one day) ----------

class SessionEdit {
  SessionEdit(this.start, this.end, this.label, this.venue, this.notes);
  final int start;
  final int end;
  final String? label;
  final String? venue;
  final String? notes;
}

/// Edits a session's time, name, pool and notes. [title] heads the dialog
/// and [hint] says what the change affects. Returns null on Cancel.
Future<SessionEdit?> showSessionEditForm(
  BuildContext context, {
  required String title,
  required String hint,
  required int start,
  required int end,
  String? label,
  String? venue,
  String? notes,
}) => showDialog<SessionEdit>(
  context: context,
  builder: (_) => _SessionEditDialog(
    title: title,
    hint: hint,
    initial: SessionEdit(start, end, label, venue, notes),
  ),
);

class _SessionEditDialog extends StatefulWidget {
  const _SessionEditDialog({
    required this.title,
    required this.hint,
    required this.initial,
  });
  final String title;
  final String hint;
  final SessionEdit initial;
  @override
  State<_SessionEditDialog> createState() => _SessionEditDialogState();
}

class _SessionEditDialogState extends State<_SessionEditDialog> {
  late int _start = widget.initial.start;
  late int _end = widget.initial.end;
  late final _label = TextEditingController(text: widget.initial.label);
  late final _venue = TextEditingController(text: widget.initial.venue);
  late final _notes = TextEditingController(text: widget.initial.notes);

  @override
  void dispose() {
    _label.dispose();
    _venue.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bad = _end <= _start;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.hint),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TimeButton(
                  label: 'From',
                  minutes: _start,
                  onChanged: (m) => setState(() => _start = m),
                ),
                _TimeButton(
                  label: 'To',
                  minutes: _end,
                  onChanged: (m) => setState(() => _end = m),
                ),
              ],
            ),
            if (bad)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'The end time must be after the start time.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            TextField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. AM, Dryland',
              ),
            ),
            TextField(
              controller: _venue,
              decoration: const InputDecoration(labelText: 'Pool (optional)'),
            ),
            TextField(
              controller: _notes,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Notes for swimmers and parents (optional)',
                hintText: 'e.g. Bring fins and a pull buoy',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: bad
              ? null
              : () => Navigator.pop(
                  context,
                  SessionEdit(
                    _start,
                    _end,
                    _clean(_label),
                    _clean(_venue),
                    _clean(_notes),
                  ),
                ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Asks for an optional reason before cancelling. Returns null if the coach
/// changed their mind, or the reason ('' for none).
Future<String?> askCancelReason(BuildContext context, String what) {
  final reason = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Cancel $what?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Families will see it as cancelled.'),
          TextField(
            controller: reason,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'e.g. Pool maintenance',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, reason.text.trim()),
          child: const Text('Cancel session'),
        ),
      ],
    ),
  );
}
