import 'package:material_ui/material_ui.dart';

import '../logic.dart' show formatDate, monthName;
import '../season_rules.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/save_page.dart';

/// "Season and age groups" (from the coach's side menu). The head coach
/// changes them; other coaches can look. Closes with true when saved.
class SeasonRulesScreen extends StatefulWidget {
  const SeasonRulesScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<SeasonRulesScreen> createState() => _SeasonRulesScreenState();
}

const _title = 'Season and age groups';

class _SeasonRulesScreenState extends State<SeasonRulesScreen> {
  late Future<SeasonRules> _rules = SeasonRules.setting.load(widget.clubId);

  @override
  Widget build(BuildContext context) => FutureBuilder<SeasonRules>(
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
                  _rules = SeasonRules.setting.load(widget.clubId);
                }),
              )
            : PageWidth(
                maxWidth: 560,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(_seasonNow(rules)),
                    const SizedBox(height: 12),
                    Text(
                      'Age groups: '
                      '${rules.ageGroups.map((g) => g.$1).join(', ')}.',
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

String _seasonNow(SeasonRules rules) {
  final season = rules.seasonOf();
  return 'This season is ${rules.name(season)}: '
      '${formatDate(rules.firstDay(season))} to '
      '${formatDate(rules.lastDay(season))}.';
}

class _Editor extends StatefulWidget {
  const _Editor({required this.clubId, required this.saved});
  final String clubId;
  final SeasonRules saved;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  /// As the database checks them.
  static const _oldest = 99;
  static const _mostGroups = 10;

  late SeasonRules _rules = widget.saved;
  bool _changed = false;
  bool _saving = false;

  void _change({int? startMonth, List<int>? ageTops}) => setState(() {
    _rules = SeasonRules(
      startMonth: startMonth ?? _rules.startMonth,
      ageTops: ageTops ?? _rules.ageTops,
    );
    _changed = true;
  });

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => SeasonRules.save(widget.clubId, _rules),
      done: 'Season and age groups saved.',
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
    final tops = _rules.ageTops;
    final groups = _rules.ageGroups;
    return SavePage(
      title: _title,
      changed: _changed,
      saving: _saving,
      onSave: _save,
      children: [
        TitledCard(
          title: 'Season',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Starts on')),
                  DropdownButton<int>(
                    key: const ValueKey('start-month'),
                    value: _rules.startMonth,
                    underline: const SizedBox.shrink(),
                    onChanged: (m) => _change(startMonth: m),
                    items: [
                      for (var m = 1; m <= 12; m++)
                        DropdownMenuItem(
                          value: m,
                          child: Text('1 ${monthName(m)}'),
                        ),
                    ],
                  ),
                ],
              ),
              Text(_seasonNow(_rules)),
              const SizedBox(height: 8),
              Text(
                'Attendance percentages, improvement points and leaderboards '
                'start again with each season. Nothing is deleted.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TitledCard(
          title: 'Age groups in Team Rankings',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, top) in tops.indexed)
                Row(
                  children: [
                    Expanded(child: Text(groups[i].$1)),
                    const Text('up to'),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      key: ValueKey('age-$i'),
                      value: top,
                      underline: const SizedBox.shrink(),
                      onChanged: (a) => _change(ageTops: [...tops]..[i] = a!),
                      items: [
                        for (
                          var a = i == 0 ? 4 : tops[i - 1] + 1;
                          a <=
                              (i + 1 < tops.length ? tops[i + 1] - 1 : _oldest);
                          a++
                        )
                          DropdownMenuItem(value: a, child: Text('$a')),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Remove ${groups[i].$1}',
                      icon: const Icon(Icons.close),
                      onPressed: tops.length == 1
                          ? null
                          : () => _change(ageTops: [...tops]..removeAt(i)),
                    ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(groups.last.$1),
              ),
              if (tops.length < _mostGroups && tops.last < _oldest)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _change(ageTops: [...tops, tops.last + 1]),
                    icon: const Icon(Icons.add),
                    label: const Text('Add an age group'),
                  ),
                ),
              Text(
                'By each swimmer\'s age today. When you remove a group, its '
                'swimmers join the next one.',
                style: quietText(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => setState(() {
            _rules = const SeasonRules();
            _changed = true;
          }),
          child: const Text('Use the usual SwimHQ rules'),
        ),
      ],
    );
  }
}
