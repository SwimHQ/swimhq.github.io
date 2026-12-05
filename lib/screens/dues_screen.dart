import 'package:material_ui/material_ui.dart';

import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

/// The club's monthly fee and the Dues list: who has paid this month.
///
/// Only the head coach and secretaries open this (the database refuses
/// everyone else). Only the head coach changes the fee and reminders.
class DuesScreen extends StatefulWidget {
  const DuesScreen({super.key, required this.club});
  final Membership club;

  @override
  State<DuesScreen> createState() => _DuesScreenState();
}

/// The fee and reminder settings, as saved.
class DuesSettings {
  DuesSettings({
    required this.fee,
    required this.dueDay,
    required this.daysBefore,
    required this.daysAfter,
    required this.remindSwimmers,
    required this.enabled,
    required this.startMonth,
    required this.canEdit,
  });

  factory DuesSettings.fromRow(Map<String, dynamic> r) => DuesSettings(
    fee: (r['monthly_fee'] as num?) ?? 0,
    dueDay: (r['due_day'] as num?)?.toInt() ?? 5,
    daysBefore: (r['remind_days_before'] as num?)?.toInt() ?? 3,
    daysAfter: (r['remind_days_after'] as num?)?.toInt() ?? 3,
    remindSwimmers: r['remind_swimmers'] == true,
    enabled: r['enabled'] != false,
    startMonth: DateTime.parse(r['start_month'] as String),
    canEdit: r['can_edit'] == true,
  );

  final num fee;
  final int dueDay;
  final int daysBefore;
  final int daysAfter;
  final bool remindSwimmers;
  final bool enabled;
  final DateTime startMonth;
  final bool canEdit;
}

class _Row {
  _Row(this.id, this.name, this.group, this.paid, this.markedBy);
  final String id;
  final String name;
  final String? group;
  bool paid;
  final String? markedBy;
}

class _DuesScreenState extends State<DuesScreen> {
  DateTime _month = firstOfMonth(DateTime.now());
  late Future<(DuesSettings?, List<_Row>)> _data = _load();
  final Set<String> _saving = {};

  /// The group showing (its name), or [allGroups]. Null until the list
  /// first loads, then the first group.
  String? _group;
  bool _unpaidOnly = false;
  bool _bulkBusy = false;

  String get _clubId => widget.club.clubId;
  bool get _isHead => widget.club.isHeadCoach;

  Future<(DuesSettings?, List<_Row>)> _load() async {
    final results = await Future.wait<dynamic>([
      db.rpc('dues_settings_get', params: {'p_club_id': _clubId}),
      rpcAllRows(
        'dues_list',
        params: {'p_club_id': _clubId, 'p_month': dbDate(_month)},
      ),
    ]);
    final s = results[0] as List;
    final rows = [
      for (final r in results[1] as List)
        _Row(
          r['swimmer_id'] as String,
          '${r['last_name']}, ${r['first_name']}',
          r['group_name'] as String?,
          r['paid'] == true,
          r['marked_by_name'] as String?,
        ),
    ];
    return (
      s.isEmpty
          ? null
          : DuesSettings.fromRow(Map<String, dynamic>.from(s.first)),
      rows,
    );
  }

  void _refresh() => setState(() => _data = _load());

  void _moveMonth(int by) {
    _month = addMonths(_month, by);
    _refresh();
  }

