import 'package:material_ui/material_ui.dart';

import '../attendance_rules.dart';
import '../logic.dart' show formatTime;
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/save_page.dart';

/// "Attendance rules" (from the coach's side menu). The head coach changes
/// them; other coaches can look. Closes with true when something was saved.
class AttendanceRulesScreen extends StatefulWidget {
  const AttendanceRulesScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<AttendanceRulesScreen> createState() => _AttendanceRulesScreenState();
}

const _title = 'Attendance rules';

class _AttendanceRulesScreenState extends State<AttendanceRulesScreen> {
  late Future<AttendanceRules> _rules = AttendanceRules.setting.load(
    widget.clubId,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<AttendanceRules>(
    future: _rules,
    builder: (context, snapshot) {
      final rules = snapshot.data;
      if (rules != null && widget.canEdit) {
        return _Editor(clubId: widget.clubId, saved: rules);
      }
      return Scaffold(
        appBar: AppBar(title: const Text(_title), actions: const [TopBarEnd()]),
        body: rules == null
            ? LoadState(
                error: snapshot.connectionState == ConnectionState.done
                    ? snapshot.error
                    : null,
                onRetry: () => setState(() {
                  _rules = AttendanceRules.setting.load(widget.clubId);
                }),
              )
            : PageWidth(
                maxWidth: 560,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(rules.partSentence),
                    const SizedBox(height: 12),
                    Text(
                      'Reasons for Excused: '
                      '${rules.reasonKeys.map(rules.reasonLabel).join(', ')}.',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Assistant coaches can change attendance for '
                      '${_days(rules.editDays)}.',
                    ),
                    const SizedBox(height: 12),
                    Text('Attendance goal: ${rules.goal}%.'),
                    const SizedBox(height: 12),
                    Text(
                      rules.reminderHour == null
                          ? 'Coaches get no reminder when attendance is '
                                'not taken.'
                          : 'Coaches are reminded at '
                                '${_hour(rules.reminderHour)} when '
                                'attendance is not taken.',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'The head coach can change these.',
                      style: quietText(context),
                    ),
                  ],
                ),
              ),
      );
    },
  );
}

String _days(int days) => switch (days) {
  1 => '1 day',
  366 => 'a year',
  _ => '$days days',
};

String _hour(int? hour) => hour == null ? 'No reminder' : formatTime(hour * 60);

class _Editor extends StatefulWidget {
  const _Editor({required this.clubId, required this.saved});
  final String clubId;
  final AttendanceRules saved;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late AttendanceRules _rules = widget.saved;
  bool _changed = false;
  bool _saving = false;

  void _change({
    Map<String, double>? worth,
    Set<String>? marksOff,
    List<ExcuseReason>? reasons,
    int? editDays,
    int? goal,
    int? Function()? reminderHour,
  }) => setState(() {
    _rules = AttendanceRules(
      worth: worth ?? _rules.worth,
      marksOff: marksOff ?? _rules.marksOff,
      reasons: reasons ?? _rules.reasons,
      editDays: editDays ?? _rules.editDays,
      goal: goal ?? _rules.goal,
      reminderHour: reminderHour == null ? _rules.reminderHour : reminderHour(),
    );
    _changed = true;
  });

  void _setReason(int index, ExcuseReason reason) =>
      _change(reasons: [..._rules.reasons]..[index] = reason);

  /// Reasons the club added stay, turned off: old marks still use the names.
  void _useUsual() => setState(() {
    _rules = AttendanceRules(
      reasons: [
        ...AttendanceRules.standard.reasons,
        for (final r in _rules.reasons)
          if (ownReasonKeys.contains(r.key))
            (key: r.key, label: r.label, on: false),
      ],
    );
    _changed = true;
  });

  Future<void> _rename(int index) async {
    final r = _rules.reasons[index];
    final label = await _askName(r.label);
    if (label != null) _setReason(index, (key: r.key, label: label, on: r.on));
  }

  Future<void> _add(String key) async {
    final label = await _askName('');
    if (label != null) {
      _change(reasons: [..._rules.reasons, (key: key, label: label, on: true)]);
    }
  }

