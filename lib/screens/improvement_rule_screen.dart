import 'package:material_ui/material_ui.dart';

import '../improvement_rule.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';

/// "Improvement points" (from the coach's side menu): how a faster swim
/// turns into points. The head coach changes it; other coaches can look.
class ImprovementRuleScreen extends StatefulWidget {
  const ImprovementRuleScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<ImprovementRuleScreen> createState() => _ImprovementRuleScreenState();
}

class _ImprovementRuleScreenState extends State<ImprovementRuleScreen> {
  late Future<ImprovementRule> _rule = loadImprovementRule(widget.clubId);

  @override
  Widget build(BuildContext context) => FutureBuilder<ImprovementRule>(
    future: _rule,
    builder: (context, snapshot) {
      final rule = snapshot.data;
      if (rule != null && widget.canEdit) {
        return _Editor(clubId: widget.clubId, saved: rule);
      }
      return Scaffold(
        appBar: _bar,
        body: rule == null
            ? LoadState(
                error: snapshot.connectionState == ConnectionState.done
                    ? snapshot.error
                    : null,
                onRetry: () => setState(() {
                  _rule = loadImprovementRule(widget.clubId);
                }),
              )
            : PageWidth(
                maxWidth: 560,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(rule.inWords),
                    const SizedBox(height: 16),
                    _Examples(rule),
                    const SizedBox(height: 16),
                    Text(
                      'The head coach can change this.',
                      style: quietText(context),
                    ),
                  ],
                ),
              ),
      );
    },
  );
}

AppBar get _bar => AppBar(
  title: const Text('Improvement points'),
  actions: const [TopBarEnd()],
);

class _Editor extends StatefulWidget {
  const _Editor({required this.clubId, required this.saved});
  final String clubId;
  final ImprovementRule saved;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late bool _percent = widget.saved.percent;
  late final _boxes = {
    for (final d in improvementDistances)
      d: TextEditingController(
        text: secondsText(widget.saved.hundredthsFor(d)),
      ),
  };
  bool _changed = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final b in _boxes.values) {
      b.dispose();
    }
    super.dispose();
  }

  /// What is on the page now; null while a box has no usable number.
  ImprovementRule? get _rule {
    if (_percent) return const ImprovementRule.percent();
    final typed = <int, int>{};
    for (final MapEntry(key: distance, value: box) in _boxes.entries) {
      final hundredths = parseSeconds(box.text);
      if (hundredths == null) return null;
      typed[distance] = hundredths;
    }
    return ImprovementRule.seconds(typed);
  }

  void _useStandard() => setState(() {
    _percent = false;
    for (final MapEntry(key: distance, value: box) in _boxes.entries) {
      box.text = secondsText(ImprovementRule.standard.hundredthsFor(distance));
    }
    _changed = true;
  });

  Future<void> _save(ImprovementRule rule) async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => saveImprovementRule(widget.clubId, rule),
      done: 'Saved. Points now follow this rule.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _changed = false;
    });
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final rule = _rule;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await confirm(
          context,
          title: 'Leave without saving?',
          message: 'Your changes to the points will be lost.',
          yes: 'Leave',
        );
        if (leave) navigator.pop();
      },
      child: Scaffold(
        appBar: _bar,
        bottomNavigationBar: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(tapHeight),
                  ),
                  onPressed: _changed && !_saving && rule != null
                      ? () => _save(rule)
                      : null,
                  child: Text(_saving ? 'Saving...' : 'Save'),
                ),
              ),
            ),
          ),
        ),
        body: PageWidth(
          maxWidth: 560,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              const Text(
                'Swimmers earn points each time they beat their seed time. '
                'Choose how those points are counted.',
              ),
              const SizedBox(height: 8),
              RadioGroup<bool>(
                groupValue: _percent,
                onChanged: (v) => setState(() {
                  _percent = v ?? _percent;
                  _changed = true;
                }),
                child: const Column(
                  children: [
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: Text('Seconds dropped'),
                      subtitle: Text('You set the seconds for each distance.'),
                    ),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text('Percent faster'),
                      subtitle: Text('1% faster is 1 point, in every event.'),
                    ),
                  ],
                ),
              ),
              if (!_percent) ...[const SizedBox(height: 8), _secondsCard()],
              const SizedBox(height: 16),
              _Examples(rule),
              const SizedBox(height: 16),
              Text(
                'Saving recounts the Most improved leaderboard, swimmers\' own '
                'points and the meet reports. No swim times change.',
                style: quietText(context),
              ),
              if (!(rule?.isStandard ?? false)) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _saving ? null : _useStandard,
                  child: const Text('Use the SwimHQ formula'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _secondsCard() => TitledCard(
    title: 'Seconds to drop for 1 point',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: distance, value: box) in _boxes.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(child: Text('$distance m')),
                SizedBox(
                  width: 140,
                  child: TextField(
                    key: ValueKey('seconds-$distance'),
                    controller: box,
                    textAlign: TextAlign.end,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      suffixText: ' s',
                      errorText: parseSeconds(box.text) == null
                          ? '0.01 to 100'
                          : null,
                    ),
                    onChanged: (_) => setState(() => _changed = true),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// A few made-up swims with the points they would earn.
class _Examples extends StatelessWidget {
  const _Examples(this.rule);

  /// Null while a number still has to be fixed.
  final ImprovementRule? rule;

  @override
  Widget build(BuildContext context) => TitledCard(
    title: 'Examples',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (distance, seed, time) in const [
          (50, 3200, 3100),
          (100, 7000, 6800),
          (400, 32000, 31000),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              rule?.exampleFor(distance, seed, time) ??
                  'Fix the numbers above first.',
            ),
          ),
      ].take(rule == null ? 1 : 3).toList(),
    ),
  );
}