  Future<void> _togglePaid(_Row row, bool paid) async {
    setState(() => _saving.add(row.id));
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_dues_paid',
        params: {
          'p_swimmer_id': row.id,
          'p_month': dbDate(_month),
          'p_paid': paid,
        },
      ),
    );
    if (!mounted) return;
    setState(() {
      _saving.remove(row.id);
      if (ok) row.paid = paid;
    });
  }

  Future<void> _editSettings(DuesSettings? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SettingsDialog(clubId: _clubId, current: current),
    );
    if (saved == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Monthly dues')),
      body: FutureBuilder<(DuesSettings?, List<_Row>)>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _refresh);
          }
          final (settings, rows) = data;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _settingsCard(context, settings),
                if (settings != null) ...[
                  _monthBar(context),
                  ..._list(context, settings, rows),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _settingsCard(BuildContext context, DuesSettings? s) {
    final text = Theme.of(context).textTheme;
    final lines = s == null
        ? [
            _isHead
                ? 'Set the monthly fee and the day it is due. Parents get '
                      'a reminder before the due day, and another if it is '
                      'still unpaid after.'
                : 'The head coach hasn\'t set a monthly fee yet.',
          ]
        : [
            '${formatPeso(s.fee)} a month, due on the '
                '${ordinal(s.dueDay)}${s.dueDay > 28 ? ' (or the last day of shorter months)' : ''}.',
            s.enabled
                ? 'Parents get a reminder ${s.daysBefore == 0 ? 'on the due day' : '${s.daysBefore} day${s.daysBefore == 1 ? '' : 's'} before'}'
                      ', and another ${s.daysAfter} day${s.daysAfter == 1 ? '' : 's'} after if unpaid.'
                : 'Reminders are turned off.',
            s.remindSwimmers
                ? 'Swimmers with a login also get the reminder (without the amount).'
                : 'Swimmers don\'t get reminders.',
            'Dues count from ${monthAndYear(s.startMonth)}.',
          ];
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fee and reminders', style: text.titleMedium),
            const SizedBox(height: 6),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 8),
                child: Text(l),
              ),
            if (_isHead)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _editSettings(s),
                  icon: Icon(s == null ? Icons.add : Icons.edit),
                  label: Text(s == null ? 'Set monthly fee' : 'Change'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _monthBar(BuildContext context) {
    final thisMonth = firstOfMonth(DateTime.now());
    final latest = addMonths(thisMonth, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Earlier month',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _moveMonth(-1),
          ),
          Text(
            monthAndYear(_month),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          IconButton(
            tooltip: 'Later month',
            icon: const Icon(Icons.chevron_right),
            // Up to next month, for families who pay ahead.
            onPressed: _month.isBefore(latest) ? () => _moveMonth(1) : null,
          ),
        ],
      ),
    );
  }

  List<Widget> _list(BuildContext context, DuesSettings s, List<_Row> rows) {
    if (_month.isBefore(s.startMonth)) {
      return [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Dues start in ${monthAndYear(s.startMonth)}. Nothing to '
            'track for ${monthAndYear(_month)}.',
          ),
        ),
      ];
    }
    final groups = duesGroupNames([for (final r in rows) r.group]);
    // The first time, show the first group rather than the whole team.
    _group ??= groups.isEmpty ? allGroups : groups.first;
    if (_group != allGroups && !groups.contains(_group)) _group = allGroups;
    final inGroup = [
      for (final r in rows)
        if (_group == allGroups || (r.group ?? noGroup) == _group) r,
    ];
    final shown = [
      for (final r in inGroup)
        if (!_unpaidOnly || !r.paid) r,
    ];
    final paid = inGroup.where((r) => r.paid).length;
    final unpaidShown = shown.where((r) => !r.paid).toList();
    final text = Theme.of(context).textTheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final g in [allGroups, ...groups])
              ChoiceChip(
                label: Text(g),
                selected: _group == g,
                onSelected: (_) => setState(() => _group = g),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Unpaid only'),
              selected: _unpaidOnly,
              onSelected: (v) => setState(() => _unpaidOnly = v),
            ),
            if (unpaidShown.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: _bulkBusy
                    ? null
                    : () => _markMany(unpaidShown, true),
                icon: const Icon(Icons.done_all),
                label: Text('Mark all ${unpaidShown.length} shown as paid'),
              )
            else if (shown.isNotEmpty)
              TextButton.icon(
                onPressed: _bulkBusy ? null : () => _markMany(shown, false),
                icon: const Icon(Icons.remove_done),
                label: const Text('Untick all shown'),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(
          '$paid of ${inGroup.length} paid'
          '${_group == allGroups ? '' : ' in $_group'}  ·  due '
          '${formatDayShort(dueDateIn(_month, s.dueDay))}. '
          'Tick a swimmer when their family pays.',
          style: text.bodySmall,
        ),
      ),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('No swimmers in the club yet.'),
        )
      else if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Everyone shown here has paid.'),
        ),
      for (final r in shown)
        CheckboxListTile(
          value: r.paid,
          onChanged: _saving.contains(r.id) || _bulkBusy
              ? null
              : (v) => _togglePaid(r, v == true),
          title: Text(r.name),
          subtitle: Text(
            [
              if (r.group != null && _group == allGroups) r.group!,
              if (r.paid)
                'Paid${r.markedBy == null ? '' : ' (ticked by ${r.markedBy})'}',
              if (!r.paid) 'Not paid',
            ].join('  ·  '),
          ),
          controlAffinity: ListTileControlAffinity.leading,
        ),
    ];
  }

  /// Ticks (or unticks) everyone in [rows] in one go, after asking.
  Future<void> _markMany(List<_Row> rows, bool paid) async {
    final where = _group == allGroups ? '' : ' in $_group';
    final yes = await confirm(
      context,
      title: paid
          ? 'Mark ${rows.length} swimmers$where as paid?'
          : 'Untick ${rows.length} swimmers$where?',
      message: paid
          ? 'They are ticked as paid for ${monthAndYear(_month)} and '
                'their families stop getting reminders this month.'
          : 'They go back to not paid for ${monthAndYear(_month)}.',
      yes: paid ? 'Mark paid' : 'Untick',
    );
    if (!yes || !mounted) return;
    setState(() => _bulkBusy = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_dues_paid_many',
        params: {
          'p_swimmer_ids': [for (final r in rows) r.id],
          'p_month': dbDate(_month),
          'p_paid': paid,
        },
      ),
      done: paid
          ? '${rows.length} marked as paid.'
          : '${rows.length} unticked.',
    );
    if (!mounted) return;
    setState(() => _bulkBusy = false);
    if (ok) _refresh();
  }
}