  Future<String?> _askName(String now) => showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(now: now),
  );

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => AttendanceRules.save(widget.clubId, _rules),
      done: 'Attendance rules saved.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _changed = false;
    });
    if (ok) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final ownKey = ownReasonKeys
        .where((k) => !_rules.reasons.any((r) => r.key == k))
        .firstOrNull;
    return SavePage(
      title: _title,
      changed: _changed,
      saving: _saving,
      onSave: _save,
      children: [
        TitledCard(
          title: 'What each mark counts for',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Row('Present, Competition', Text('A full session')),
              const _Row('Absent', Text('Nothing')),
              const _Row('Excused', Text('Not counted')),
              _worthRow('Late', 'late'),
              _worthRow('Early-Up', 'early_up'),
              _worthRow('Did not finish', 'dnf'),
              const SizedBox(height: 8),
              Text(
                '"Not used" hides a mark from the coaches. Marks already '
                'given keep counting as before.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TitledCard(
          title: 'Reasons for Excused',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, r) in _rules.reasons.indexed)
                Row(
                  children: [
                    Expanded(child: Text(r.label)),
                    IconButton(
                      tooltip: 'Rename ${r.label}',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _rename(i),
                    ),
                    Switch(
                      value: r.on,
                      // At least one reason stays on.
                      onChanged: r.on && _rules.reasonKeys.length == 1
                          ? null
                          : (on) => _setReason(i, (
                              key: r.key,
                              label: r.label,
                              on: on,
                            )),
                    ),
                  ],
                ),
              if (ownKey != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _add(ownKey),
                    icon: const Icon(Icons.add),
                    label: const Text('Add a reason'),
                  ),
                ),
              Text(
                'Families pick from these too when a swimmer can\'t make it. '
                'A new name also shows on old marks.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TitledCard(
          title: 'Changing attendance later',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Row(
                'Assistant coaches can for',
                DropdownButton<int>(
                  value: _rules.editDays,
                  underline: const SizedBox.shrink(),
                  onChanged: (d) => _change(editDays: d),
                  items: [
                    for (final d in {
                      ...const [1, 3, 7, 14, 30, 60, 366],
                      _rules.editDays,
                    }.toList()..sort())
                      DropdownMenuItem(value: d, child: Text(_days(d))),
                  ],
                ),
              ),
              Text(
                'After that, only the head coach can.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TitledCard(
          title: 'Goal and reminder',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Row(
                'Attendance goal',
                DropdownButton<int>(
                  key: const ValueKey('goal'),
                  value: _rules.goal,
                  underline: const SizedBox.shrink(),
                  onChanged: (g) => _change(goal: g),
                  items: [
                    for (final g in {
                      for (var g = 50; g <= 100; g += 5) g,
                      _rules.goal,
                    }.toList()..sort())
                      DropdownMenuItem(value: g, child: Text('$g%')),
                  ],
                ),
              ),
              Text(
                'Below the goal is shown in red. Families see the goal too.',
                style: quietText(context),
              ),
              const SizedBox(height: 8),
              _Row(
                'Remind coaches at',
                DropdownButton<int?>(
                  key: const ValueKey('reminder'),
                  value: _rules.reminderHour,
                  underline: const SizedBox.shrink(),
                  onChanged: (h) => _change(reminderHour: () => h),
                  items: [
                    for (final h in [
                      for (var h = 8; h <= 23; h++) h,
                      if ((_rules.reminderHour ?? 8) < 8) _rules.reminderHour,
                      null,
                    ])
                      DropdownMenuItem(value: h, child: Text(_hour(h))),
                  ],
                ),
              ),
              Text(
                'Once a day, for that day\'s sessions that have started and '
                'have no attendance yet.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Saving recounts every attendance percentage, also for past '
          'months. No mark is changed.',
          style: quietText(context),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _useUsual,
          child: const Text('Use the usual SwimHQ rules'),
        ),
      ],
    );
  }

  Widget _worthRow(String name, String mark) {
    final off = _rules.marksOff.contains(mark);
    return _Row(
      name,
      DropdownButton<double>(
        key: ValueKey('worth-$mark'),
        value: off ? -1 : _rules.worth[mark],
        underline: const SizedBox.shrink(),
        onChanged: (v) => v == -1
            ? _change(marksOff: {..._rules.marksOff, mark})
            : _change(
                worth: {..._rules.worth, mark: v!},
                marksOff: {..._rules.marksOff}..remove(mark),
              ),
        items: [
          for (final w in markWorths.reversed)
            DropdownMenuItem(value: w, child: Text(worthLabel(w))),
          const DropdownMenuItem(value: -1, child: Text('Not used')),
        ],
      ),
    );
  }
}

/// A name on the left, what it is set to on the right.
class _Row extends StatelessWidget {
  const _Row(this.name, this.value);
  final String name;
  final Widget value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        Expanded(child: Text(name)),
        const SizedBox(width: 8),
        value,
      ],
    ),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.now});
  final String now;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.now);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.now.isEmpty ? 'Add a reason' : 'Rename reason'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 24,
      decoration: const InputDecoration(labelText: 'Name, e.g. Holiday'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _name.text.trim()),
        child: const Text('Done'),
      ),
    ],
  );
}