/// The head coach's fee and reminder settings.
class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.clubId, required this.current});
  final String clubId;
  final DuesSettings? current;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late final _fee = TextEditingController(
    text: widget.current == null ? '' : _plain(widget.current!.fee),
  );
  late int _dueDay = widget.current?.dueDay ?? 5;
  late int _before = widget.current?.daysBefore ?? 3;
  late int _after = widget.current?.daysAfter ?? 3;
  late bool _swimmers = widget.current?.remindSwimmers ?? false;
  late bool _enabled = widget.current?.enabled ?? true;
  String? _error;
  bool _busy = false;

  static String _plain(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final fee = num.tryParse(_fee.text.replaceAll(RegExp(r'[,\s₱]'), ''));
    if (fee == null || fee <= 0) {
      setState(() => _error = 'Type the fee in pesos, like 3000.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_dues_settings',
        params: {
          'p_club_id': widget.clubId,
          'p_monthly_fee': fee,
          'p_due_day': _dueDay,
          'p_remind_days_before': _before,
          'p_remind_days_after': _after,
          'p_remind_swimmers': _swimmers,
          'p_enabled': _enabled,
        },
      ),
      done: 'Monthly dues saved.',
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  Widget _dropdown(
    String label,
    int value,
    List<int> options,
    String Function(int) text,
    ValueChanged<int> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<int>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final o in options)
            DropdownMenuItem(value: o, child: Text(text(o))),
        ],
        onChanged: (v) {
          if (v != null) setState(() => onChanged(v));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Monthly fee'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('One fee for every swimmer in the club.'),
            const SizedBox(height: 8),
            TextField(
              controller: _fee,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Fee per month',
                prefixText: '₱ ',
                errorText: _error,
              ),
            ),
            _dropdown(
              'Due on',
              _dueDay,
              [for (var d = 1; d <= 31; d++) d],
              (d) => 'The ${ordinal(d)} of each month',
              (v) => _dueDay = v,
            ),
            _dropdown(
              'First reminder',
              _before,
              const [0, 1, 2, 3, 5, 7],
              (d) => d == 0
                  ? 'On the due day'
                  : '$d day${d == 1 ? '' : 's'} before',
              (v) => _before = v,
            ),
            _dropdown(
              'If still unpaid, remind again',
              _after,
              const [1, 2, 3, 5, 7, 10, 14],
              (d) => '$d day${d == 1 ? '' : 's'} after the due day',
              (v) => _after = v,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Swimmers also get reminders'),
              subtitle: const Text(
                'Swimmers with their own login get "your dues are unpaid". '
                'They never see the amount.',
              ),
              value: _swimmers,
              onChanged: (v) => setState(() => _swimmers = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Send reminders'),
              subtitle: const Text(
                'Turn off to pause dues: no reminders, and parents '
                'don\'t see dues on their child\'s card.',
              ),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
